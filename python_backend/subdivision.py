"""할 일 세분화 스키마 + 프롬프트.

일정관리 에이전트(main.py의 세분화 모드)와 자동 배치(scheduling/)가 함께 쓰므로,
순환 import를 피하려고 중립 모듈로 분리해 둔다.

세분화는 "언제(몇시)"가 아니라 "얼마나 걸리는지(몇분)"만 정한다. 실제 시각 배정은
자동 배치(scheduling/) 에이전트의 몫이라 역할을 분리했다 — 세분화 시점엔 그 할 일이
언제 실행될지 알 수도 없어서(예: 오후에 추가한 할 일에 09:00을 억지로 붙이는 게
애초에 의미가 없었다), 시간 계산은 스케줄링에게 맡긴다.
"""

import math

from pydantic import BaseModel


class SaveItem(BaseModel):
    title: str
    duration_min: int  # 이 단계에 걸리는 시간(분)
    priority: int  # 1~3, 클수록 중요


class SubdivisionResult(BaseModel):
    subtasks: list[SaveItem]


def _step_range(total_minutes, minute_interval):
    # 단계 하나가 minute_interval분을 못 넘으니, 목표 합계를 채우려면 최소
    # ceil(합계/단위)개가 필요하다. 3~8개로 고정하면 2시간·5분 같은 조합이 불가능해진다.
    if not total_minutes:
        return 3, 8
    lo = max(3, math.ceil(total_minutes / max(minute_interval, 1)))
    return lo, max(8, lo + 2)


def build_subdivision_system_prompt(task_title, minute_interval, target_hours):
    total_minutes = int(float(target_hours) * 60) if target_hours else None
    lo, hi = _step_range(total_minutes, minute_interval)
    if total_minutes:
        hours_line = (
            f'\n- 전체 합쳐서 총 {total_minutes}분({target_hours}시간) 정도가 되도록'
            f' duration_min들의 합을 맞춰줘. 합계를 맞추느라 단계 수가 많아지는 건 괜찮지만,'
            f' 단계 하나가 {minute_interval}분을 넘으면 절대 안 돼.'
        )
    else:
        hours_line = ''

    return f"""
너는 ADHD를 위한 일정 세분화 전문가야. 아래 규칙을 반드시 지켜!

작업: '{task_title}'를 세분화해.{hours_line}

규칙:
1. 각 단계의 duration_min(분)은 {minute_interval}분을 넘지 않게 해줘. 필요하면 그보다
   짧아도 돼(예: "스쿼트 10분"처럼 실제로 걸릴 만한 시간으로).
2. 행동이 매우 구체적이어야 해. ("공부하기" X → "교재 3페이지 읽기" O)
3. 첫 단계는 시작하기 쉬운 아주 작은 행동으로 만들어줘.
4. 시각(몇시몇분)은 신경 쓰지 마 — 언제 할지는 나중에 별도로 정해져. duration_min만 정확히.
5. 우선도는 1~3 사이 정수로 채워줘.
6. subtasks를 {lo}~{hi}개로 만들어줘.
"""


def normalize_subtasks(result: SubdivisionResult, minute_interval, target_hours=None) -> SubdivisionResult:
    # 순서·우선도처럼 정확해야 하는 값은 LLM 출력을 그대로 믿지 않고 코드로 보정한다.
    cap = max(int(minute_interval or 1), 1)
    cleaned = [
        SaveItem(
            title=s.title.strip(),
            duration_min=min(max(int(s.duration_min), 1), cap),
            priority=min(max(int(s.priority), 1), 3),
        )
        for s in result.subtasks
        if s.title and s.title.strip()
    ]
    if target_hours:
        target = int(float(target_hours) * 60)
        total = sum(s.duration_min for s in cleaned)
        if abs(total - target) > cap:
            print(f'⚠️ 세분화 합계 {total}분 ≠ 목표 {target}분 (재분배는 하지 않음)')
    return SubdivisionResult(subtasks=cleaned)
