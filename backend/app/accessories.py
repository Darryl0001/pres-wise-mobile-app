import logging
import re
from collections.abc import Callable
from datetime import date, timedelta
from decimal import Decimal
from functools import cache
from statistics import median

from pydantic import BaseModel, Field, HttpUrl, PositiveInt, TypeAdapter, ValidationError

from .database import DATA_DIR
from .defects import normalized
from .models import AccessoryValue

ACCESSORY_PRICES = DATA_DIR / "accessory_prices.json"
logger = logging.getLogger("uvicorn.error").getChild("accessories")
QUOTE_AGE = timedelta(days=90)
MINIMUM_OBSERVATIONS = 3
PREFIX = re.compile(r"^(?:(?:comes? with|include[sd]?|with|free|genuine|an?)\s+)+")
ABSENT = re.compile(r"^(?:no|without|wala(?:ng)?)\b")
SEPARATE = re.compile(r"\b(?:sold separately|not included|(?:optional )?add[ -]?on)\b", re.I)
EXTRA_SUFFIX = re.compile(r"^\s*(?:extra\b|on top\b|separately\b)", re.I)
NUMBER = r"\d+(?:,\d{3})*(?:\.\d{1,2})?(?![\w,.])"
CURRENCY = r"(?:₱|\bPHP(?=\s*\d)|\bP(?=\s*\d))"
AMOUNT = rf"(?P<amount>{NUMBER})"
VALUE_PRICE = re.compile(
    rf"\b(?:worth|woth|valued at|retails? for|retail price|priced at)\s*[:=]?\s*(?:{CURRENCY}\s*)?{AMOUNT}"
    rf"(?:\s*(?:pesos?|PHP)\b)?", re.I,
)
ADD_ON_PRICE = re.compile(
    rf"\b(?:add\b|(?:for\s+)?(?:an\s+)?(?:additional|extra)(?: charge of)?|(?:optional\s+)?add[ -]?on|sold separately(?: for)?)"
    rf"\s*[:=]?\s*(?:{CURRENCY}\s*)?{AMOUNT}(?:\s*(?:pesos?|PHP)\b)?", re.I,
)
EXPLICIT_PRICE = re.compile(
    rf"{CURRENCY}\s*(?P<prefixed>{NUMBER})|(?<![\w,.])(?P<suffixed>{NUMBER})\s*(?:pesos?|PHP)\b", re.I,
)
BASIC = re.compile(
    r"(?:generic |basic |original |phone )*(?:box|case|cable|charger|manual|"
    r"charging (?:cord|cable|brick|adapter)|(?:usb c|lightning) (?:cord|cable)|screen protector|freebie)s?"
)


class AccessoryObservation(BaseModel):
    listed_on: date
    asking_price: PositiveInt
    source_url: HttpUrl


class AccessoryEvidence(BaseModel):
    model_name: str = Field(min_length=1)
    aliases: list[str] = Field(default_factory=list)
    observations: list[AccessoryObservation]


EstimateAccessories = Callable[[list[AccessoryValue]], list[AccessoryValue]]


def reported_price(label: str) -> AccessoryValue | None:
    add_on = ADD_ON_PRICE.search(label)
    match = add_on or VALUE_PRICE.search(label) or EXPLICIT_PRICE.search(label)
    if match is None:
        return None
    amounts = match.groupdict()
    price = next(value for value in amounts.values() if value is not None)
    amount = round(Decimal(price.replace(",", "")))
    if amount <= 0:
        return None
    tail = label[match.end():]
    extra_suffix = EXTRA_SUFFIX.match(tail)
    separate = add_on is not None or SEPARATE.search(label) is not None or extra_suffix is not None
    item = SEPARATE.sub("", label[:match.start()]).strip(" .:-(")
    item = re.sub(r"\s+(?:with|for)$", "", item, flags=re.I)
    if not item:
        if extra_suffix:
            tail = tail[extra_suffix.end():]
        item = re.sub(r"^\s*(?:for\s+)?(?:the\s+)?", "", tail, flags=re.I).strip(" .:-)")
    if not item:
        return None
    return AccessoryValue(
        label=item,
        status="optional_add_on" if separate else "seller_stated",
        amount=amount,
        note="Extra charge for this item." if separate else "Amount stated in the listing.",
    )


@cache
def accessory_catalog() -> dict[str, AccessoryEvidence]:
    try:
        records = TypeAdapter(list[AccessoryEvidence]).validate_json(ACCESSORY_PRICES.read_bytes())
    except (OSError, ValidationError):
        logger.warning("Could not load the accessory price catalog. Accessory values are unavailable.")
        return {}
    return {
        key: record for record in records
        for alias in [record.model_name, *record.aliases]
        if (key := normalized(alias)) is not None
    }


def accessory_values(
    inclusions: str | None, as_of: date, estimate: EstimateAccessories | None = None,
) -> list[AccessoryValue]:
    if normalized(inclusions) in (None, "none", "n/a", "unit only", "phone only"):
        return []
    results: dict[str, AccessoryValue] = {}
    for clause in re.split(r",(?!\d{3}\b)|[;\n•]+|\s+(?:but|pero)\s+", inclusions or "", flags=re.I):
        if ABSENT.search(normalized(clause) or ""):
            continue
        for raw in re.split(r"\s+(?:and|at|&|\+)\s+", clause, flags=re.I):
            label = raw.strip(" .")
            key = PREFIX.sub("", normalized(label) or "")
            if not key or key in {"none", "unit only", "phone only"} or ABSENT.search(key):
                continue
            if price := reported_price(label):
                results.setdefault(key, price)
                continue
            if SEPARATE.search(key):
                continue
            if BASIC.fullmatch(key):
                results.setdefault(key, AccessoryValue(label=label, status="included"))
                continue
            evidence = accessory_catalog().get(key)
            if evidence is None:
                results.setdefault(key, AccessoryValue(
                    label=label, status="unestimated",
                    note="Ask for the exact model and condition if this accessory matters to you.",
                ))
                continue
            observations = {
                item.source_url: item.asking_price for item in evidence.observations
                if as_of - QUOTE_AGE <= item.listed_on <= as_of
            }
            if len(observations) >= MINIMUM_OBSERVATIONS:
                row = AccessoryValue(
                    label=evidence.model_name, status="estimated",
                    amount=round(median(observations.values())), observations=len(observations),
                )
            else:
                row = AccessoryValue(
                    label=evidence.model_name, status="unestimated",
                    note="Too few recent used asking prices for this accessory.",
                )
            results.setdefault(evidence.model_name, row)
    rows = list(results.values())
    return estimate(rows) if estimate else rows
