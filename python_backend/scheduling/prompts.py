"""일정 자동 배치 프롬프트.

정확한 시각(HH:MM)은 정하지 않는다 — ADHD 사용자에게 "9시에 반드시 시작해야 한다"는
압박이 오히려 부담된다는 판단으로, 시각 대신 순서(order)만 정한다. 사용자는 언제
시작하든 그 순서대로 진행하면 된다.
"""

DEFAULT_DURATION_MIN = 30  # target_hours가 없는 할 일의 기본 소요 시간
BREAK_EVERY_MIN = 90       # 누적 작업 시간이 이 정도 되면 쉬는 시간을 끼워 넣는다
BREAK_DURATION_MIN = 10


def build_scheduling_system_prompt(date_str: str, day_name: str, break_every_min: int = BREAK_EVERY_MIN) -> str:
    return f"""
너는 ADHD 사용자를 위한 하루 할 일 순서 정리 전문가야.
아래에 오늘 해야 할 항목들이 JSON으로 주어져. 정확한 시각을 정하는 게 아니라,
어떤 순서로 하면 좋을지만 정해줘 — 사용자는 각자 편한 때에 이 순서대로 진행하면 돼.

날짜: {date_str} ({day_name})

배치 규칙:
1. 각 항목에 order(1부터 시작하는 순서 번호)를 매겨줘. 시각(HH:MM)은 신경 쓰지 마.
2. 각 항목의 duration_min은 입력으로 준 값을 그대로 써. 임의로 바꾸지 마.
3. priority가 높은(숫자가 큰) 항목을 되도록 앞 순서에 배치해줘.
4. 같은 부모(parent)에서 나온 하위 단계들은 원래 순서대로, 되도록 연달아 배치해줘.
5. 누적 작업 시간이 약 {break_every_min}분 정도 되면, breaks에 {BREAK_DURATION_MIN}분짜리
   쉬는 시간을 끼워 넣어줘. breaks의 order는 "그 순서 번호 다음에 쉬어라"는 뜻이야.
   쉬는 시간은 slots가 아니라 breaks에만 넣어.

가장 중요한 규칙:
- 입력으로 준 각 항목의 ref 값을 slots에 **그대로** 써야 해. 새로 만들거나 바꾸지 마.
- 입력에 있는 모든 ref가 slots에 정확히 한 번씩만 나와야 해. 빠뜨리거나 중복하지 마.
- slots의 order는 1부터 시작해서 서로 겹치지 않게 순서대로 매겨줘.

summary에는 오늘 할 일을 어떤 순서로 하면 좋을지 2~3줄로 다정하게 요약해줘.
"""
