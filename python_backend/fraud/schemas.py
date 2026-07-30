from typing import Literal

from pydantic import BaseModel


class DetectionResult(BaseModel):
    clause: str
    is_suspicious: bool
    reason: str


class IndexedDetection(BaseModel):
    index: int  # 입력 조항 번호(1부터) — clause 원문은 모델이 아니라 우리 쪽 리스트에서 그대로 씀
    is_suspicious: bool
    reason: str


class DetectionBatchResult(BaseModel):
    detections: list[IndexedDetection]


class VerificationResult(BaseModel):
    clause: str
    source: Literal['law', 'web', 'standard_practice']
    confirmed: bool
    reason: str


class UnfairClause(BaseModel):
    clause: str
    reason: str
    severity: Literal['low', 'medium', 'high']
    sources: list[str]


class JudgmentResult(BaseModel):
    risk_score: int  # 0~100
    is_suspicious: bool
    unfair_clauses: list[UnfairClause]
    summary: str
