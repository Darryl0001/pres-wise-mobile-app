import math
import re
from collections.abc import Callable
from dataclasses import dataclass
from datetime import date
from pathlib import Path
from statistics import median

from .accessories import EstimateAccessories, accessory_values
from .database import Dataset, load_adjustment_evidence, load_baseline, load_comparables
from .defects import (
    BROAD_FAULT_CODES, CLAUSE_SEPARATOR, ReportedFault, defect_catalog, defect_label, defect_question,
    normalized, reported_claim, reported_faults,
)
from .listing_language import READABLE_FIELDS, InterpretListing, apply_readings
from .models import (
    AIDefectAdjustment, AIDefectLine, ComparableListing, DefectComparison, DefectImpact,
    EvaluationResult, EvaluationVerdict,
    ListingInput, MatchFilter, PriceAdjustment, PriceComparison, RepairImpact,
)

SUPPORTED_MODELS = (
    "iPhone X", "iPhone 11", "iPhone 11 Pro", "iPhone 11 Pro Max", "iPhone 12", "iPhone 12 Pro",
    "iPhone 13", "iPhone 13 Pro", "iPhone 13 Pro Max", "iPhone 14", "iPhone 14 Plus", "iPhone 14 Pro",
    "iPhone 14 Pro Max", "iPhone 15",
)
MODELS_BY_NAME = {model.lower().replace(" ", ""): model for model in SUPPORTED_MODELS}
MODELS_BY_NAME["iphone10"] = "iPhone X"
MODEL_COLOR_SUFFIX = re.compile(
    r"(?:\s+(?:alpine green|midnight green|sierra blue|pacific blue|space gr[ae]y|"
    r"product red|black|blue|gold|graphite|green|midnight|pink|purple|red|silver|"
    r"starlight|white|yellow))+$"
)
SUPPORTED_STORAGE = ("64 GB", "128 GB", "256 GB", "512 GB", "1 TB")
MINIMUM_MATCHES = 8
RECENCY_DAYS = 90
ADJUSTMENT_RECENCY_DAYS = 180
FACE_ID_FAILURE = "face_id_failure"
ACTIVATION_LOCKED = {
    "icloud locked", "activation locked",
    "activation lock enabled", "activation lock is enabled", "locked to owner",
    "iphone locked to owner", "iphone is locked to owner",
}
SETUP_RESTRICTION = re.compile(
    r"\b(?:no(?: to)?|cannot|can not|can't|won't|refuses to|do not|don't|must not|should not|never|avoid|"
    r"bawal|huwag|wag|(?:hindi|di) (?:puwede|pwede)) (?:be )?(?:factory )?(?:(?:i|mag) ?)?"
    r"(?:reset(?:ting)?|updat(?:e|ed|ing)|eras(?:e|ed|ing))\b"
    r"(?! (?:needs? |any |(?:(?:and|or) (?:reset|update|erase) )?)"
    r"(?:issues?|problems?|restrictions?|needed|required)\b)"
    r"|\b(?:reset|update|erase)(?: (?:and|or) (?:reset|update|erase))? "
    r"(?:(?:is|are) )?(?:not allowed|prohibited|bawal)\b"
)
NETWORK_RESTRICTION = re.compile(r"(?<!no )(?<!without )\b(?:gpp|carrier locked|sim interposer)\b")
REFERENCE_WARNING = "The price reference uses listings with no reported defects."
NO_REPAIRS = {"no", "none", "no repairs", "never repaired", "no repair history"}
AFTERMARKET_PART = r"(?:aftermarket|third party|non genuine)"
DOCUMENTED_REPAIR = re.compile(
    rf"(?:(?:installed )?{AFTERMARKET_PART} (screen|display|lcd|battery)(?: installed| replacement)?"
    rf"|(screen|display|lcd|battery) (?:replaced with|replacement with) (?:an? )?{AFTERMARKET_PART}"
    r"(?: (?:screen|display|lcd|battery|part|unit|one))?)"
    r"(?:[,;] (?:touch works|touch still works|working touch|works normally))?\.?"
)
REPAIR_OVERLAP = {
    "display": {"display", "front_camera", "camera", "cosmetic_wear", "parts_history"},
    "battery": {"battery", "charging", "parts_history"},
}
REPAIR_CHECK = "Ask for the Parts and Service History and test the repaired feature."


def canonical_model(value: str) -> str | None:
    text = normalized(re.sub(r"[(),/]+", " ", value)) or ""
    name = MODEL_COLOR_SUFFIX.sub("", text).replace(" ", "")
    return MODELS_BY_NAME.get(name)


def condition_value(value: str | None) -> str | None:
    text = normalized(value)
    return text.removesuffix(" condition") if text else None


def buying_verdict(listing: ListingInput) -> tuple[EvaluationVerdict | None, list[str]]:
    defects = normalized(listing.known_defects)
    network = normalized(listing.network_lock)
    claims = (defects or "").replace("’", "'").replace("&", " and ")
    claims = " ".join(claims.split())
    claim_parts = {
        part for raw in CLAUSE_SEPARATOR.split(listing.known_defects or "")
        if (part := reported_claim(raw))
    }
    if listing.activation_locked is True or claim_parts & ACTIVATION_LOCKED or network in ACTIVATION_LOCKED:
        return EvaluationVerdict(
            kind="activation_locked",
            headline="Activation Lock reported",
            summary="The phone is reported locked to its current owner.",
            next_step="Ask the seller to remove Activation Lock and demonstrate setup before paying.",
        ), []

    reset_restricted = bool(SETUP_RESTRICTION.search(claims))
    catalog = defect_catalog()
    known_faults = reported_faults(listing.known_defects)
    face_id_fault = any(fault.code == FACE_ID_FAILURE for fault in known_faults)
    screen = normalized(listing.screen_condition) or ""
    repair_faults = [
        fault for fault in reported_faults(listing.repairs, preserve_details_for={"unknown_parts"})
        if fault.code == "unknown_parts" and reported_claim(fault.label) not in claim_parts
    ]
    unknown_part = next((fault for fault in known_faults + repair_faults if fault.code == "unknown_parts"), None)
    screen_faults = [
        fault for fault in reported_faults(listing.screen_condition)
        if fault.code is not None and catalog[fault.code].component in {"display", "cosmetic_wear"}
    ]
    defect_notes = [
        note
        for note in (
            listing.known_defects if known_faults else None,
            listing.screen_condition if screen_faults and screen not in claim_parts else None,
            *(fault.label for fault in repair_faults),
        )
        if note
    ]
    reported_defects = bool(defect_notes)
    network_restricted = bool(NETWORK_RESTRICTION.search(network or "")) or any(
        NETWORK_RESTRICTION.fullmatch(part) for part in claim_parts
    )
    warnings = []
    if reported_defects:
        warnings.append(REFERENCE_WARNING)
    if network_restricted:
        warnings.append("A carrier lock or SIM interposer is reported.")

    if reset_restricted or network_restricted:
        if reset_restricted:
            summary = "The listing reports a reset or update restriction."
            next_step = "Ask the seller to demonstrate that the phone can be reset and activated before paying."
            if network_restricted:
                summary += " A carrier restriction is also reported."
        else:
            summary = "The listing reports a carrier lock or SIM interposer."
            next_step = "Ask to test your SIM in the phone before paying."
        if face_id_fault:
            summary += " Face ID is also reported unavailable."
        return EvaluationVerdict(
            kind="verify_before_buying", headline="Verify before buying",
            summary=summary, next_step=next_step,
        ), warnings

    if reported_defects:
        if unknown_part:
            next_step = defect_question(unknown_part)
        else:
            faults = known_faults + screen_faults
            display = next(
                (fault for fault in faults if fault.code is not None and catalog[fault.code].component == "display"),
                None,
            )
            next_step = defect_question(display or faults[0])
        return EvaluationVerdict(
            kind="reported_defects", headline="Reported defects",
            summary="\n".join(defect_notes), next_step=next_step,
        ), warnings
    return None, warnings


def price_headline(position: str) -> str:
    return {"below": "Good Deal", "within": "Fair Price", "above": "Priced High"}[position]


def battery_band(value: int | None) -> str | None:
    if value is None:
        return None
    if value < 80:
        return "battery health below 80%"
    if value < 90:
        return "battery health from 80% to 89%"
    return "battery health of 90% or higher"


def quartile(sorted_prices: list[int], fraction: float) -> int:
    position = (len(sorted_prices) - 1) * fraction
    low, high = math.floor(position), math.ceil(position)
    interpolated = sorted_prices[low] + (sorted_prices[high] - sorted_prices[low]) * (position - low)
    return math.floor(interpolated + 0.5)


def filter_matches(
    listing: ListingInput, matches: list[ComparableListing], *, require_all: bool = False,
) -> tuple[list[ComparableListing], list[MatchFilter]]:
    filters = []
    criteria = (
        ("repairs", normalized(listing.repairs), lambda row: normalized(row.repairs)),
        ("listed_condition", condition_value(listing.listed_condition), lambda row: condition_value(row.listed_condition)),
        ("battery_health", battery_band(listing.battery_health), lambda row: battery_band(row.battery_health)),
    )
    for field, value, comparable_value in criteria:
        if value is None:
            continue
        narrowed = [row for row in matches if comparable_value(row) == value]
        applied = len(narrowed) < len(matches) and (require_all or len(narrowed) >= MINIMUM_MATCHES)
        filters.append(MatchFilter(field=field, value=value, matching_count=len(narrowed), applied=applied))
        if applied:
            matches = narrowed
    return matches, filters


def compare_prices(prices: list[int], asking_price: float) -> PriceComparison:
    low, high = quartile(prices, 0.25), quartile(prices, 0.75)
    difference = asking_price - min(max(asking_price, low), high)
    position = "below" if difference < 0 else "above" if difference > 0 else "within"
    return PriceComparison(
        low=low, high=high, median=median(prices), minimum=prices[0], maximum=prices[-1],
        position=position, difference=difference,
    )


def faults_in_condition(faults: list[ReportedFault], condition: str | None) -> frozenset[str]:
    catalog = defect_catalog()
    return frozenset(
        fault.code for fault in faults
        if fault.code is not None and condition in catalog[fault.code].included_in_conditions
    )


def defect_adjustment(
    faults: frozenset[str], listing: ListingInput, matches: list[ComparableListing],
    reference: PriceComparison, as_of: date,
) -> tuple[frozenset[str], PriceAdjustment] | None:
    catalog = defect_catalog()
    model, storage = matches[0].model, matches[0].storage
    condition = condition_value(listing.listed_condition)
    reference_conditions = {condition_value(row.listed_condition) for row in matches}
    reference_bands = {battery_band(row.battery_health) for row in matches}
    battery = battery_band(listing.battery_health)
    repairs = normalized(listing.repairs)
    candidates = sorted(
        load_adjustment_evidence(),
        key=lambda evidence: (len(evidence.defect_codes), len(evidence.pairs), evidence.sample_end),
        reverse=True,
    )
    for evidence in candidates:
        if (
            (evidence.model, evidence.storage) != (model, storage)
            or not evidence.defect_codes <= faults
            or any(catalog[code].verify_before_estimate for code in evidence.defect_codes)
            or evidence.sample_start > evidence.sample_end
            or not 0 <= (as_of - evidence.sample_start).days <= ADJUSTMENT_RECENCY_DAYS
            or evidence.sample_end > as_of
        ):
            continue
        covered_components = {catalog[code].component for code in evidence.defect_codes}
        if covered_components.intersection(catalog[code].component for code in faults - evidence.defect_codes):
            # A cheaper symptom on a component cannot stand in for the whole reported fault.
            continue
        pairs = [
            pair for pair in evidence.pairs
            if repairs is None or normalized(pair.repairs) == repairs
        ]
        band_pairs = [pair for pair in pairs if battery_band(pair.battery_health) == battery]
        if not band_pairs:
            continue
        if evidence.listed_condition is None:
            pair_conditions = {condition_value(pair.listed_condition) for pair in band_pairs}
            if (
                battery is None
                or len(reference_conditions) < 2
                or not reference_conditions <= pair_conditions
                or reference_bands != {battery}
            ):
                continue
            pairs = band_pairs
        else:
            evidence_condition = condition_value(evidence.listed_condition)
            if condition is None or condition != evidence_condition or reference_conditions != {condition}:
                continue
            if reference_bands == {battery} and len(band_pairs) >= MINIMUM_MATCHES:
                pairs = band_pairs
            elif not reference_bands <= {battery_band(pair.battery_health) for pair in pairs}:
                continue
        if len(pairs) < MINIMUM_MATCHES:
            continue
        deduction = round(median(pair.working_price for pair in pairs) - median(pair.fault_price for pair in pairs))
        if 0 < deduction < reference.minimum:
            return evidence.defect_codes, PriceAdjustment(
                deduction=deduction, reference_low=reference.low, reference_high=reference.high,
                sample_pairs=len(pairs), sample_start=evidence.sample_start, sample_end=evidence.sample_end,
            )
    return None


@dataclass(frozen=True)
class EstimatedDeductions:
    defects: list[AIDefectLine]
    repair_amount: int | None = None
    repair_note: str | None = None


EstimateDefects = Callable[
    [ListingInput, str, str, list[ReportedFault], PriceComparison, str | None], EstimatedDeductions | None,
]


def estimated_repair(listing: ListingInput, faults: list[ReportedFault]) -> tuple[str | None, str | None]:
    """Price only a clearly reported aftermarket part with an independent impact."""
    repair = DOCUMENTED_REPAIR.fullmatch(normalized(listing.repairs) or "")
    if repair is None:
        return None, "A repair estimate requires a clearly reported aftermarket screen or battery replacement."
    part = repair.group(1) or repair.group(2)
    component = "battery" if part == "battery" else "display"
    if component == "battery" and (listing.battery_health or 0) < 80:
        return None, "This battery estimate requires reported battery health of at least 80%."
    catalog = defect_catalog()
    part_label = "battery" if component == "battery" else "screen"
    overlapping_fault = next((
        fault for fault in faults
        if fault.code is not None and catalog[fault.code].component in REPAIR_OVERLAP[component]
    ), None)
    if overlapping_fault:
        return None, (
            f"{overlapping_fault.label} may overlap with the {part_label} replacement. "
            "Ask the seller to test the repaired feature."
        )
    if any(fault.code is None for fault in faults):
        return None, "Clarify which feature the reported fault affects before pricing the repair separately."
    return f"Aftermarket {part_label} replacement", None


def evaluate(
    listing: ListingInput, database: Path, as_of: date, *, estimate_defects: EstimateDefects | None = None,
    estimate_accessories: EstimateAccessories | None = None,
    interpret_listing: InterpretListing | None = None,
    dataset: Dataset = "sample",
) -> EvaluationResult:
    model = canonical_model(listing.model)
    storage = re.sub(r"\s+", "", listing.storage).upper()
    storage = next((item for item in SUPPORTED_STORAGE if item.replace(" ", "") == storage), None)
    assessment, warnings = buying_verdict(listing)
    original_repairs = listing.repairs
    readings = []
    if interpret_listing and model and storage and (assessment is None or assessment.kind == "reported_defects"):
        readings = interpret_listing({field: getattr(listing, field) for field in READABLE_FIELDS})
        if readings:
            listing = apply_readings(listing, readings)
            assessment, warnings = buying_verdict(listing)
    held_faults = [row for row in readings if row.question and row.field != "repairs"]
    fault_summary = assessment.summary if assessment and assessment.kind == "reported_defects" else None
    if held_faults and assessment is None:
        assessment = EvaluationVerdict(
            kind="reported_defects", headline="Reported defects", next_step=held_faults[0].question,
        )
        warnings.append(REFERENCE_WARNING)
    catalog = defect_catalog()
    faults = reported_faults(fault_summary)
    verification_faults = [
        fault for fault in faults if fault.code is not None and catalog[fault.code].verify_before_estimate
    ]
    reported_codes = frozenset(fault.code for fault in faults if fault.code is not None)
    included = frozenset()
    questions = []
    initial_count = 0
    matches = []
    filters: list[MatchFilter] = []
    ai_estimate_unavailable = False
    repair_estimate_unavailable = False
    clarification_questions: dict[str, str] = {}
    repair_text = normalized(listing.repairs)
    repair_impact = (
        RepairImpact(label=original_repairs, status="verify", note=REPAIR_CHECK)
        if repair_text is not None and repair_text not in NO_REPAIRS else None
    )

    def result(
        status, *, reason=None, comparison=None, confidence=None, defect_comparison=None,
        priced_codes=frozenset(), priced_labels=frozenset(),
    ) -> EvaluationResult:
        source = (
            "sample_data" if dataset == "sample" else
            "supplemented_data" if any(row.source == "generated" for row in matches) else "collected_data"
        )
        repair = repair_impact
        if repair and comparison and repair.status == "verify" and all(
            normalized(row.repairs) == repair_text for row in matches
        ):
            repair = RepairImpact(
                label=repair.label, status="matched", note="Compared with listings reporting the same repair history.",
            )
        repair_questions = [repair.note] if repair and repair.status == "verify" else []
        verdict = assessment
        priced_status = "matched" if defect_comparison and defect_comparison.method == "same_defect" else "adjusted"
        impacts = [
            DefectImpact(
                label=fault.label,
                status=(
                    "included_in_condition" if fault.code in included else
                    priced_status if fault.code in priced_codes or fault.label in priced_labels else
                    "unknown"
                ),
            )
            for fault in faults
        ] + [DefectImpact(label=row.meaning, status="unknown") for row in held_faults]
        if verdict is None:
            if comparison is None:
                verdict = EvaluationVerdict(
                    kind="unavailable",
                    headline="Comparison unavailable" if status == "stopped" else "Not enough listings to compare",
                    summary=reason if status == "stopped" else None,
                )
            else:
                verdict = EvaluationVerdict(
                    kind="price",
                    headline=price_headline(comparison.position),
                )
        elif verdict.kind == "reported_defects":
            unchecked = next((
                fault for fault in faults
                if fault.code not in included | priced_codes and fault.label not in priced_labels
            ), None)
            next_step = verdict.next_step
            if verification_faults:
                next_step = defect_question(verification_faults[0])
            elif held_faults:
                next_step = held_faults[0].question
            elif unchecked:
                next_step = clarification_questions.get(unchecked.label) or defect_question(unchecked)
            verdict = verdict.model_copy(update={
                "headline": price_headline(comparison.position) if comparison else verdict.headline,
                "next_step": next_step,
            })
        return EvaluationResult(
            status=status,
            source=source,
            reason=reason,
            asking_price=listing.asking_price,
            reference_date=as_of,
            recency_days=RECENCY_DAYS,
            minimum_matches=MINIMUM_MATCHES,
            initial_count=initial_count,
            matched_count=len(matches),
            filters=filters,
            matches=matches,
            comparison=comparison,
            defect_comparison=defect_comparison,
            defect_impacts=impacts,
            repair_impact=repair,
            accessory_values=accessory_values(
                listing.inclusions, date.today(), estimate_accessories if status != "stopped" else None,
            ),
            readings=readings,
            ai_estimate_unavailable=repair_estimate_unavailable or (
                ai_estimate_unavailable and any(impact.status == "unknown" for impact in impacts)
            ),
            confidence="low" if source == "supplemented_data" and comparison else confidence,
            verdict=verdict,
            warnings=warnings,
            seller_questions=list(dict.fromkeys([
                *([verdict.next_step] if verdict.next_step else []), *repair_questions,
                *(defect_question(fault) for fault in faults if fault.code and catalog[fault.code].inspection_rule),
                *(row.question for row in readings if row.question),
                *questions,
            ])),
        )

    if assessment and assessment.kind == "activation_locked":
        return result("stopped", reason=assessment.summary)
    if model is None:
        supported = ", ".join(SUPPORTED_MODELS)
        return result("stopped", reason=f"This model is unsupported. Supported models: {supported}.")
    if storage is None:
        return result("stopped", reason="This storage size is unsupported. Check the listing details.")
    if listing.battery_health is None:
        questions.append("Can the seller share a Battery Health screenshot?")
    if normalized(listing.repairs) is None:
        questions.append("Has the phone been repaired or had any parts replaced?")
    if normalized(listing.known_defects) is None:
        questions.append("Do Face ID, the cameras, the screen, and charging all work?")
    if normalized(listing.network_lock) is None:
        questions.append("Is the phone factory unlocked?")
    if condition_value(listing.listed_condition) is None:
        questions.append("Can the seller share clear photos of the screen and frame?")

    base_matches, as_of, dataset = load_baseline(database, model, storage, as_of, RECENCY_DAYS, dataset, MINIMUM_MATCHES)
    condition = condition_value(listing.listed_condition)
    covered_by_grade = faults_in_condition(faults, condition)
    defect_codes = reported_codes - covered_by_grade
    if (
        defect_codes
        and not verification_faults
        and not held_faults
        and all(fault.code is not None for fault in faults)
        and condition is not None
        and listing.battery_health is not None
    ):
        defect_rows = load_comparables(database, model, storage, as_of, RECENCY_DAYS, defect_codes=defect_codes, dataset=dataset)
        matching_defects, defect_filters = filter_matches(listing, defect_rows, require_all=True)
        if len(matching_defects) >= MINIMUM_MATCHES:
            matches, filters = matching_defects, defect_filters
            initial_count = len(defect_rows)
            included = covered_by_grade
            warnings.remove(REFERENCE_WARNING)
            return result(
                "compared", comparison=compare_prices([row.asking_price for row in matches], listing.asking_price),
                confidence="low", priced_codes=defect_codes,
                defect_comparison=DefectComparison(defect=defect_label(defect_codes), method="same_defect"),
            )

    matches = base_matches
    initial_count = len(base_matches)
    if initial_count < MINIMUM_MATCHES:
        return result("insufficient_data", reason="Not enough listings to compare")

    matches, filters = filter_matches(listing, matches)
    if condition is not None and all(condition_value(row.listed_condition) == condition for row in matches):
        included = covered_by_grade
    prices = [row.asking_price for row in matches]
    comparison = compare_prices(prices, listing.asking_price)
    remaining = reported_codes - included
    if remaining and dataset == "sample":
        evidence = defect_adjustment(remaining, listing, matches, comparison, as_of)
        if evidence is not None:
            priced_codes, adjustment = evidence
            warnings.remove(REFERENCE_WARNING)
            return result(
                "compared",
                comparison=compare_prices([price - adjustment.deduction for price in prices], listing.asking_price),
                confidence="low", priced_codes=priced_codes,
                defect_comparison=DefectComparison(
                    defect=defect_label(priced_codes), method="adjusted", adjustment=adjustment,
                ),
            )
    repair_label = None
    unrepaired = []
    if repair_impact and any(normalized(row.repairs) != repair_text for row in matches):
        if assessment and assessment.kind != "reported_defects":
            reason = "Resolve the buying checks before estimating the repair’s price impact."
        elif held_faults:
            reason = "Clarify the reported issue before pricing a separate repair deduction."
        else:
            repair_label, reason = estimated_repair(listing, faults)
        if repair_label:
            unrepaired = [row for row in base_matches if normalized(row.repairs) in NO_REPAIRS]
            if len(unrepaired) < MINIMUM_MATCHES:
                reason = f"This estimate needs {MINIMUM_MATCHES} sample listings with no reported repairs. Found {len(unrepaired)}."
            elif estimate_defects is None:
                reason = "The AI repair estimator is unavailable."
        if reason:
            repair_impact = repair_impact.model_copy(update={"reason": reason})
            repair_label = None
    reference_filters = filters
    reference_included = included
    if repair_label:
        unrepaired, reference_filters = filter_matches(listing, unrepaired)
        reference_included = covered_by_grade if condition is not None and all(
            condition_value(row.listed_condition) == condition for row in unrepaired
        ) else frozenset()
    described_faults = reported_faults(fault_summary, preserve_details_for=BROAD_FAULT_CODES) if faults else []
    excluded_codes = reference_included | {fault.code for fault in verification_faults}
    pending_faults = [fault for fault in described_faults if fault.code not in excluded_codes]
    if estimate_defects and (repair_label or pending_faults):
        reference_prices = [row.asking_price for row in unrepaired] if repair_label else prices
        reference = compare_prices(reference_prices, listing.asking_price) if repair_label else comparison
        estimate = estimate_defects(listing, model, storage, pending_faults, reference, repair_label)
        if estimate is None:
            ai_estimate_unavailable = True
            if repair_label:
                repair_estimate_unavailable = True
                repair_impact = repair_impact.model_copy(update={
                    "reason": "The AI repair estimate is temporarily unavailable.",
                })
        else:
            faults = described_faults
            clarification_questions = {
                label: line.note for line in estimate.defects if line.amount is None for label in line.faults
            }
            priced = [line for line in estimate.defects if line.amount is not None]
            defect_total = sum(line.amount or 0 for line in priced)
            repair_amount = (estimate.repair_amount or 0) if repair_label else 0
            if repair_label and not repair_amount:
                reason = (
                    "The AI estimated ₱0 of separate price impact for this repair."
                    if estimate.repair_amount == 0
                    else "The AI needs more information about the repair to estimate its price impact."
                )
                repair_impact = repair_impact.model_copy(update={"reason": reason})
            if priced or repair_amount:
                if repair_label:
                    matches = unrepaired
                    filters = reference_filters
                    included = reference_included
                if repair_amount:
                    repair_impact = RepairImpact(
                        label=repair_label, status="adjusted", note=estimate.repair_note,
                        amount=repair_amount, reference_low=reference.low, reference_high=reference.high,
                    )
                priced_labels = frozenset(label for line in priced for label in line.faults)
                if priced:
                    warnings.remove(REFERENCE_WARNING)
                return result(
                    "compared",
                    comparison=compare_prices(
                        [price - defect_total - repair_amount for price in reference_prices], listing.asking_price,
                    ),
                    confidence="low", priced_labels=priced_labels,
                    defect_comparison=DefectComparison(
                        defect=", ".join(fault.label for fault in faults if fault.label in priced_labels),
                        method="ai_adjusted",
                        adjustment=AIDefectAdjustment(
                            deduction=defect_total, reference_low=reference.low, reference_high=reference.high,
                            lines=estimate.defects,
                        ),
                    ) if priced else None,
                )

    if included and not held_faults and all(fault.code in included for fault in faults):
        warnings.remove(REFERENCE_WARNING)

    if assessment or (comparison.high - comparison.low) / comparison.median > 0.30:
        confidence = "low"
    elif len(matches) < 12 or any(row.age_days is None for row in matches) or median(row.age_days for row in matches) > RECENCY_DAYS / 2:
        confidence = "medium"
    else:
        confidence = "high"

    return result("compared", comparison=comparison, confidence=confidence)
