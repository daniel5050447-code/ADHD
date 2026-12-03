"""한국 공휴일 조회 (공공데이터포털 '특일 정보' API).

공휴일 여부는 모델이 판단할 문제가 아니라 날짜 하나에 예/아니오가 정해지는 조회라서
tool calling(LLM이 호출 여부를 결정)이 아니라, 이미 구조화 출력으로 나온 date를
받아 여기서 순수 조회만 한다. 월 단위로 캐싱해서 같은 달 안에서는 API를 한 번만 부른다.

API 키(HOLIDAY_API_KEY)가 없거나 호출이 실패하면 "공휴일 아님"으로 안전하게 처리한다 —
일정 등록 자체를 막으면 안 되므로, 확인 실패가 사용자를 차단하지 않도록 fail-open.
"""

import os

import httpx

HOLIDAY_API_KEY = os.getenv('HOLIDAY_API_KEY', '')
HOLIDAY_API_URL = 'http://apis.data.go.kr/B090041/openapi/service/SpcdeInfoService/getRestDeInfo'

_month_cache: dict[str, set[str]] = {}  # "YYYY-MM" -> {"YYYY-MM-DD", ...}


def _fetch_month(year: int, month: int) -> set[str]:
    cache_key = f'{year:04d}-{month:02d}'
    if cache_key in _month_cache:
        return _month_cache[cache_key]

    if not HOLIDAY_API_KEY:
        _month_cache[cache_key] = set()
        return _month_cache[cache_key]

    try:
        resp = httpx.get(HOLIDAY_API_URL, params={
            'serviceKey': HOLIDAY_API_KEY,
            'solYear': f'{year:04d}',
            'solMonth': f'{month:02d}',
            'numOfRows': 100,
            '_type': 'json',
        }, timeout=10)
        resp.raise_for_status()
        data = resp.json()

        items = (data.get('response', {}) or {}).get('body', {}).get('items') or {}
        raw_items = items.get('item', []) if isinstance(items, dict) else []
        if isinstance(raw_items, dict):
            raw_items = [raw_items]

        dates = set()
        for item in raw_items:
            if str(item.get('isHoliday', 'N')) != 'Y':
                continue
            locdate = str(item.get('locdate', ''))
            if len(locdate) == 8:
                dates.add(f'{locdate[0:4]}-{locdate[4:6]}-{locdate[6:8]}')

        _month_cache[cache_key] = dates
        return dates
    except Exception as e:
        print(f'⚠️ 공휴일 조회 실패({year}-{month:02d}): {e}')
        _month_cache[cache_key] = set()
        return _month_cache[cache_key]


def is_holiday(date_str: str) -> bool:
    """date_str: 'YYYY-MM-DD'. 파싱 실패/키 없음/API 오류 시 안전하게 False."""
    parts = date_str.split('-') if date_str else []
    if len(parts) != 3:
        return False
    try:
        year, month = int(parts[0]), int(parts[1])
    except ValueError:
        return False
    return date_str in _fetch_month(year, month)
