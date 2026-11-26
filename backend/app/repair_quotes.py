import re
import sqlite3
from collections.abc import Callable
from contextlib import closing
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, ConfigDict, Field, field_validator

from .database import SAMPLE_REFERENCE_DATE, Dataset, load_baseline
from .defects import BROAD_FAULT_CODES, ReportedFault, normalized, reported_faults
from .evaluation import (
    MINIMUM_MATCHES, RECENCY_DAYS, SUPPORTED_STORAGE, buying_verdict, canonical_model,
    compare_prices, filter_matches,
)
from .models import ListingInput

QUOTE_AGE = timedelta(days=90)
PHILIPPINE_TIME = timezone(timedelta(hours=8))
SCHEMA = """
CREATE TABLE IF NOT EXISTS repair_quotes (
    id TEXT PRIMARY KEY,
    model TEXT NOT NULL,
    storage TEXT NOT NULL,
    fault_key TEXT NOT NULL,
    fault TEXT NOT NULL,
    amount INTEGER NOT NULL CHECK (amount > 0),
    source TEXT NOT NULL,
    location TEXT NOT NULL,
    quoted_on TEXT NOT NULL,
    UNIQUE (model, storage, fault_key, quoted_on, amount, source, location)
);
CREATE INDEX IF NOT EXISTS repair_quote_lookup
ON repair_quotes (model, storage, fault_key, quoted_on DESC);
"""


class QuoteTerms(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    fault: str = Field(min_length=1, max_length=500)
    amount: int = Field(strict=True, gt=0, le=1_000_000)
    source: str = Field(min_length=1, max_length=160)
    location: str = Field(min_length=1, max_length=100)
    quoted_on: date

    @field_validator("quoted_on", mode="before")
    @classmethod
    def parse_quote_date(cls, value):
        if isinstance(value, str) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", value):
            return value
        raise ValueError("Use a quote date in YYYY-MM-DD format.")


class SaveRepairQuote(QuoteTerms):
    listing: ListingInput


class RepairQuote(QuoteTerms):
    id: str


class WorkingPhoneRange(BaseModel):
    low: int
    high: int


class RepairQuoteLookup(BaseModel):
    faults: list[str]
    quotes: list[RepairQuote]
    base_range: WorkingPhoneRange | None = None


def initialize_repair_quotes(database: Path) -> None:
    with closing(sqlite3.connect(database)) as connection:
        connection.executescript(SCHEMA)


def quote_today() -> date:
    return datetime.now(PHILIPPINE_TIME).date()


def repair_quote_profile(listing: ListingInput) -> tuple[str, str, tuple[ReportedFault, ...]] | None:
    model = canonical_model(listing.model)
    compact_storage = re.sub(r"\s+", "", listing.storage).upper()
    storage = next((item for item in SUPPORTED_STORAGE if item.replace(" ", "") == compact_storage), None)
    if model is None or storage is None:
        return None
    assessment, _ = buying_verdict(listing)
    if assessment is None or assessment.kind != "reported_defects":
        return None
    faults = reported_faults(assessment.summary, preserve_details_for=BROAD_FAULT_CODES)
    return model, storage, tuple(faults)


def repair_fault_key(fault: ReportedFault) -> str:
    if fault.code is not None:
        if fault.code in BROAD_FAULT_CODES:
            return f"catalog:{fault.code}:{normalized(fault.label)}"
        return f"catalog:{fault.code}"
    return f"reported:{normalized(fault.label)}"


def require_repair_fault(listing: ListingInput, fault: str) -> tuple[str, str, ReportedFault]:
    if profile := repair_quote_profile(listing):
        model, storage, faults = profile
        requested = normalized(fault)
        for reported in faults:
            if normalized(reported.label) == requested:
                return model, storage, reported
    raise HTTPException(422, "Choose a reported fault for this listing.")


def repair_quote_router(
    database: Path, *, dataset: Dataset = "sample", reference_date: Callable[[], date] = lambda: SAMPLE_REFERENCE_DATE,
) -> APIRouter:
    router = APIRouter(prefix="/v1/repair-quotes")

    @router.post("/lookup", response_model=RepairQuoteLookup)
    def lookup(listing: ListingInput) -> RepairQuoteLookup:
        profile = repair_quote_profile(listing)
        if not profile or not profile[2]:
            return RepairQuoteLookup(faults=[], quotes=[])
        model, storage, faults = profile
        labels = {repair_fault_key(fault): fault.label for fault in faults}
        placeholders = ", ".join("?" for _ in labels)
        today = quote_today()
        with closing(sqlite3.connect(database)) as connection:
            connection.row_factory = sqlite3.Row
            rows = connection.execute(
                f"""
                SELECT id, fault_key, amount, source, location, quoted_on
                FROM repair_quotes
                WHERE model = ? AND storage = ? AND fault_key IN ({placeholders})
                  AND quoted_on BETWEEN ? AND ?
                ORDER BY quoted_on DESC, rowid DESC LIMIT 40
                """,
                (model, storage, *labels, (today - QUOTE_AGE).isoformat(), today.isoformat()),
            ).fetchall()
        quotes = []
        for row in rows:
            fields = dict(row)
            fields["fault"] = labels[fields.pop("fault_key")]
            quotes.append(RepairQuote(**fields))
        comparable_rows, _, _ = load_baseline(database, model, storage, reference_date(), RECENCY_DAYS, dataset, MINIMUM_MATCHES)
        base_range = None
        if len(comparable_rows) >= MINIMUM_MATCHES:
            matches, _ = filter_matches(listing, comparable_rows)
            comparison = compare_prices([row.asking_price for row in matches], listing.asking_price)
            base_range = WorkingPhoneRange(low=comparison.low, high=comparison.high)
        return RepairQuoteLookup(faults=list(labels.values()), quotes=quotes, base_range=base_range)

    @router.post("", response_model=RepairQuote)
    def save(request: SaveRepairQuote) -> RepairQuote:
        model, storage, fault = require_repair_fault(request.listing, request.fault)
        age = quote_today() - request.quoted_on
        if not timedelta(0) <= age <= QUOTE_AGE:
            raise HTTPException(422, "Use a quote from the past 90 days.")
        terms = (
            model, storage, repair_fault_key(fault), request.quoted_on.isoformat(),
            request.amount, request.source, request.location,
        )
        with closing(sqlite3.connect(database)) as connection, connection:
            connection.execute(
                """
                INSERT INTO repair_quotes
                    (id, fault, model, storage, fault_key, quoted_on, amount, source, location)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (model, storage, fault_key, quoted_on, amount, source, location)
                DO NOTHING
                """,
                (uuid4().hex, fault.label, *terms),
            )
            quote_id, = connection.execute(
                """
                SELECT id FROM repair_quotes
                WHERE model = ? AND storage = ? AND fault_key = ? AND quoted_on = ?
                  AND amount = ? AND source = ? AND location = ?
                """,
                terms,
            ).fetchone()
        return RepairQuote(
            id=quote_id, fault=fault.label, amount=request.amount, source=request.source,
            location=request.location, quoted_on=request.quoted_on.isoformat(),
        )

    return router
