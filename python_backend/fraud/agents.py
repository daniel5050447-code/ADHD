import asyncio
import json

from google.genai import types as genai_types

from gemini_client import GEMINI_MODEL, _gemini_client, call_gemini_structured_async, with_retry_async

from .prompts import (
    build_detector_prompt,
    build_formalize_prompt,
    build_judge_prompt,
    build_law_tool_prompt,
    build_standard_practice_prompt,
    build_web_tool_prompt,
)
from .schemas import DetectionBatchResult, DetectionResult, JudgmentResult, VerificationResult
from .tools import LAW_SEARCH_TOOL, WEB_SEARCH_TOOL, search_law

MAX_LAW_TOOL_TURNS = 2


# ===== 탐지 에이전트 (조항 전체를 한 번에 배치 호출) =====

async def run_detection(clauses: list[str]) -> list[DetectionResult]:
    if not clauses:
        return []

    numbered = '\n\n'.join(f'[조항 {i}]\n{c}' for i, c in enumerate(clauses, start=1))
    batch = await call_gemini_structured_async(
        build_detector_prompt(), numbered, past_msgs=[], schema=DetectionBatchResult
    )

    # index로 원본 조항 리스트에 되돌려 매핑한다 — clause 원문은 우리 쪽 값을 그대로 쓰고
    # (모델이 다시 타이핑하다 미묘하게 바뀌는 걸 방지), 중복 index는 첫 번째만, 누락된
    # 조항은 안전하게 "의심"으로 처리해 검증 단계에서 조용히 빠지지 않게 한다.
    by_index = {}
    for d in batch.detections:
        if d.index not in by_index:
            by_index[d.index] = d

    results = []
    for i, clause in enumerate(clauses, start=1):
        d = by_index.get(i)
        if d is None:
            print(f'⚠️ 탐지 결과 누락(조항 {i}) — 안전을 위해 의심으로 처리')
            results.append(DetectionResult(
                clause=clause, is_suspicious=True, reason='탐지 결과 누락 — 안전을 위해 의심으로 처리했습니다.'
            ))
        else:
            results.append(DetectionResult(clause=clause, is_suspicious=d.is_suspicious, reason=d.reason))
    return results


# ===== 검증 에이전트 (법령 / 웹 / 표준 관행) =====

def _clause_user_input(detection: DetectionResult) -> str:
    return f'조항: {detection.clause}\n의심 사유: {detection.reason}'


async def run_law_verification(detection: DetectionResult) -> VerificationResult:
    contents = [
        genai_types.Content(
            role='user',
            parts=[genai_types.Part.from_text(text=_clause_user_input(detection))],
        )
    ]
    raw_answer = '법령 검색 결과를 충분히 확인하지 못했습니다.'
    response = None

    for _ in range(MAX_LAW_TOOL_TURNS):
        async def _call():
            return await _gemini_client.aio.models.generate_content(
                model=GEMINI_MODEL,
                contents=contents,
                config=genai_types.GenerateContentConfig(
                    system_instruction=build_law_tool_prompt(),
                    tools=[LAW_SEARCH_TOOL],
                ),
            )

        response = await with_retry_async(_call)
        candidate = response.candidates[0]
        function_calls = [p.function_call for p in candidate.content.parts if p.function_call]
        if not function_calls:
            raw_answer = response.text or raw_answer
            break

        contents.append(candidate.content)
        response_parts = []
        for fc in function_calls:
            query = fc.args.get('query', detection.clause)
            result_text = await search_law(query)
            response_parts.append(
                genai_types.Part.from_function_response(name=fc.name, response={'result': result_text})
            )
        contents.append(genai_types.Content(role='user', parts=response_parts))
    else:
        # 루프를 다 돌 때까지 함수 호출을 계속 요청한 경우, 마지막 응답 텍스트로 마무리
        if response is not None and response.text:
            raw_answer = response.text

    return await call_gemini_structured_async(
        build_formalize_prompt('law'), raw_answer, past_msgs=[], schema=VerificationResult
    )


async def run_web_verification(detection: DetectionResult) -> VerificationResult:
    async def _call():
        return await _gemini_client.aio.models.generate_content(
            model=GEMINI_MODEL,
            contents=[
                genai_types.Content(
                    role='user',
                    parts=[genai_types.Part.from_text(text=_clause_user_input(detection))],
                )
            ],
            config=genai_types.GenerateContentConfig(
                system_instruction=build_web_tool_prompt(),
                tools=[WEB_SEARCH_TOOL],
            ),
        )

    response = await with_retry_async(_call)
    raw_answer = response.text or '관련 사례를 찾지 못했습니다.'

    return await call_gemini_structured_async(
        build_formalize_prompt('web'), raw_answer, past_msgs=[], schema=VerificationResult
    )


async def run_standard_practice_verification(detection: DetectionResult) -> VerificationResult:
    return await call_gemini_structured_async(
        build_standard_practice_prompt(),
        _clause_user_input(detection),
        past_msgs=[],
        schema=VerificationResult,
    )


async def verify_detection(detection: DetectionResult) -> list[VerificationResult]:
    return await asyncio.gather(
        run_law_verification(detection),
        run_web_verification(detection),
        run_standard_practice_verification(detection),
    )


async def run_verification(
    detections: list[DetectionResult],
) -> list[tuple[DetectionResult, list[VerificationResult]]]:
    suspicious = [d for d in detections if d.is_suspicious]
    if not suspicious:
        return []
    verifications = await asyncio.gather(*(verify_detection(d) for d in suspicious))
    return list(zip(suspicious, verifications))


# ===== 판정 에이전트 =====

def _serialize_for_judge(verified: list[tuple[DetectionResult, list[VerificationResult]]]) -> str:
    payload = [
        {
            'clause': detection.clause,
            'detection_reason': detection.reason,
            'verifications': [v.model_dump() for v in verifications],
        }
        for detection, verifications in verified
    ]
    return json.dumps(payload, ensure_ascii=False, indent=2)


async def judge_contract(
    verified: list[tuple[DetectionResult, list[VerificationResult]]],
) -> JudgmentResult:
    if not verified:
        return JudgmentResult(
            risk_score=0,
            is_suspicious=False,
            unfair_clauses=[],
            summary='의심되는 조항을 찾지 못했습니다. 다만 이는 참고용 분석이니, 중요한 계약은 전문가 상담을 권장합니다.',
        )

    return await call_gemini_structured_async(
        build_judge_prompt(), _serialize_for_judge(verified), past_msgs=[], schema=JudgmentResult
    )
