from datetime import date
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, NonNegativeInt, PositiveInt


class ListingInput(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    model: str = Field(min_length=1, max_length=64)
    storage: str = Field(min_length=1, max_length=16)
    asking_price: float = Field(gt=0, allow_inf_nan=False, strict=True)
    battery_health: int | None = Field(default=None, ge=1, le=100, strict=True)
    listed_condition: str | None = Field(default=None, max_length=200)
    screen_condition: str | None = Field(default=None, max_length=200)
    repairs: str | None = Field(default=None, max_length=250)
    known_defects: str | None = Field(default=None, max_length=500)
    inclusions: str | None = Field(default=None, max_length=250)
    network_lock: str | None = Field(default=None, max_length=100)
    activation_locked: bool | None = None


class ComparableListing(BaseModel):
    id: str
    model: str
    storage: str
    asking_price: int
    location: str
    listed_on: date | None
    age_days: int | None
    source: Literal["sample", "collected", "generated"] = "sample"
    battery_health: int | None
    listed_condition: str | None
    repairs: str | None
    defect_code: str | None = None
    defect_codes: tuple[str, ...] = ()


class MatchFilter(BaseModel):
    field: Literal["repairs", "listed_condition", "battery_health"]
    value: str
    matching_count: int
    applied: bool


class PriceComparison(BaseModel):
    low: int
    high: int
    median: float
    minimum: int
    maximum: int
    position: Literal["below", "within", "above"]
    difference: float


class MatchedPricePair(BaseModel):
    battery_health: int | None = Field(ge=1, le=100)
    listed_condition: str | None = None
    repairs: str | None
    working_price: PositiveInt
    fault_price: PositiveInt


class AdjustmentEvidence(BaseModel):
    model: str
    storage: str
    defect_codes: frozenset[str] = Field(min_length=1)
    listed_condition: str | None
    sample_start: date
    sample_end: date
    pairs: list[MatchedPricePair]


class PriceAdjustment(BaseModel):
    deduction: PositiveInt
    reference_low: int
    reference_high: int
    sample_pairs: int
    sample_start: date
    sample_end: date


class AIDefectLine(BaseModel):
    faults: list[str]
    amount: NonNegativeInt | None
    note: str


class AIDefectAdjustment(BaseModel):
    deduction: NonNegativeInt
    reference_low: int
    reference_high: int
    lines: list[AIDefectLine]


class DefectComparison(BaseModel):
    defect: str
    method: Literal["same_defect", "adjusted", "ai_adjusted"]
    adjustment: PriceAdjustment | AIDefectAdjustment | None = None


class DefectImpact(BaseModel):
    label: str
    status: Literal["matched", "adjusted", "included_in_condition", "unknown"]


class RepairImpact(BaseModel):
    label: str
    status: Literal["matched", "adjusted", "verify"]
    note: str
    reason: str | None = None
    amount: PositiveInt | None = None
    reference_low: int | None = None
    reference_high: int | None = None


class EvaluationVerdict(BaseModel):
    kind: Literal["price", "verify_before_buying", "reported_defects", "activation_locked", "unavailable"]
    headline: str
    summary: str | None = None
    next_step: str | None = None


class AccessoryValue(BaseModel):
    label: str
    status: Literal["included", "unestimated", "estimated", "seller_stated", "optional_add_on", "ai_estimated"]
    amount: PositiveInt | None = None
    low: PositiveInt | None = None
    high: PositiveInt | None = None
    observations: PositiveInt | None = None
    note: str | None = None


class ListingReading(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    field: Literal["known_defects", "repairs", "screen_condition"]
    original: str = Field(min_length=1, max_length=500)
    meaning: str = Field(min_length=1, max_length=240)
    question: str | None = Field(default=None, min_length=1, max_length=240)


class EvaluationResult(BaseModel):
    status: Literal["compared", "insufficient_data", "stopped"]
    reason: str | None = None
    currency: Literal["PHP"] = "PHP"
    source: Literal["sample_data", "collected_data", "supplemented_data"] = "sample_data"
    asking_price: float
    reference_date: date
    recency_days: int
    minimum_matches: int
    initial_count: int
    matched_count: int
    filters: list[MatchFilter]
    matches: list[ComparableListing]
    comparison: PriceComparison | None = None
    defect_comparison: DefectComparison | None = None
    defect_impacts: list[DefectImpact] = Field(default_factory=list)
    repair_impact: RepairImpact | None = None
    accessory_values: list[AccessoryValue] = Field(default_factory=list)
    readings: list[ListingReading] = Field(default_factory=list)
    ai_estimate_unavailable: bool = False
    verdict: EvaluationVerdict
    confidence: Literal["low", "medium", "high"] | None = None
    warnings: list[str]
    seller_questions: list[str]
