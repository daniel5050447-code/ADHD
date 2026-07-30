from pydantic import BaseModel


class ScheduledSlot(BaseModel):
    ref: str  # 백엔드가 부여한 식별자('t1', 's2-1') — 그대로 되돌려받는다
    title: str
    time: str  # "HH:MM"
    duration_min: int


class BreakSlot(BaseModel):
    time: str  # "HH:MM"
    duration_min: int
    label: str


class ScheduleResult(BaseModel):
    slots: list[ScheduledSlot]
    breaks: list[BreakSlot]
    summary: str
