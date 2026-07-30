import re

from firebase_admin import firestore

from async_runner import run_coroutine
from gemini_client import db, process_base64_file

from .agents import judge_contract, run_detection, run_verification
from .schemas import JudgmentResult

_CLAUSE_MARKER = re.compile(r'(?=제\s*\d+\s*조)')


def split_into_clauses(contract_text: str) -> list[str]:
    text = contract_text.strip()
    if not text:
        return []

    parts = [p.strip() for p in _CLAUSE_MARKER.split(text) if p.strip()]
    if len(parts) > 1:
        return parts

    # '제n조' 표기가 없는 계약서는 빈 줄 기준 문단으로 폴백
    paragraphs = [p.strip() for p in re.split(r'\n\s*\n', text) if p.strip()]
    return paragraphs if paragraphs else [text]


async def run_fraud_pipeline(contract_text: str) -> JudgmentResult:
    clauses = split_into_clauses(contract_text)
    detections = await run_detection(clauses)
    verified = await run_verification(detections)
    return await judge_contract(verified)


def on_fraud_snapshot(col_snapshot, changes, read_time):
    for change in changes:
        if change.type.name != 'ADDED':
            continue

        doc = change.document
        user_id = None
        try:
            data = doc.to_dict()
            user_id = data.get('uid')
            contract_text = data.get('contract_text') or ''

            if not user_id:
                continue

            print(f'📩 사기방지 분석 요청 수신 / uid={user_id}')

            file_base64 = data.get('file_base64')
            file_type = data.get('file_type', 'image')
            if file_base64:
                ocr_text = process_base64_file(file_base64, file_type)
                contract_text = f'{contract_text}\n{ocr_text}'.strip()

            if not contract_text:
                print('⚠️ 분석할 계약서 텍스트가 없습니다.')
                continue

            result = run_coroutine(run_fraud_pipeline(contract_text))

            db.collection('users').document(user_id).collection('fraud_reports').add({
                'risk_score': result.risk_score,
                'is_suspicious': result.is_suspicious,
                'unfair_clauses': [c.model_dump() for c in result.unfair_clauses],
                'summary': result.summary,
                'status': 'completed',
                'created_at': firestore.SERVER_TIMESTAMP,
            })
            print(f'✅ 사기방지 분석 완료 (risk_score={result.risk_score})')

        except Exception as e:
            print(f'❌ 사기방지 분석 오류: {e}')
            if user_id:
                db.collection('users').document(user_id).collection('fraud_reports').add({
                    'status': 'error',
                    'summary': '분석 중 문제가 생겼어요. 다시 시도해주세요.',
                    'created_at': firestore.SERVER_TIMESTAMP,
                })
        finally:
            try:
                doc.reference.delete()
            except:
                pass
