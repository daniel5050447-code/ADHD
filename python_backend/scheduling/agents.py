import asyncio
import json

from gemini_client import call_gemini_structured_async
from subdivision import SubdivisionResult, build_subdivision_system_prompt, normalize_subtasks

from .prompts import build_scheduling_system_prompt
from .schemas import ScheduleResult


# ===== ① 세분화 에이전트 (기존 로직 재사용, 할 일별 병렬) =====

async def subdivide_task(title: str, minute_interval: int, target_hours) -> SubdivisionResult:
    result = await call_gemini_structured_async(
        build_subdivision_system_prompt(title, minute_interval, target_hours),
        f"'{title}' 일정을 잘게 세분화해줘",
        past_msgs=[],
        schema=SubdivisionResult,
    )
    return normalize_subtasks(result, minute_interval, target_hours)


async def run_subdivisions(targets: list[dict], minute_interval: int) -> dict:
    """targets: [{'task_id','title','target_hours'}, ...] → {task_id: SubdivisionResult}

    한 건이 실패해도 전체가 죽지 않도록 예외를 모아서 받고, 실패한 항목은 결과에서 뺀다.
    (호출부에서 세분화 실패한 할 일은 단일 블록으로 대체 처리한다.)
    """
    if not targets:
        return {}

    results = await asyncio.gather(
        *(subdivide_task(t['title'], minute_interval, t.get('target_hours')) for t in targets),
        return_exceptions=True,
    )

    out = {}
    for target, result in zip(targets, results):
        if isinstance(result, Exception):
            print(f'⚠️ 세분화 실패 "{target["title"]}": {result}')
            continue
        out[target['task_id']] = result
    return out


# ===== ② 스케줄링 에이전트 (전체 항목을 하루 시간표로) =====

async def run_scheduling(items: list[dict], date_str: str, day_name: str, break_every_min: int) -> ScheduleResult:
    """items: [{'ref','title','duration_min','priority','parent'}, ...]"""
    payload = json.dumps(items, ensure_ascii=False, indent=2)
    return await call_gemini_structured_async(
        build_scheduling_system_prompt(date_str, day_name, break_every_min),
        f'다음 항목들을 하루 시간표로 배치해줘:\n\n{payload}',
        past_msgs=[],
        schema=ScheduleResult,
    )
