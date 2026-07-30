import os

import httpx
from google.genai import types as genai_types

LAW_API_KEY = os.getenv('LAW_API_KEY', '')
LAW_SEARCH_URL = 'https://www.law.go.kr/DRF/lawSearch.do'

SEARCH_LAW_DECLARATION = genai_types.FunctionDeclaration(
    name='search_law',
    description='국가법령정보 공동활용 API에서 키워드로 관련 법 조문을 검색한다.',
    parameters=genai_types.Schema(
        type='OBJECT',
        properties={'query': genai_types.Schema(type='STRING', description='검색 키워드')},
        required=['query'],
    ),
)

LAW_SEARCH_TOOL = genai_types.Tool(function_declarations=[SEARCH_LAW_DECLARATION])
WEB_SEARCH_TOOL = genai_types.Tool(google_search=genai_types.GoogleSearch())


async def search_law(query: str) -> str:
    """국가법령정보 공동활용 API(lawSearch.do)에서 키워드로 법령을 검색해 요약 문자열로 반환한다.

    응답 스키마는 'LawSearch' 래퍼 아래 'law' 배열(결과 1건이면 배열 대신 단일 객체)로
    오는 게 공식 문서 기준 형태다. LAW_API_KEY가 아직 없어 실제 응답으로 검증하지 못했으니,
    필드명이 다르면(예: 법령명한글 대신 다른 키) 실제 응답을 한 번 찍어보고 맞춰야 한다.
    """
    if not LAW_API_KEY:
        return '법령 검색 API 키(LAW_API_KEY)가 설정되지 않아 검색을 건너뛰었습니다.'

    try:
        async with httpx.AsyncClient(timeout=10) as client:
            resp = await client.get(LAW_SEARCH_URL, params={
                'OC': LAW_API_KEY,
                'target': 'law',
                'type': 'JSON',
                'query': query,
                'display': 5,
            })
            resp.raise_for_status()
            data = resp.json()
    except Exception as e:
        print(f'⚠️ 법령 검색 API 호출 실패: {e}')
        return f'법령 검색 중 오류가 발생했습니다: {e}'

    laws = data.get('LawSearch', {}).get('law', [])
    if isinstance(laws, dict):
        laws = [laws]
    if not laws:
        return f"'{query}' 관련 법령을 찾지 못했습니다."

    lines = []
    for law in laws[:5]:
        name = law.get('법령명한글', '이름 미상')
        dept = law.get('소관부처명', '')
        link = law.get('법령상세링크', '')
        line = f'- {name}'
        if dept:
            line += f' ({dept})'
        if link:
            line += f' [{link}]'
        lines.append(line)

    return f"'{query}' 관련 법령 검색 결과:\n" + '\n'.join(lines)
