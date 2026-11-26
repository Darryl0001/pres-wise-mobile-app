import csv
import json
import sqlite3
from contextlib import closing
from datetime import date, timedelta
from functools import cache
from hashlib import sha256
from io import StringIO
from itertools import chain
from pathlib import Path
from typing import Literal

from pydantic import TypeAdapter

from .models import AdjustmentEvidence, ComparableListing

DATA_DIR = Path(__file__).resolve().parents[1] / "data"
DEFAULT_DATABASE = DATA_DIR / "second_look.sqlite3"
SAMPLE_FILE = DATA_DIR / "comparable_listings.csv"
COLLECTED_FILE = DATA_DIR / "collected_comparables.csv"
Dataset = Literal["sample", "collected"]
DEFECT_SAMPLE_FILE = DATA_DIR / "defective_listings.json"
ADJUSTMENTS_FILE = DATA_DIR / "price_adjustments.json"
SAMPLE_REFERENCE_DATE = date(2026, 11, 21)
LEGACY_SAMPLE_GROUPS = {
    "13-128": 12,
    "13-128-excluded": 2,
    "13-256-high": 8,
    "13-256-low": 9,
    "14-128": 3,
    "15-128": 12,
    "11-64": 9,
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS comparable_listings (
    id TEXT PRIMARY KEY,
    model TEXT NOT NULL,
    storage TEXT NOT NULL,
    asking_price INTEGER NOT NULL CHECK (asking_price > 0),
    location TEXT NOT NULL,
    listed_on TEXT NOT NULL,
    battery_health INTEGER CHECK (battery_health BETWEEN 1 AND 100),
    listed_condition TEXT,
    repairs TEXT,
    has_defect INTEGER NOT NULL CHECK (has_defect IN (0, 1)),
    defect_code TEXT,
    defect_codes TEXT,
    source TEXT NOT NULL DEFAULT 'sample',
    observed_on TEXT
);

CREATE INDEX IF NOT EXISTS comparable_model_storage_date
ON comparable_listings (model, storage, listed_on);

CREATE TABLE IF NOT EXISTS comparable_seed (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    fingerprint TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS collected_comparable_seed (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    fingerprint TEXT NOT NULL
);
"""


def _listed_on(row: dict) -> str:
    if not row["age_days"] and row["age_days"] != 0:
        return ""
    observed_on = row.get("observed_on")
    reference_date = date.fromisoformat(observed_on) if observed_on else SAMPLE_REFERENCE_DATE
    return (reference_date - timedelta(days=int(row["age_days"]))).isoformat()


def initialize(path: Path, *, include_collected: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    sample = SAMPLE_FILE.read_text(encoding="utf-8")
    defect_sample = DEFECT_SAMPLE_FILE.read_text(encoding="utf-8")
    fingerprint = sha256(f"{SAMPLE_REFERENCE_DATE}\n{sample}\n{defect_sample}".encode("utf-8")).hexdigest()
    defect_rows = []
    for profile in json.loads(defect_sample):
        listings = profile.pop("listings")
        defect_rows.extend(profile | row | {"has_defect": 1} for row in listings)
    collected = COLLECTED_FILE.read_text(encoding="utf-8") if include_collected else ""
    collected_fingerprint = sha256(collected.encode("utf-8")).hexdigest()
    collected_rows = list(csv.DictReader(StringIO(collected)))
    if collected_rows:
        # Import locally normalized defect profiles without making unknown faults exact matches.
        from .defects import reported_faults

        for row in collected_rows:
            faults = reported_faults(row["issues"])
            if faults and all(fault.code for fault in faults):
                row["defect_codes"] = sorted({fault.code for fault in faults})
    rows = [
        (
            row["id"],
            row["model"],
            row["storage"],
            int(row["asking_price"]),
            row["location"],
            _listed_on(row),
            int(row["battery_health"]) if row["battery_health"] else None,
            row["listed_condition"] or None,
            row.get("repairs") or None,
            int(row["has_defect"]),
            row.get("defect_code"),
            json.dumps(row["defect_codes"]) if row.get("defect_codes") else None,
            row.get("source", "sample"),
            row.get("observed_on"),
        )
        for row in chain(csv.DictReader(StringIO(sample)), defect_rows, collected_rows)
    ]
    with closing(sqlite3.connect(path)) as connection, connection:
        connection.executescript(SCHEMA)
        connection.execute("BEGIN IMMEDIATE")
        columns = {column[1] for column in connection.execute("PRAGMA table_info(comparable_listings)")}
        if "defect_code" not in columns:
            connection.execute("ALTER TABLE comparable_listings ADD COLUMN defect_code TEXT")
        if "defect_codes" not in columns:
            connection.execute("ALTER TABLE comparable_listings ADD COLUMN defect_codes TEXT")
        if "source" not in columns:
            connection.execute("ALTER TABLE comparable_listings ADD COLUMN source TEXT NOT NULL DEFAULT 'sample'")
        if "observed_on" not in columns:
            connection.execute("ALTER TABLE comparable_listings ADD COLUMN observed_on TEXT")
        previous = connection.execute(
            "SELECT fingerprint FROM comparable_seed WHERE id = 1"
        ).fetchone()
        if previous is None:
            connection.executemany(
                "DELETE FROM comparable_listings WHERE id = ?",
                (
                    (f"{prefix}-{number:02d}",)
                    for prefix, count in LEGACY_SAMPLE_GROUPS.items()
                    for number in range(1, count + 1)
                ),
            )
        if previous != (fingerprint,):
            connection.execute("DELETE FROM comparable_listings WHERE id GLOB 'demo-*'")
            connection.execute(
                """
                INSERT INTO comparable_seed (id, fingerprint) VALUES (1, ?)
                ON CONFLICT (id) DO UPDATE SET fingerprint = excluded.fingerprint
                """,
                (fingerprint,),
            )
        if include_collected and connection.execute(
            "SELECT fingerprint FROM collected_comparable_seed WHERE id = 1"
        ).fetchone() != (collected_fingerprint,):
            connection.execute("DELETE FROM comparable_listings WHERE source IN ('collected', 'generated')")
            connection.execute(
                """
                INSERT INTO collected_comparable_seed (id, fingerprint) VALUES (1, ?)
                ON CONFLICT (id) DO UPDATE SET fingerprint = excluded.fingerprint
                """,
                (collected_fingerprint,),
            )
        connection.executemany(
            """
            INSERT INTO comparable_listings
                (id, model, storage, asking_price, location, listed_on,
                 battery_health, listed_condition, repairs, has_defect, defect_code, defect_codes, source, observed_on)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO NOTHING
            """,
            rows,
        )


def load_comparables(
    path: Path, model: str, storage: str, as_of: date, recency_days: int,
    *, defect_codes: frozenset[str] = frozenset(), dataset: Dataset = "sample",
) -> list[ComparableListing]:
    with closing(sqlite3.connect(path)) as connection:
        connection.row_factory = sqlite3.Row
        rows = connection.execute(
            """
            SELECT id, model, storage, asking_price, location, listed_on,
                   battery_health, listed_condition, repairs, defect_code, defect_codes, source
            FROM comparable_listings
            WHERE model = ? AND storage = ? AND has_defect = ?
              AND ((? = 'sample' AND source = 'sample') OR
                   (? = 'collected' AND source IN ('collected', 'generated') AND listed_condition IS NOT 'New'))
              AND COALESCE(NULLIF(listed_on, ''), observed_on) BETWEEN ? AND ?
            ORDER BY asking_price, id
            """,
            (
                model, storage, int(bool(defect_codes)), dataset, dataset,
                (as_of - timedelta(days=recency_days)).isoformat(), as_of.isoformat(),
            ),
        ).fetchall()
    matches = []
    for row in rows:
        fields = dict(row)
        saved_codes = fields.pop("defect_codes")
        legacy_code = fields["defect_code"]
        if saved_codes:
            row_codes = tuple(sorted(json.loads(saved_codes)))
        elif legacy_code == "face_id_and_screen_damage":
            row_codes = ("face_id_failure", "screen_crack")
        else:
            row_codes = (legacy_code,) if legacy_code else ()
        if frozenset(row_codes) == defect_codes and (not defect_codes or row["source"] != "generated"):
            if len(row_codes) == 1:
                fields["defect_code"] = row_codes[0]
            listed_on = date.fromisoformat(row["listed_on"]) if row["listed_on"] else None
            fields["listed_on"] = listed_on
            matches.append(ComparableListing(
                **fields,
                defect_codes=row_codes,
                age_days=(as_of - listed_on).days if listed_on else None,
            ))
    return matches


def load_baseline(
    path: Path, model: str, storage: str, as_of: date, recency_days: int, dataset: Dataset, minimum: int,
) -> tuple[list[ComparableListing], date, Dataset]:
    rows = load_comparables(path, model, storage, as_of, recency_days, dataset=dataset)
    if dataset == "sample":
        return rows, as_of, dataset
    if not rows:
        return load_comparables(path, model, storage, SAMPLE_REFERENCE_DATE, recency_days), SAMPLE_REFERENCE_DATE, "sample"
    gathered = [row for row in rows if row.source == "collected"]
    generated = [row for row in rows if row.source == "generated"]
    needed = min(len(generated), max(0, minimum - len(gathered)))
    if needed:
        gathered += [generated[(2 * index + 1) * len(generated) // (2 * needed)] for index in range(needed)]
    return sorted(gathered, key=lambda row: (row.asking_price, row.id)), as_of, dataset


@cache
def load_adjustment_evidence() -> tuple[AdjustmentEvidence, ...]:
    return TypeAdapter(tuple[AdjustmentEvidence, ...]).validate_json(ADJUSTMENTS_FILE.read_bytes())
