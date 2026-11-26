import csv
import json
import os
import sqlite3
import unittest
from contextlib import closing
from datetime import date, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from fastapi.testclient import TestClient

from app.accessories import accessory_catalog
from app.database import COLLECTED_FILE, SAMPLE_FILE, SCHEMA, load_adjustment_evidence
from app.main import create_app


class EvaluationApiTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.dict(os.environ, {"GROQ_API_KEY": ""}))
        folder = self.enterContext(TemporaryDirectory())
        self.database = Path(folder) / "test.sqlite3"
        self.client = self.enterContext(TestClient(create_app(self.database, dataset="sample")))

    def compare(self, **changes):
        listing = {"model": "iPhone 13", "storage": "128 GB", "asking_price": 24500}
        response = self.client.post("/v1/evaluations", json=listing | changes)
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def test_collected_dataset_keeps_demo_rows_and_fills_only_the_match_shortfall(self):
        with COLLECTED_FILE.open(encoding="utf-8", newline="") as file:
            imported = list(csv.DictReader(file))
        with SAMPLE_FILE.open(encoding="utf-8", newline="") as file:
            self.assertEqual(len(imported), sum(1 for _ in csv.DictReader(file)))
        self.assertEqual(len({row["id"] for row in imported}), len(imported))
        with patch("app.main.date") as today, TestClient(create_app(self.database, dataset="collected")) as client:
            today.today.return_value = date.fromisoformat(imported[0]["observed_on"])
            request = {"model": "iPhone 11", "storage": "128 GB", "asking_price": 9500}
            response = client.post("/v1/evaluations", json=request)
            self.assertEqual(response.status_code, 200, response.text)
            comparison = response.json()
            self.assertEqual(comparison["source"], "supplemented_data")
            self.assertEqual(comparison["confidence"], "low")
            sources = [row["source"] for row in comparison["matches"]]
            self.assertEqual(sources.count("collected"), 7)
            self.assertEqual(sources.count("generated"), 1)
            self.assertTrue(any(row["source"] == "collected" and row["age_days"] is None for row in comparison["matches"]))
            fallback = client.post("/v1/evaluations", json=request | {"model": "iPhone 15"}).json()
            self.assertEqual(fallback["source"], "sample_data")
            self.assertTrue(all(row["source"] == "sample" for row in fallback["matches"]))
        with closing(sqlite3.connect(self.database)) as connection:
            counts = dict(connection.execute("SELECT source, COUNT(*) FROM comparable_listings GROUP BY source"))
        self.assertEqual(counts, {"sample": 778, "collected": 120, "generated": 638})
        self.assertEqual(self.compare()["source"], "sample_data")

    def test_accessory_amounts_use_recent_standalone_evidence_and_leave_phone_verdict_unchanged(self):
        catalog = self.database.with_name("accessory_prices.json")
        today = date.today()
        observations = [
            {"listed_on": (today - timedelta(days=age)).isoformat(), "asking_price": price,
             "source_url": f"https://example.com/listing/{source}"}
            for source, age, price in [(1, 1, 1000), (1, 1, 1000), (2, 2, 1200), (3, 3, 1400), (4, 91, 5000)]
        ]
        accessory = "Apple MagSafe Charger A2140"
        catalog.write_text(json.dumps([{
            "model_name": accessory, "aliases": ["Apple A2140"], "observations": observations,
        }]), encoding="utf-8")

        accessory_catalog.cache_clear()
        self.addCleanup(accessory_catalog.cache_clear)
        with patch("app.accessories.ACCESSORY_PRICES", catalog):
            phone = self.compare()
            bundle = self.compare(inclusions=f"Generic cable, No box but Free case, {accessory} and Apple A2140, Earbuds")
            self.assertEqual(bundle["comparison"], phone["comparison"])
            self.assertEqual(bundle["verdict"], phone["verdict"])
            self.assertEqual(bundle["matches"], phone["matches"])
            values = bundle["accessory_values"]
            self.assertEqual([row["label"] for row in values], ["Generic cable", "Free case", accessory, "Earbuds"])
            self.assertEqual([row["status"] for row in values], ["included", "included", "estimated", "unestimated"])
            self.assertEqual([row["amount"] for row in values], [None, None, 1200, None])
            self.assertEqual(values[2]["observations"], 3)
            damaged = self.compare(inclusions=f"{accessory} with a broken cable")["accessory_values"]
            self.assertEqual([row["status"] for row in damaged], ["unestimated"])

            accessory_catalog.cache_clear()
            catalog.write_text(json.dumps([{
                "model_name": accessory, "observations": observations[:3],
            }]), encoding="utf-8")
            unpriced = self.compare(inclusions=accessory)["accessory_values"][0]
            self.assertIsNone(unpriced["amount"])
            self.assertEqual(unpriced["status"], "unestimated")
            self.assertEqual(self.compare(inclusions="Unit only")["accessory_values"], [])

    def test_reported_accessory_price_is_kept_separate_from_an_optional_charge(self):
        result = self.compare(inclusions=(
            "Brainwavz Headphone Memory Foam Earpads - Round White woth 1000 pesos; "
            "Add ₱1,250 for the spare case; No charger worth ₱500; Car mount ₱750 extra"
        ))
        self.assertEqual([
            (item["label"], item["status"], item["amount"]) for item in result["accessory_values"]
        ], [
            ("Brainwavz Headphone Memory Foam Earpads - Round White", "seller_stated", 1000),
            ("spare case", "optional_add_on", 1250),
            ("Car mount", "optional_add_on", 750),
        ])
        self.assertEqual(result["comparison"], self.compare()["comparison"])

    def test_range_and_evidence_exclude_old_and_defective_samples(self):
        result = self.compare()
        self.assertEqual(result["status"], "compared")
        self.assertEqual(result["initial_count"], 61)
        self.assertEqual(result["matched_count"], len(result["matches"]))
        self.assertEqual(result["comparison"], {
            "low": 13900, "high": 17100, "median": 16100,
            "minimum": 11200, "maximum": 20599, "position": "above", "difference": 7400,
        })
        with SAMPLE_FILE.open(encoding="utf-8", newline="") as file:
            eligible = {
                row["id"] for row in csv.DictReader(file)
                if row["model"] == "iPhone 13" and row["storage"] == "128 GB"
                and row["has_defect"] == "0" and int(row["age_days"]) <= 90
            }
        self.assertEqual({row["id"] for row in result["matches"]}, eligible)
        self.assertEqual(result["verdict"]["headline"], "Priced High")
        within = self.compare(asking_price=17100)
        self.assertEqual(within["comparison"]["position"], "within")
        self.assertEqual(within["verdict"]["headline"], "Fair Price")
        below = self.compare(asking_price=13400)
        self.assertEqual(below["comparison"]["difference"], -500)
        self.assertEqual(below["verdict"]["headline"], "Good Deal")

    def test_battery_update_changes_evidence_and_range(self):
        details = {"storage": "256 GB", "listed_condition": "Good condition", "asking_price": 16700}
        high = self.compare(**details, battery_health=94)
        low = self.compare(**details, battery_health=76)
        self.assertEqual([high["initial_count"], high["matched_count"], low["matched_count"]], [58, 11, 9])
        self.assertEqual(high["comparison"]["position"], "below")
        self.assertEqual(low["comparison"]["position"], "above")
        self.assertTrue(all(row["battery_health"] < 80 for row in low["matches"]))

    def test_filters_run_in_order_and_skip_small_groups(self):
        result = self.compare(
            model="iPhone 15", repairs="No repairs",
            listed_condition="Used, good condition", battery_health=88,
        )
        self.assertEqual(result["matched_count"], 17)
        self.assertEqual(
            [(entry["field"], entry["matching_count"], entry["applied"]) for entry in result["filters"]],
            [("repairs", 30, True), ("listed_condition", 17, True), ("battery_health", 4, False)],
        )

    def test_matched_repair_history_is_already_reflected_in_the_range(self):
        original = self.compare()
        history = "Aftermarket screen installed"
        with closing(sqlite3.connect(self.database)) as connection, connection:
            connection.executemany("UPDATE comparable_listings SET repairs = ? WHERE id = ?", [
                (history, row["id"]) for row in original["matches"][:8]
            ])
        result = self.compare(repairs=history)
        self.assertEqual(result["matched_count"], 8)
        self.assertTrue(all(row["repairs"] == history for row in result["matches"]))
        self.assertEqual(result["repair_impact"]["status"], "matched")
        self.assertIsNone(result["repair_impact"]["amount"])

    def test_thin_data_and_stop_checks_have_no_price_range(self):
        thin = self.compare(model="iPhone 13 Pro", storage="1 TB")
        self.assertEqual((thin["status"], thin["matched_count"], thin["comparison"]), ("insufficient_data", 5, None))
        for changes in ({"activation_locked": True}, {"known_defects": "iCloud-locked"}, {"model": "iPad"}):
            with self.subTest(changes=changes):
                stopped = self.compare(**changes)
                self.assertEqual((stopped["status"], stopped["matches"], stopped["comparison"]), ("stopped", [], None))
                self.assertTrue(stopped["reason"])

    def test_seller_color_suffix_matches_supported_model_only(self):
        listing = {"asking_price": 12500, "battery_health": 100, "listed_condition": "Used - like new"}
        expected = self.compare(model="iPhone 11", **listing)
        self.assertEqual(expected["status"], "compared")
        self.assertEqual(self.compare(model="Iphone11 white starlight", **listing), expected)
        self.assertEqual(
            self.compare(model="iPhone 11 Pro Max white", **listing),
            self.compare(model="iPhone 11 Pro Max", **listing),
        )
        self.assertEqual(self.compare(model="iPhone 13 mini starlight", **listing)["status"], "stopped")

    def test_known_defect_and_network_lock_produce_warnings(self):
        result = self.compare(known_defects="Face ID is broken", network_lock="GPP")
        self.assertEqual(result["status"], "compared")
        self.assertEqual(result["confidence"], "low")
        self.assertEqual(len(result["warnings"]), 2)
        self.assertEqual(len(self.compare(known_defects="No known defects")["warnings"]), 0)

    def test_supported_face_id_deduction_shifts_the_baseline_once(self):
        listing = {"listed_condition": "Good", "battery_health": 87, "asking_price": 16000}
        reference = self.compare(**listing)
        adjusted = self.compare(**listing, known_defects="Ayaw gumana ang Face ID.")
        self.assertEqual(reference["verdict"]["headline"], "Fair Price")
        self.assertEqual(adjusted["verdict"]["headline"], "Priced High")
        self.assertEqual(adjusted["asking_price"], reference["asking_price"])
        self.assertEqual(adjusted["matches"], reference["matches"])
        self.assertEqual(adjusted["defect_comparison"], {
            "defect": "Face ID failure", "method": "adjusted", "adjustment": {
                "deduction": 1500, "reference_low": 14725, "reference_high": 16874,
                "sample_pairs": 8, "sample_start": "2026-07-19", "sample_end": "2026-08-19",
            },
        })
        self.assertEqual(adjusted["comparison"]["low"], 13225)
        self.assertEqual(adjusted["comparison"]["high"], 15374)
        self.assertEqual(adjusted["comparison"]["difference"], 626)
        self.assertEqual(adjusted["warnings"], [])

    def test_same_defect_prices_take_priority_over_the_adjustment(self):
        result = self.compare(
            listed_condition="Good", battery_health=94, repairs="No repairs",
            asking_price=16000, known_defects="Face ID not working",
        )
        self.assertEqual(result["matched_count"], 8)
        self.assertTrue(all(row["defect_code"] == "face_id_failure" for row in result["matches"]))
        self.assertTrue(all(row["battery_health"] >= 90 for row in result["matches"]))
        self.assertEqual(result["comparison"]["low"], 14825)
        self.assertEqual(result["comparison"]["high"], 16225)
        self.assertEqual(result["verdict"]["headline"], "Fair Price")
        self.assertEqual(result["defect_comparison"]["method"], "same_defect")
        self.assertIsNone(result["defect_comparison"]["adjustment"])

    def test_too_few_calibration_pairs_leave_the_reference_available(self):
        listing = {"listed_condition": "Good", "battery_health": 87, "asking_price": 16000}
        reference = self.compare(**listing)
        evidence = next(item for item in load_adjustment_evidence() if item.defect_codes == {"face_id_failure"})
        thin_evidence = evidence.model_copy(update={"pairs": evidence.pairs[:7]})
        with patch("app.evaluation.load_adjustment_evidence", return_value=(thin_evidence,)):
            result = self.compare(**listing, known_defects="Face ID not working")
        self.assertIsNone(result["defect_comparison"])
        self.assertEqual(result["comparison"], reference["comparison"])
        self.assertEqual(result["verdict"]["kind"], "reported_defects")

    def test_iphone_11_face_id_and_screen_damage_use_one_combined_adjustment(self):
        listing = {"model": "iPhone 11", "listed_condition": "Good", "asking_price": 15500}
        reference = self.compare(**listing)
        self.assertEqual((reference["comparison"]["low"], reference["comparison"]["high"]), (8400, 10100))
        self.assertEqual(reference["matched_count"], 13)
        for defect_fields in (
            {"known_defects": "No Face ID, Boken Screen"},
            {"known_defects": "No Face ID", "screen_condition": "Broken screen", "battery_health": 87},
        ):
            with self.subTest(defect_fields=defect_fields):
                result = self.compare(**listing, **defect_fields)
                self.assertEqual(result["defect_comparison"], {
                    "defect": "Face ID failure and screen damage",
                    "method": "adjusted",
                    "adjustment": {
                        "deduction": 2500, "reference_low": 8400, "reference_high": 10100,
                        "sample_pairs": 8, "sample_start": "2026-07-19", "sample_end": "2026-08-19",
                    },
                })
                comparison = result["comparison"]
                self.assertEqual((comparison["low"], comparison["high"], comparison["difference"]), (5900, 7600, 7900))
                self.assertEqual(result["matches"], reference["matches"])
                self.assertEqual(result["asking_price"], 15500)
                self.assertEqual(result["verdict"]["headline"], "Priced High")
                self.assertIn("test its touch response", result["verdict"]["next_step"])

    def test_iphone_11_combined_adjustment_requires_both_faults_and_compatible_evidence(self):
        listing = {"model": "iPhone 11", "listed_condition": "Good", "asking_price": 15500}
        notes = "No Face ID, Boken Screen"
        for changes in (
            {"known_defects": "No Face ID"},
            {"known_defects": "Boken Screen"},
            {"known_defects": "No Face ID, Boken Screen?"},
            {"known_defects": f"{notes}, cannot reset"},
            {"screen_condition": "Unresponsive touchscreen"},
            {"screen_condition": "Display not working"},
            {"listed_condition": "Fair"},
            {"network_lock": "GPP"},
        ):
            with self.subTest(changes=changes):
                result = self.compare(**(listing | {"known_defects": notes} | changes))
                self.assertIsNone(result["defect_comparison"])
        stopped = self.compare(**listing, known_defects=notes, activation_locked=True)
        self.assertEqual(stopped["status"], "stopped")
        self.assertIsNone(stopped["comparison"])

    def test_iphone_13_combined_estimate_matches_the_high_battery_reference(self):
        listing = {"asking_price": 10000, "battery_health": 94}
        for condition in (None, "Used - Like New"):
            with self.subTest(condition=condition):
                reference = self.compare(**listing, listed_condition=condition)
                result = self.compare(
                    **listing, listed_condition=condition, known_defects="No Face ID, Broken Screen",
                )
                self.assertEqual(result["matched_count"], 23)
                self.assertEqual(result["matches"], reference["matches"])
                self.assertEqual(result["asking_price"], 10000)
                self.assertEqual(result["defect_comparison"], {
                    "defect": "Face ID failure and screen damage",
                    "method": "adjusted",
                    "adjustment": {
                        "deduction": 3500, "reference_low": 14900, "reference_high": 17850,
                        "sample_pairs": 12, "sample_start": "2026-07-19", "sample_end": "2026-08-19",
                    },
                })
                comparison = result["comparison"]
                self.assertEqual(
                    (comparison["low"], comparison["high"], comparison["difference"]),
                    (11400, 14350, -1400),
                )
                self.assertEqual(result["verdict"]["headline"], "Good Deal")
                self.assertIn("test its touch response", result["verdict"]["next_step"])

    def test_iphone_13_combined_estimate_for_good_condition_and_80_percent_battery(self):
        listing = {"asking_price": 10000, "battery_health": 80, "listed_condition": "Good"}
        reference = self.compare(**listing)
        result = self.compare(**listing, known_defects="No Face ID, Broken Screen")
        separate_fields = self.compare(**listing, known_defects="No Face ID", screen_condition="Cracked display")

        self.assertEqual(result["matched_count"], 12)
        self.assertEqual(result["matches"], reference["matches"])
        self.assertEqual(result["asking_price"], 10000)
        self.assertEqual(result["defect_comparison"], {
            "defect": "Face ID failure and screen damage",
            "method": "adjusted",
            "adjustment": {
                "deduction": 3400, "reference_low": 14725, "reference_high": 16874,
                "sample_pairs": 8, "sample_start": "2026-07-19", "sample_end": "2026-08-19",
            },
        })
        comparison = result["comparison"]
        self.assertEqual(separate_fields["defect_comparison"], result["defect_comparison"])
        self.assertEqual(separate_fields["comparison"], comparison)
        self.assertEqual((comparison["low"], comparison["high"], comparison["difference"]), (11325, 13474, -1325))
        self.assertEqual(result["verdict"]["headline"], "Good Deal")
        self.assertIn("test its touch response", result["verdict"]["next_step"])

    def test_iphone_13_combined_pairs_cover_only_the_matched_reference_profile(self):
        for profile in (
            {"battery_health": None},
            {"battery_health": 87},
            {"battery_health": 80, "listed_condition": "Good", "repairs": "No repairs"},
            {"battery_health": 94, "repairs": "No repairs"},
        ):
            with self.subTest(profile=profile):
                result = self.compare(asking_price=10000, known_defects="No Face ID, Broken Screen", **profile)
                self.assertIsNone(result["defect_comparison"])
        partial = self.compare(
            asking_price=10000, battery_health=94, listed_condition="Good", known_defects="No Face ID, Broken Screen",
        )
        self.assertEqual(partial["defect_comparison"]["adjustment"]["deduction"], 1500)
        self.assertEqual([item["status"] for item in partial["defect_impacts"]], ["adjusted", "unknown"])

    def test_face_id_price_requires_supported_condition_and_a_clear_single_fault(self):
        listing = {"listed_condition": "Good", "battery_health": 87, "asking_price": 16000}
        for changes in (
            {"listed_condition": "Fair"},
            {"battery_health": None},
            {"repairs": "Battery replaced"},
            {"storage": "256 GB"},
            {"known_defects": "Face ID not working?"},
            {"known_defects": "Face ID not working, cannot reset"},
            {"network_lock": "GPP"},
        ):
            with self.subTest(changes=changes):
                attributes = listing | changes
                result = self.compare(**({"known_defects": "Face ID not working"} | attributes))
                self.assertIsNone(result["defect_comparison"])
                self.assertTrue(all(row["defect_code"] is None for row in result["matches"]))
        stopped = self.compare(**listing, known_defects="Face ID not working", activation_locked=True)
        self.assertIsNone(stopped["comparison"])
        self.assertIsNone(stopped["defect_comparison"])

    def test_distinct_faults_have_different_deductions_and_unverified_symptoms_stay_unknown(self):
        listing = {"listed_condition": "Good", "battery_health": 85, "asking_price": 12000}
        for notes, amount, label in (
            ("Charging port not working", 1800, "Charging port failure"),
            ("Basag ang likod", 1100, "Cracked back glass"),
            ("Rear camera fails", 2550, "Rear camera failure"),
            ("Black screen, no display", 4200, "Display failure"),
        ):
            with self.subTest(notes=notes):
                result = self.compare(**listing, known_defects=notes)
                comparison = result["defect_comparison"]
                self.assertEqual(comparison["adjustment"]["deduction"], amount)
                self.assertEqual(comparison["adjustment"]["reference_low"] - amount, result["comparison"]["low"])
                self.assertEqual(result["defect_impacts"], [{"label": label, "status": "adjusted"}])

        unknown = self.compare(**listing, known_defects="Screen issue")
        self.assertIsNone(unknown["defect_comparison"])
        self.assertEqual(unknown["defect_impacts"], [{"label": "Unspecified screen issue", "status": "unknown"}])
        self.assertIn("responds to touch", unknown["verdict"]["next_step"])

    def test_exact_defect_prices_take_priority_and_qualifiers_change_comparables(self):
        listing = {"listed_condition": "Good", "battery_health": 85, "asking_price": 12000}
        cracked = self.compare(**listing, known_defects="Basag screen, gumagana pa yung touch")
        self.assertEqual(cracked["defect_comparison"]["method"], "same_defect")
        self.assertEqual(cracked["matched_count"], 8)
        self.assertTrue(all(row["defect_codes"] == ["screen_crack_touch_works"] for row in cracked["matches"]))
        self.assertEqual(cracked["defect_impacts"][0]["status"], "matched")

        broken = self.compare(**listing, known_defects="Basag screen, black screen, no display")
        self.assertEqual(broken["defect_comparison"]["adjustment"]["deduction"], 4650)
        self.assertTrue(all(impact["status"] == "adjusted" for impact in broken["defect_impacts"]))
        self.assertLess(broken["comparison"]["low"], cracked["comparison"]["low"])
        touch_failure = self.compare(**listing, known_defects="Basag screen, touch not working")
        self.assertIsNone(touch_failure["defect_comparison"])
        self.assertEqual([impact["status"] for impact in touch_failure["defect_impacts"]], ["unknown", "unknown"])

    def test_partial_estimate_keeps_the_supported_bundle_and_flags_other_faults(self):
        result = self.compare(
            listed_condition="Good", battery_health=80, asking_price=10000,
            known_defects="No Face ID, Broken Screen, camera fails, very minor scratches, restarts in calls",
        )
        self.assertEqual(result["defect_comparison"]["adjustment"]["deduction"], 3400)
        self.assertEqual(result["defect_impacts"], [
            {"label": "Face ID failure", "status": "adjusted"},
            {"label": "Screen damage", "status": "adjusted"},
            {"label": "Unspecified camera issue", "status": "unknown"},
            {"label": "Minor scratches", "status": "included_in_condition"},
            {"label": "restarts in calls", "status": "unknown"},
        ])
        self.assertIn("which camera", result["verdict"]["next_step"])
        thin = self.compare(model="iPhone 13 Pro", storage="1 TB", known_defects="No Face ID")
        self.assertIsNone(thin["comparison"])
        self.assertEqual(thin["defect_impacts"], [{"label": "Face ID failure", "status": "unknown"}])

    def test_feature_defects_keep_the_price_headline_and_original_evidence(self):
        listing = {"listed_condition": "Good", "battery_health": 87}
        notes = "No Face ID, no front camera portrait, with unknown parts"
        for price, headline in ((12000, "Good Deal"), (15950, "Fair Price"), (18000, "Priced High")):
            with self.subTest(price=price):
                clean = self.compare(**listing, asking_price=price)
                defect = self.compare(**listing, asking_price=price, known_defects=notes)
                self.assertEqual(clean["verdict"]["headline"], headline)
                self.assertEqual(defect["verdict"]["headline"], headline)
                self.assertEqual(defect["verdict"]["kind"], "reported_defects")
                self.assertEqual(defect["verdict"]["summary"], notes)
                self.assertEqual(defect["comparison"], clean["comparison"])
                self.assertEqual(defect["matches"], clean["matches"])
                self.assertEqual(defect["confidence"], "low")
        restricted = self.compare(
            **listing, asking_price=18000, known_defects=f"{notes}, No to Reset & Update",
        )
        clean_at_18000 = self.compare(**listing, asking_price=18000)
        self.assertEqual(restricted["verdict"]["headline"], "Verify before buying")
        self.assertIn("Face ID", restricted["verdict"]["summary"])
        self.assertIn("reset and activated", restricted["verdict"]["next_step"])
        self.assertEqual(restricted["comparison"], clean_at_18000["comparison"])
        self.assertEqual(restricted["matches"], clean_at_18000["matches"])
        self.assertEqual(restricted["confidence"], "low")

    def test_lock_has_priority_and_setup_warning_survives_insufficient_data(self):
        listing = {"model": "iPhone 13 Pro", "storage": "1 TB"}
        defective = self.compare(**listing, known_defects="Face ID unavailable")
        self.assertEqual(defective["verdict"]["headline"], "Reported defects")
        self.assertIsNone(defective["comparison"])
        for notes in ("Seller says do not reset the phone", "Bawal i-reset"):
            with self.subTest(notes=notes):
                restricted = self.compare(**listing, known_defects=notes)
                self.assertEqual(restricted["verdict"]["kind"], "verify_before_buying")
                self.assertEqual(restricted["status"], "insufficient_data")
                self.assertIsNone(restricted["comparison"])
        blocked = self.compare(**listing, known_defects="No to Reset & Update", activation_locked=True)
        self.assertEqual(blocked["verdict"]["kind"], "activation_locked")
        self.assertEqual(blocked["status"], "stopped")
        self.assertIsNone(blocked["comparison"])
        self.assertEqual(blocked["matches"], [])

    def test_screen_faults_and_affirmative_notes(self):
        clean = self.compare(
            known_defects="No reset or update issues. Everything works.",
            screen_condition="No ghost touch",
            network_lock="No SIM restrictions",
        )
        self.assertEqual(clean["verdict"]["kind"], "price")
        cracked = self.compare(screen_condition="Cracked display")
        self.assertEqual(cracked["verdict"]["kind"], "reported_defects")
        self.assertEqual(cracked["verdict"]["summary"], "Cracked display")
        self.assertEqual(cracked["comparison"], clean["comparison"])

    def test_invalid_price_battery_and_extra_data_are_rejected(self):
        path = "/v1/evaluations"
        base = {"model": "iPhone 13", "storage": "128 GB", "asking_price": 24000}
        for changes, field in (
            ({"asking_price": 0}, "body.asking_price"),
            ({"battery_health": 101}, "body.battery_health"),
            ({"battery_health": 76.5}, "body.battery_health"),
            ({"private-key-name": "private-field-value"}, "body"),
        ):
            with self.subTest(changes=changes):
                with self.assertLogs("uvicorn.error.api", level="WARNING") as logs:
                    response = self.client.post(path, json=base | changes)
                self.assertEqual(response.status_code, 422)
                message, = logs.output
                self.assertIn(f"{field}: {response.json()['detail'][0]['msg']}", message)
                self.assertNotIn("private-key-name", message)
                self.assertNotIn("private-field-value", message)

    def test_database_is_used_and_seeding_does_not_overwrite_rows(self):
        sample_id = self.compare()["matches"][0]["id"]
        with closing(sqlite3.connect(self.database)) as connection, connection:
            count = connection.execute("SELECT COUNT(*) FROM comparable_listings").fetchone()[0]
            connection.execute("UPDATE comparable_listings SET asking_price=10000 WHERE id=?", (sample_id,))
        with TestClient(create_app(self.database, dataset="sample")) as client:
            self.assertEqual(client.get("/health").json(), {"status": "ok"})
        with closing(sqlite3.connect(self.database)) as connection:
            self.assertEqual(connection.execute("SELECT COUNT(*) FROM comparable_listings").fetchone()[0], count)
        self.assertEqual(self.compare()["comparison"]["minimum"], 10000)

    def test_existing_database_refreshes_sample_rows_and_preserves_other_records(self):
        database = self.database.with_name("legacy.sqlite3")
        with closing(sqlite3.connect(database)) as connection, connection:
            connection.executescript(SCHEMA)
            connection.execute("ALTER TABLE comparable_listings DROP COLUMN defect_code")
            connection.execute("ALTER TABLE comparable_listings DROP COLUMN defect_codes")
            connection.execute("DROP TABLE comparable_seed")
            connection.executemany(
                """
                INSERT INTO comparable_listings
                    (id, model, storage, asking_price, location, listed_on, has_defect)
                VALUES (?, 'iPhone 13', '128 GB', 22000, 'Manila', '2026-11-20', 0)
                """,
                [("13-128-01",), ("demo-obsolete-001",), ("custom-01",)],
            )
        with TestClient(create_app(database, dataset="sample")) as client:
            self.assertEqual(client.get("/health").json(), {"status": "ok"})
        with closing(sqlite3.connect(database)) as connection:
            ids = {row[0] for row in connection.execute("SELECT id FROM comparable_listings")}
        self.assertIn("custom-01", ids)
        self.assertNotIn("13-128-01", ids)
        self.assertNotIn("demo-obsolete-001", ids)
        self.assertEqual(len(ids), 779)

    def test_all_expected_storage_groups_have_working_evidence(self):
        with closing(sqlite3.connect(self.database)) as connection:
            counts = {
                (model, storage): count
                for model, storage, count in connection.execute(
                    """
                    SELECT model, storage, COUNT(*)
                    FROM comparable_listings
                    WHERE has_defect = 0 AND listed_on >= date('2026-11-21', '-90 days')
                    GROUP BY model, storage
                    """
                )
            }
        standard = {
            (f"iPhone {model}", f"{storage} GB")
            for model in (11, 12) for storage in (64, 128, 256)
        } | {
            (f"iPhone {model}", f"{storage} GB")
            for model in ("13", "13 Pro", "14", "15") for storage in (128, 256, 512)
        }
        self.assertEqual(set(counts), standard | {("iPhone 13 Pro", "1 TB")})
        self.assertTrue(all(counts[pair] >= 8 for pair in standard))
        self.assertEqual(counts["iPhone 13 Pro", "1 TB"], 5)


if __name__ == "__main__":
    unittest.main()
