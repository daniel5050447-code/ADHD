from pydantic import BaseModel


class ScheduledSlot(BaseModel):
    ref: str  # 백엔드가 부여한 식별자('t1', 's2-1') — 그대로 되돌려받는다
    title: str
    order: int  # 1부터 시작하는 순서 — 정확한 시각은 정하지 않는다
    duration_min: int


class BreakSlot(BaseModel):
    order: int  # 이 순서 뒤에 쉬는 시간을 넣으라는 뜻
    duration_min: int
    label: str


class ScheduleResult(BaseModel):
    slots: list[ScheduledSlot]
    breaks: list[BreakSlot]
    summary: str
