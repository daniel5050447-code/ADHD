"""일정 자동 배치 프롬프트.

아래 상수들은 지금은 하드코딩이지만 추후 사용자 설정으로 뺄 예정이라 한곳에 모아둔다.
(점심시간/작업 시간대/쉬는 시간 주기 등)
"""

LUNCH_START = '12:00'
LUNCH_END = '13:00'
WORK_START = '09:00'
WORK_END = '22:00'
DEFAULT_DURATION_MIN = 30  # target_hours가 없는 할 일의 기본 소요 시간
BREAK_EVERY_MIN = 90       # 이 정도 연속되면 쉬는 시간을 넣는다
BREAK_DURATION_MIN = 10


def build_scheduling_system_prompt(date_str: str, day_name: str) -> str:
    return f"""
너는 ADHD 사용자를 위한 하루 시간표 배치 전문가야.
아래에 오늘 해야 할 항목들이 JSON으로 주어져. 각 항목을 하루 시간표에 배치해줘.

날짜: {date_str} ({day_name})

배치 규칙:
1. 작업 시간대는 {WORK_START} ~ {WORK_END} 야. 이 밖으로 나가지 마.
2. 점심시간 {LUNCH_START} ~ {LUNCH_END} 에는 어떤 항목도 배치하지 마. 이 시간은 비워둬.
3. 각 항목의 duration_min은 입력으로 준 값을 그대로 써. 임의로 바꾸지 마.
4. 항목끼리 시간이 겹치면 안 돼. 순서대로 이어붙이되 사이에 여유를 조금 둬도 좋아.
5. 약 {BREAK_EVERY_MIN}분 정도 연속으로 작업이 이어지면 breaks에 {BREAK_DURATION_MIN}분짜리 쉬는 시간을 넣어줘.
   쉬는 시간은 slots가 아니라 breaks에만 넣어.
6. priority가 높은(숫자가 큰) 항목을 되도록 이른 시간에 배치해줘.
7. 같은 부모(parent)에서 나온 하위 단계들은 원래 순서대로, 되도록 연달아 배치해줘.
8. 시간은 반드시 "HH:MM" 24시간 형식으로 써줘.

가장 중요한 규칙:
- 입력으로 준 각 항목의 ref 값을 slots에 **그대로** 써야 해. 새로 만들거나 바꾸지 마.
- 입력에 있는 모든 ref가 slots에 정확히 한 번씩만 나와야 해. 빠뜨리거나 중복하지 마.

summary에는 하루 배치를 2~3줄로 다정하게 요약해줘.
"""
