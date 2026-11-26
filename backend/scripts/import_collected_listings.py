"""Clean the collected workbook and build the app's labeled comparison CSV."""

import argparse
import csv
import math
import random
import re
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path
from statistics import median
from urllib.parse import parse_qs, urlsplit

from openpyxl import load_workbook

DATA_DIR = Path(__file__).resolve().parents[1] / "data"
CORE_FIELDS = (
    "id", "model", "storage", "asking_price", "location", "age_days",
    "battery_health", "listed_condition", "repairs", "has_defect",
)
METADATA = ("source", "observed_on", "source_row", "issues", "inclusions")
CONDITIONS = {
    "used like new": "Excellent", "use like new": "Excellent", "good as new": "Excellent",
    "used good": "Good", "good": "Good", "used fair": "Fair", "fair": "Fair", "new": "New",
}


def clean_text(value):
    return " ".join(str(value).split()) if value is not None else ""


def number(value):
    try:
        parsed = float(clean_text(value).replace(",", "").removeprefix("₱").strip())
        return parsed if math.isfinite(parsed) else None
    except ValueError:
        return None


def age(value):
    parsed = number(value)
    if parsed is not None:
        return int(parsed) if parsed >= 0 and parsed.is_integer() else ""
    match = re.fullmatch(r"(\d+)\s*(day|week|month|year)s?", clean_text(value), re.I)
    return int(match[1]) * {"day": 1, "week": 7, "month": 30, "year": 365}[match[2].lower()] if match else ""


def post_key(link):
    parts = urlsplit(clean_text(link))
    query = parse_qs(parts.query)
    if story := query.get("story_fbid"):
        return story[0]
    match = re.search(r"/(?:item|posts)/([^/]+)", parts.path)
    return match[1] if match else None


def collected_rows(workbook: Path, observed_on: date):
    book = load_workbook(workbook, read_only=True, data_only=True)
    counts = Counter()
    rows = []
    try:
        entries = iter(book.active.iter_rows())
        headers = next(entries)
        fields = {cell.value: index for index, cell in enumerate(headers) if cell.value}
        for index, cells in enumerate(entries, 2):
            if not any(cell.value is not None for cell in cells):
                continue

            def value(key):
                position = fields[key]
                return cells[position].value if position < len(cells) else None

            price = number(value("asking_price"))
            if price is None or price <= 0:
                counts["missing price"] += 1
                continue
            model = clean_text(value("model"))
            model = "iPhone X" if model.lower() == "iphone 10" else re.sub(r"^iphone\s*", "iPhone ", model.title(), flags=re.I)
            storage = re.sub(r"\s+", "", clean_text(value("storage"))).upper()
            if not model or not re.fullmatch(r"(?:64|128|256|512)GB|1TB", storage):
                counts["missing model or storage"] += 1
                continue
            battery = number(value("battery_health"))
            if battery is not None and "%" in (cells[fields["battery_health"]].number_format or ""):
                battery *= 100
            condition = clean_text(value("listed_condition")).lower().replace("_", " ")
            repair = clean_text(value("repairs")).lower().replace("_", " ")
            issue = clean_text(value("issues"))
            location = clean_text(value("location")).title()
            if location in {"Cagayan De Oro", "Cagayan De Oro City"}:
                location = "Cagayan de Oro"
            row = dict(
                id=f"collected-{index:03d}", model=model, storage=f"{storage[:-2]} {storage[-2:]}",
                asking_price=round(price), location=location or "Unknown", age_days=age(value("age_days")),
                battery_health=round(battery) if battery is not None and 1 <= battery <= 100 else "",
                listed_condition=CONDITIONS.get(condition, ""),
                repairs="No repairs" if repair in {"no repair", "no repairs"} else "Repairs reported" if repair else "",
                has_defect=int(bool(issue) or (number(value("has_defect")) or 0) > 0),
                source="collected", observed_on=observed_on.isoformat(), source_row=index,
                issues=issue, inclusions=clean_text(value("inclusions")),
            )
            rows.append((post_key(value("link")), row))
    finally:
        book.close()

    seen = set()
    deduped = []
    for key, row in rows:
        if key and key in seen:
            counts["duplicate post"] += 1
            continue
        if key:
            seen.add(key)
        deduped.append(row)

    prices = defaultdict(list)
    for row in deduped:
        prices[(row["model"], row["storage"])].append(row["asking_price"])
    cleaned = []
    for row in deduped:
        cohort = prices[(row["model"], row["storage"])]
        if len(cohort) >= 5 and row["asking_price"] < median(cohort) / 3:
            counts["extreme low price reviewed"] += 1
            print(f"Review worksheet row {row['source_row']}: {row['asking_price']} PHP")
        else:
            cleaned.append(row)
    return cleaned, counts


def supplemental_rows(collected, count):
    anchors = defaultdict(list)
    for row in collected:
        if not row["has_defect"] and row["listed_condition"] != "New":
            anchors[(row["model"], row["storage"])].append(row)
    if not anchors and count:
        raise ValueError("No usable collected listings to anchor the generated rows")
    randomizer = random.Random(1126)
    cohorts = list(anchors.values())
    for index in range(count):
        anchor = randomizer.choice(cohorts[index % len(cohorts)])
        yield anchor | {
            "id": f"generated-{index + 1:04d}", "source": "generated", "source_row": "",
            "asking_price": max(1, round(anchor["asking_price"] * randomizer.uniform(0.90, 1.10) / 50) * 50),
            "age_days": randomizer.randint(1, 75), "issues": "", "inclusions": "",
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("--observed-on", required=True, type=date.fromisoformat)
    args = parser.parse_args()
    with (DATA_DIR / "comparable_listings.csv").open(encoding="utf-8", newline="") as file:
        target = sum(1 for _ in csv.DictReader(file))
    cleaned, exclusions = collected_rows(args.workbook, args.observed_on)
    generated = list(supplemental_rows(cleaned, max(0, target - len(cleaned))))
    with (DATA_DIR / "collected_comparables.csv").open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=CORE_FIELDS + METADATA)
        writer.writeheader()
        writer.writerows(cleaned + generated)
    print(f"Collected: {len(cleaned)}; Generated: {len(generated)}; Total: {len(cleaned) + len(generated)}")
    print(dict(exclusions))


if __name__ == "__main__":
    main()
