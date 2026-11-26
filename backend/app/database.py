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

from pydantic import TypeAdapter

from .models import AdjustmentEvidence, ComparableListing

DATA_DIR = Path(__file__).resolve().parents[1] / "data"
DEFAULT_DATABASE = DATA_DIR / "second_look.sqlite3"
SAMPLE_FILE = DATA_DIR / "comparable_listings.csv"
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
    defect_codes TEXT
);

CREATE INDEX IF NOT EXISTS comparable_model_storage_date
ON comparable_listings (model, storage, listed_on);

CREATE TABLE IF NOT EXISTS comparable_seed (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    fingerprint TEXT NOT NULL
);
"""


def initialize(path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    sample = SAMPLE_FILE.read_text(encoding="utf-8")
    defect_sample = DEFECT_SAMPLE_FILE.read_text(encoding="utf-8")
    fingerprint = sha256(f"{SAMPLE_REFERENCE_DATE}\n{sample}\n{defect_sample}".encode("utf-8")).hexdigest()
    defect_rows = []
    for profile in json.loads(defect_sample):
        listings = profile.pop("listings")
        defect_rows.extend(profile | row | {"has_defect": 1} for row in listings)
    rows = [
        (
            row["id"],
            row["model"],
            row["storage"],
            int(row["asking_price"]),
            row["location"],
            (SAMPLE_REFERENCE_DATE - timedelta(days=int(row["age_days"]))).isoformat(),
            int(row["battery_health"]) if row["battery_health"] else None,
            row["listed_condition"] or None,
            row.get("repairs") or None,
            int(row["has_defect"]),
            row.get("defect_code"),
            json.dumps(row["defect_codes"]) if row.get("defect_codes") else None,
        )
        for row in chain(csv.DictReader(StringIO(sample)), defect_rows)
    ]
    with closing(sqlite3.connect(path)) as connection, connection:
        connection.executescript(SCHEMA)
        connection.execute("BEGIN IMMEDIATE")
        columns = {column[1] for column in connection.execute("PRAGMA table_info(comparable_listings)")}
        if "defect_code" not in columns:
            connection.execute("ALTER TABLE comparable_listings ADD COLUMN defect_code TEXT")
        if "defect_codes" not in columns:
            connection.execute("ALTER TABLE comparable_listings ADD COLUMN defect_codes TEXT")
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
        connection.executemany(
            """
            INSERT INTO comparable_listings
                (id, model, storage, asking_price, location, listed_on,
                 battery_health, listed_condition, repairs, has_defect, defect_code, defect_codes)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO NOTHING
            """,
            rows,
        )


def load_comparables(
    path: Path, model: str, storage: str, as_of: date, recency_days: int,
    *, defect_codes: frozenset[str] = frozenset(),
) -> list[ComparableListing]:
    with closing(sqlite3.connect(path)) as connection:
        connection.row_factory = sqlite3.Row
        rows = connection.execute(
            """
            SELECT id, model, storage, asking_price, location, listed_on,
                   battery_health, listed_condition, repairs, defect_code, defect_codes
            FROM comparable_listings
            WHERE model = ? AND storage = ? AND has_defect = ?
              AND listed_on BETWEEN ? AND ?
            ORDER BY asking_price, id
            """,
            (
                model, storage, int(bool(defect_codes)),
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
        if frozenset(row_codes) == defect_codes:
            if len(row_codes) == 1:
                fields["defect_code"] = row_codes[0]
            matches.append(ComparableListing(
                **fields,
                defect_codes=row_codes,
                age_days=(as_of - date.fromisoformat(row["listed_on"])).days,
            ))
    return matches


@cache
def load_adjustment_evidence() -> tuple[AdjustmentEvidence, ...]:
    return TypeAdapter(tuple[AdjustmentEvidence, ...]).validate_json(ADJUSTMENTS_FILE.read_bytes())
