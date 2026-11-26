import re
from collections.abc import Collection
from dataclasses import dataclass
from functools import cache

from pydantic import BaseModel, TypeAdapter

from .database import DATA_DIR

BROAD_FAULT_CODES = frozenset({
    "camera_issue", "charging_issue", "display_artifacts", "front_camera_issue",
    "minor_scratches", "mobile_data_issue", "screen_issue", "sim_tray_issue", "speaker_issue", "unknown_parts",
})

UNKNOWN = {"", "unknown", "n/a", "not sure", "not disclosed", "not reported", "not supplied"}
NO_DEFECTS = {
    "none", "no", "no issue", "no issues", "no known issues", "no defect", "no defects", "no known defects",
    "no reported defects", "no damage", "all working", "everything works", "fully functional", "no unknown parts",
    "no reset issues", "no reset or update issues", "no reset or update restrictions",
    "no reset and update issues", "no reset and update restrictions",
    "no activation lock", "no icloud lock", "can reset and update",
    "can be reset and updated", "reset and activation verified", "no face id issues",
    "face id works", "face id works fine", "face id working", "face id is working",
    "screen works", "display works", "touch works", "touch still works",
    "touchscreen works", "touch is working", "working touch", "touch responds",
    "gumagana pa yung touch", "gumagana pa ang touch", "gumagana ang touch",
}
CLAUSE_SEPARATOR = re.compile(r"[,;.!•\n]+|\s+(?:and|at|&|\+|but|pero|/)\s+", re.IGNORECASE)
REPORT_PREFIX = re.compile(r"^(?:(?:the )?seller (?:says|reports)(?: that)?|has|with)\s+")


class DefectDefinition(BaseModel):
    label: str
    component: str
    pattern: re.Pattern
    next_step: str
    inspection_rule: str | None = None
    verify_before_estimate: bool = False
    replaces: tuple[str, ...] = ()
    included_in_conditions: tuple[str, ...] = ()


@dataclass(frozen=True)
class ReportedFault:
    label: str
    code: str | None = None


def normalized(value: str | None) -> str | None:
    text = " ".join((value or "").lower().replace("-", " ").replace("’", "'").split())
    text = re.sub(r"^used,\s*", "", text)
    return None if text in UNKNOWN else text


def reported_claim(value: str | None) -> str:
    return REPORT_PREFIX.sub("", normalized(value) or "")


@cache
def defect_catalog() -> dict[str, DefectDefinition]:
    return TypeAdapter(dict[str, DefectDefinition]).validate_json(
        (DATA_DIR / "defects.json").read_bytes()
    )


def match_defect(claim: str) -> str | None:
    for code, defect in defect_catalog().items():
        if defect.pattern.fullmatch(claim):
            return code
    return None


def reported_faults(
    summary: str | None, *, preserve_details_for: Collection[str] = (),
) -> list[ReportedFault]:
    clauses = [
        (raw.strip(), claim)
        for raw in CLAUSE_SEPARATOR.split(summary or "")
        if (claim := reported_claim(raw))
    ]
    catalog = defect_catalog()
    faults: dict[str | tuple[str, str], ReportedFault] = {}
    index = 0
    while index < len(clauses):
        raw, claim = clauses[index]
        index += 1
        if index < len(clauses) and f"{claim} and {clauses[index][1]}" in NO_DEFECTS:
            index += 1
            continue
        # Keep a qualifier such as "touch still works" attached to the screen crack.
        code = match_defect(f"{claim}, {clauses[index][1]}") if index < len(clauses) else None
        if code is not None:
            index += 1
        else:
            code = match_defect(claim)
        if code is not None:
            label = catalog[code].label
            if code in preserve_details_for:
                faults.setdefault((code, claim), ReportedFault(raw, code))
            else:
                faults[code] = ReportedFault(label[0].upper() + label[1:], code)
        elif claim not in NO_DEFECTS and not any(
            claim.startswith(prefix) and match_defect(claim.removeprefix(prefix))
            for prefix in ("no ", "without ")
        ):
            faults.setdefault(claim, ReportedFault(raw))

    replaced = {
        prior_code
        for fault in faults.values() if fault.code is not None
        for prior_code in catalog[fault.code].replaces
    }
    return [fault for fault in faults.values() if fault.code not in replaced]


def defect_label(codes: frozenset[str]) -> str:
    labels = [definition.label for code, definition in defect_catalog().items() if code in codes]
    text = f"{', '.join(labels[:-1])} and {labels[-1]}" if len(labels) > 1 else labels[0]
    return text[0].upper() + text[1:]


def defect_question(fault: ReportedFault) -> str:
    code = fault.code or match_defect((normalized(fault.label) or "").rstrip("?"))
    if code is not None:
        return defect_catalog()[code].next_step
    return "Ask the seller to show the issue and explain when it occurs."
