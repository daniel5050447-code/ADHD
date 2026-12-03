import asyncio
import base64
import os
import tempfile
import time

import firebase_admin
from firebase_admin import credentials, firestore
from google import genai as google_genai
from google.genai import errors as genai_errors
from google.genai import types as genai_types
from dotenv import load_dotenv

# Windows 스마트 앱 컨트롤이 PyMuPDF의 DLL을 막는 경우가 있어서, 없어도 백엔드가 뜨도록
# 선택적으로 불러온다. 없으면 PDF를 Gemini에 직접 보내 읽는다.
try:
    import pymupdf as fitz
except Exception as _e:
    fitz = None
    print(f'⚠️ PyMuPDF를 불러오지 못해 PDF는 Gemini가 직접 읽습니다: {_e}')

current_dir = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(current_dir, '.env'))
key_path = os.path.join(current_dir, 'serviceAccountKey.json')

GEMINI_MODEL = 'gemini-flash-latest'  # 'gemini-2.5-flash'는 신규 프로젝트 키에서 404(단종) — 아래 참고
GEMINI_API_KEY = os.getenv('GEMINI_API_KEY', '')
# google-genai 3.x부터 기본 API 버전이 v1로 바뀌었는데, 'gemini-flash-latest' 별칭은 v1beta에만 있다.
# 버전을 고정해 두지 않으면 새로 설치한 venv에서 모든 호출이 404가 난다.
_gemini_client = google_genai.Client(
    api_key=GEMINI_API_KEY,
    http_options=genai_types.HttpOptions(api_version='v1beta'),
)

if not firebase_admin._apps:
    cred = credentials.Certificate(key_path)
    firebase_admin.initialize_app(cred)
db = firestore.client()


# ===== 동시 요청 수 제한 =====
# asyncio.gather로 탐지/검증/판정을 한꺼번에 병렬로 쏘면 분당 요청 한도에 걸려
# 429(RESOURCE_EXHAUSTED)가 날 수 있다. 모든 비동기 Gemini 호출이
# with_retry_async를 거치므로, 여기 하나에 세마포어를 걸면 탐지/검증(법령·웹·표준관행)/판정
# 전체에서 동시에 나가는 요청 수가 이 값을 넘지 않는다.
GEMINI_CONCURRENCY_LIMIT = 2
_gemini_semaphore = asyncio.Semaphore(GEMINI_CONCURRENCY_LIMIT)


# ===== 503 등 일시적 서버 과부하에 대한 지수 백오프 재시도 =====
# ServerError(5xx)만 재시도한다 — ClientError(4xx, 예: 키 오류, 429 할당량 초과)는
# 재시도해도 똑같이 실패하므로 바로 raise.

MAX_RETRIES = 3
RETRY_BASE_DELAY_SECONDS = 2


def with_retry_sync(fn):
    for attempt in range(MAX_RETRIES + 1):
        try:
            return fn()
        except genai_errors.ServerError as e:
            if attempt == MAX_RETRIES:
                raise
            delay = RETRY_BASE_DELAY_SECONDS * (2 ** attempt)
            print(f'⚠️ Gemini 서버 과부하({e.code}), {delay}초 후 재시도... ({attempt + 1}/{MAX_RETRIES})')
            time.sleep(delay)


async def with_retry_async(coro_factory):
    for attempt in range(MAX_RETRIES + 1):
        try:
            async with _gemini_semaphore:
                return await coro_factory()
        except genai_errors.ServerError as e:
            if attempt == MAX_RETRIES:
                raise
            delay = RETRY_BASE_DELAY_SECONDS * (2 ** attempt)
            print(f'⚠️ Gemini 서버 과부하({e.code}), {delay}초 후 재시도... ({attempt + 1}/{MAX_RETRIES})')
            await asyncio.sleep(delay)


# ===== 구조화 출력 호출 (일정관리/사기방지 에이전트 공용) =====

def _build_contents(user_input, past_msgs):
    contents = []
    for h in past_msgs:
        role = 'model' if h['role'] == 'assistant' else 'user'
        contents.append(genai_types.Content(role=role, parts=[genai_types.Part.from_text(text=h['content'])]))
    contents.append(genai_types.Content(role='user', parts=[genai_types.Part.from_text(text=user_input)]))
    return contents


def call_gemini_structured(system_prompt, user_input, past_msgs, schema):
    response = with_retry_sync(lambda: _gemini_client.models.generate_content(
        model=GEMINI_MODEL,
        contents=_build_contents(user_input, past_msgs),
        config=genai_types.GenerateContentConfig(
            system_instruction=system_prompt,
            response_mime_type='application/json',
            response_schema=schema,
        ),
    ))
    if response.parsed is not None:
        return response.parsed
    return schema.model_validate_json(response.text)


async def call_gemini_structured_async(system_prompt, user_input, past_msgs, schema):
    async def _call():
        return await _gemini_client.aio.models.generate_content(
            model=GEMINI_MODEL,
            contents=_build_contents(user_input, past_msgs),
            config=genai_types.GenerateContentConfig(
                system_instruction=system_prompt,
                response_mime_type='application/json',
                response_schema=schema,
            ),
        )

    response = await with_retry_async(_call)
    if response.parsed is not None:
        return response.parsed
    return schema.model_validate_json(response.text)


# ===== 이미지/PDF OCR =====

def extract_text_with_vision(image_base64: str) -> str:
    try:
        print('🔍 Gemini Vision으로 텍스트 추출 중...')
        response = _gemini_client.models.generate_content(
            model=GEMINI_MODEL,
            contents=[
                genai_types.Part.from_bytes(
                    data=base64.b64decode(image_base64),
                    mime_type='image/jpeg',
                ),
                '이 이미지에 있는 모든 텍스트를 그대로 추출해줘. 텍스트만 출력하고 설명은 쓰지 마.',
            ],
        )
        text = response.text.strip()
        print(f'📄 추출된 텍스트: {len(text)}자')
        return text
    except Exception as e:
        print(f'❌ Gemini OCR 실패: {e}')
        return ''


def extract_pdf_with_gemini(pdf_bytes: bytes) -> str:
    try:
        print('🔍 Gemini로 PDF 텍스트 추출 중...')
        response = with_retry_sync(lambda: _gemini_client.models.generate_content(
            model=GEMINI_MODEL,
            contents=[
                genai_types.Part.from_bytes(data=pdf_bytes, mime_type='application/pdf'),
                '이 PDF에 있는 모든 텍스트를 그대로 추출해줘. 텍스트만 출력하고 설명은 쓰지 마.',
            ],
        ))
        text = (response.text or '').strip()
        print(f'📄 추출된 텍스트: {len(text)}자')
        return text
    except Exception as e:
        print(f'❌ Gemini PDF 추출 실패: {e}')
        return ''


def process_base64_file(file_base64: str, file_type: str) -> str:
    if file_type == 'pdf' and fitz is None:
        return extract_pdf_with_gemini(base64.b64decode(file_base64))
    if file_type == 'pdf':
        tmp_path = None
        try:
            raw = base64.b64decode(file_base64)
            with tempfile.NamedTemporaryFile(delete=False, suffix='.pdf') as tmp:
                tmp.write(raw)
                tmp_path = tmp.name
            with fitz.open(tmp_path) as doc:
                text = ''.join(page.get_text() for page in doc).strip()
                if text:
                    print(f'📄 PDF 텍스트 추출: {len(text)}자')
                    return text
                print('[PDF] 스캔본 감지, 비전 모델로 처리')
                results = []
                for i in range(min(doc.page_count, 5)):
                    pix = doc.load_page(i).get_pixmap(matrix=fitz.Matrix(2, 2))
                    img_b64 = base64.b64encode(pix.tobytes('png')).decode()
                    page_text = extract_text_with_vision(img_b64)
                    if page_text:
                        results.append(page_text)
                return '\n'.join(results)
        except Exception as e:
            print(f'❌ PDF 처리 오류: {e}')
            return ''
        finally:
            if tmp_path and os.path.exists(tmp_path):
                try: os.remove(tmp_path)
                except: pass
    else:
        return extract_text_with_vision(file_base64)
