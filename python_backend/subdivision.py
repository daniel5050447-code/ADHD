"""할 일 세분화 스키마 + 프롬프트.

일정관리 에이전트(main.py의 세분화 모드)와 자동 배치(scheduling/)가 함께 쓰므로,
순환 import를 피하려고 중립 모듈로 분리해 둔다.
"""

from pydantic import BaseModel


class SaveItem(BaseModel):
    title: str
    time: str  # "HH:MM"
    priority: int  # 1~3, 클수록 중요


class SubdivisionResult(BaseModel):
    subtasks: list[SaveItem]


def build_subdivision_system_prompt(task_title, minute_interval, target_hours):
    total_minutes = int(float(target_hours) * 60) if target_hours else None
    if total_minutes:
        end_h = (9 * 60 + total_minutes) // 60
        end_m = (9 * 60 + total_minutes) % 60
        hours_line = (
            f'\n- 시작 시간은 09:00이고, 총 {total_minutes}분({target_hours}시간) 동안 진행해야 해.'
            f'\n- 마지막 단계가 {end_h:02d}:{end_m:02d} 즈음에 끝나도록 시간 배분을 맞춰줘.'
        )
    else:
        hours_line = '\n- 시작 시간은 09:00으로 설정하고, 각 단계를 순서대로 배분해줘.'

    return f"""
너는 ADHD를 위한 일정 세분화 전문가야. 아래 규칙을 반드시 지켜!

작업: '{task_title}'를 세분화해.{hours_line}

규칙:
1. 각 단계는 {minute_interval}분 이내로 끝낼 수 있게 쪼개줘.
2. 행동이 매우 구체적이어야 해. ("공부하기" X → "교재 3페이지 읽기" O)
3. 첫 단계는 시작하기 쉬운 아주 작은 행동으로 만들어줘.
4. 시간은 반드시 "09:00" 같은 HH:MM 형식으로 써줘.
5. 우선도는 1~3 사이 정수로 채워줘.
6. 총 시간을 균등하게 나눠서 subtasks를 3~8개로 만들어줘.
"""
