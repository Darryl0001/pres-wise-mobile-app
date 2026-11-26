import base64
import json
import os
import sqlite3
import unittest
from contextlib import closing
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient

from app.assistant import CHAT_MODEL, VISION_MODEL, GroqClient
from app.main import create_app

SAMPLE_IMAGE = Path(__file__).resolve().parents[2] / "assets" / "sample_listing.png"
LISTING = {
    "model": "iPhone 15", "storage": "512 GB", "asking_price": 24500,
    "battery_health": 80, "listed_condition": "Good condition",
}


class TrackingTransport(httpx.MockTransport):
    def __init__(self, handler):
        super().__init__(handler)
        self.opens = 0

    def __enter__(self):
        self.opens += 1
        return super().__enter__()


class AssistantApiTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.dict(os.environ, {
            "GROQ_API_KEY": "test-key",
            "GROQ_VISION_MODEL": VISION_MODEL,
            "GROQ_CHAT_MODEL": CHAT_MODEL,
        }))
        folder = self.enterContext(TemporaryDirectory())
        self.requests = []
        self.output = {}
        self.provider_status = 200
        self.provider_error_body = None
        self.provider_error = None
        self.next_provider_response = None

        def provider(request):
            self.assertEqual(str(request.url), "https://api.groq.com/openai/v1/chat/completions")
            self.assertEqual(request.headers["Authorization"], "Bearer test-key")
            self.requests.append(json.loads(request.content))
            if self.next_provider_response is not None:
                response = self.next_provider_response
                self.next_provider_response = None
                return response
            if self.provider_error is not None:
                raise self.provider_error("unsanitized upstream error")
            if self.provider_status != 200:
                return httpx.Response(
                    self.provider_status,
                    headers={"Retry-After": "10"},
                    json=self.provider_error_body,
                )
            return httpx.Response(200, json={
                "choices": [{"message": {"content": json.dumps(self.output)}}],
            })

        self.transport = TrackingTransport(provider)
        groq = GroqClient(transport=self.transport)
        self.database = Path(folder) / "test.sqlite3"
        self.client = self.enterContext(TestClient(create_app(self.database, groq=groq, dataset="sample")))
        self.image = base64.b64encode(SAMPLE_IMAGE.read_bytes()).decode()

    def extract(self, image=None):
        return self.client.post("/v1/extractions", json={"image_base64": image or self.image})

    def chat(self, message, listing=LISTING, *, history=()):
        return self.client.post("/v1/chat", json={
            "listing": listing,
            "message": message,
            "history": history,
        })

    def test_ai_accessory_range_is_anchored_to_the_report_and_reused_in_chat(self):
        exact_model = "Sony WH-1000XM4"
        listing = LISTING | {"inclusions": f"{exact_model} headphones; Mystery earbuds; case worth ₱200"}
        self.output = {"estimates": [{
            "id": 1, "model_evidence": exact_model, "low": 3200, "high": 4500,
            "note": "Assumes a working used unit.",
        }]}
        response = self.client.post("/v1/evaluations", json=listing)
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        values = result["accessory_values"]
        self.assertEqual([row["status"] for row in values], ["ai_estimated", "unestimated", "seller_stated"])
        self.assertEqual((values[0]["low"], values[0]["high"]), (3200, 4500))
        self.assertEqual(self.client.post("/v1/evaluations", json=listing).json(), result)
        pricing_request, = self.requests
        self.assertEqual(len(json.loads(pricing_request["messages"][1]["content"])), 1)

        self.output = {"reply": "The headphones have a rough AI estimate.", "updates": []}
        self.assertEqual(self.chat("How much are the headphones worth?", listing).status_code, 200)
        self.assertEqual(len(self.requests), 2)
        context = json.loads(self.requests[-1]["messages"][1]["content"])["current_context"]
        self.assertEqual(context["comparison"]["accessory_values"], values)

        self.output = {"estimates": [{
            "id": 1, "model_evidence": "Invented Model", "low": 500, "high": 800, "note": "Used.",
        }]}
        vague = self.client.post("/v1/evaluations", json=LISTING | {"inclusions": "Wireless earbuds"}).json()
        self.assertEqual(vague["accessory_values"][0]["status"], "unestimated")
        self.assertEqual(vague["comparison"], result["comparison"])
        self.assertEqual(len(self.requests), 3)

    def test_repair_drafts_are_reused_and_kept_out_of_checked_quotes(self):
        self.output = {"low": 1000, "high": 2000, "rationale": "Assumes a wired charging port replacement."}
        listing = LISTING | {"known_defects": "Charging port not working"}
        body = {"listing": listing, "fault": "Charging port failure"}
        endpoint = "/v1/repair-quotes/suggest"
        created = self.client.post(endpoint, json=body)
        self.assertEqual(created.status_code, 200, created.text)
        draft = created.json()
        self.assertEqual((draft["low"], draft["high"], draft["status"]), (1000, 2000, "unverified"))
        sent, = self.requests
        self.assertEqual(json.loads(sent["messages"][1]["content"]), {
            "model": "iPhone 15", "storage": "512 GB", "fault": "Charging port failure",
        })
        self.assertEqual(sent["response_format"]["json_schema"]["schema"]["required"], ["low", "high", "rationale"])

        with TestClient(create_app(self.database, dataset="sample")) as reopened:
            replayed = reopened.post(endpoint, json=body)
            self.assertEqual(replayed.status_code, 200, replayed.text)
            self.assertEqual(replayed.json(), draft)
            self.assertEqual(reopened.post("/v1/repair-quotes/lookup", json=listing).json()["quotes"], [])
        self.assertEqual(len(self.requests), 1)

        with closing(sqlite3.connect(self.database)) as connection, connection:
            connection.execute("UPDATE repair_suggestions SET generated_at = '2000-01-01T00:00:00+00:00'")
        refreshed = self.client.post(endpoint, json=body)
        self.assertEqual(refreshed.status_code, 200, refreshed.text)
        self.assertNotEqual(refreshed.json()["id"], draft["id"])
        self.assertEqual(len(self.requests), 2)

    def test_automatic_defect_estimates_adjust_the_range_and_persist_for_future_comparisons(self):
        listing = {
            "model": "iPhone 13", "storage": "128 GB", "asking_price": 16500,
            "battery_health": 80, "listed_condition": "Good",
            "known_defects": "Ghost touch, Speakers crackle during calls",
        }
        self.output = {"lines": [
            {"fault_ids": [1], "amount": 200, "note": "Assumes intermittent unintended taps."},
            {"fault_ids": [2], "amount": 650, "note": "Assumes the noise occurs only on calls."},
        ]}
        compare = self.client.post("/v1/evaluations", json=listing)
        self.assertEqual(compare.status_code, 200, compare.text)
        result = compare.json()
        self.assertEqual(result["defect_comparison"]["method"], "ai_adjusted")
        adjustment = result["defect_comparison"]["adjustment"]
        self.assertEqual(adjustment["deduction"], 850)
        self.assertEqual((result["comparison"]["low"], result["comparison"]["high"]), (13875, 16024))
        self.assertEqual(result["verdict"]["headline"], "Priced High")
        self.assertEqual([line["amount"] for line in adjustment["lines"]], [200, 650])
        self.assertEqual([impact["status"] for impact in result["defect_impacts"]], ["adjusted", "adjusted"])
        pricing_request, = self.requests
        context = json.loads(pricing_request["messages"][1]["content"])
        self.assertNotIn("asking_price", context)
        self.assertEqual(context["model"], "iPhone 13")
        speaker = next(fault for fault in context["faults"] if "speaker" in fault["description"])
        self.assertIn("ringtone volume", speaker["inspection_rule"])
        self.assertTrue(any("ringtone volume" in question for question in result["seller_questions"]))

        with patch.dict(os.environ, {"GROQ_API_KEY": ""}), TestClient(create_app(self.database, dataset="sample")) as restarted:
            cached = restarted.post("/v1/evaluations", json=listing | {
                "asking_price": 15000,
                "known_defects": "Speakers crackle during calls, Ghost touch",
            })
            self.assertEqual(cached.status_code, 200, cached.text)
            self.assertEqual(cached.json()["defect_comparison"]["adjustment"], adjustment)
            self.assertEqual(cached.json()["verdict"]["headline"], "Fair Price")

        self.output = {"reply": "The asking price is above the adjusted range.", "updates": []}
        self.assertEqual(self.chat("How was the deduction calculated?", listing).status_code, 200)
        self.assertEqual(len(self.requests), 2)
        chat_facts = json.loads(self.requests[-1]["messages"][1]["content"])["current_context"]["comparison"]
        self.assertEqual(chat_facts["defect_comparison"]["adjustment"], adjustment)

    def test_inspection_rules_gate_pricing_and_prefer_sample_pairs_to_groq(self):
        listing = LISTING | {
            "model": "iPhone 13", "storage": "128 GB", "battery_health": 87,
            "listed_condition": "Good",
        }
        locked = self.client.post("/v1/evaluations", json=listing | {
            "activation_locked": False, "known_defects": "Seller says iPhone Locked to Owner, speaker sounds muffled",
        }).json()
        self.assertEqual(locked["verdict"]["kind"], "activation_locked")
        self.assertIsNone(locked["comparison"])

        uncertain = self.client.post("/v1/evaluations", json=listing | {
            "repairs": "Unknown Part: Battery", "known_defects": "Screen issue",
        }).json()
        self.assertIsNone(uncertain["defect_comparison"])
        self.assertEqual([impact["status"] for impact in uncertain["defect_impacts"]], ["unknown", "unknown"])
        self.assertTrue(any("Parts and Service History screenshot" in question for question in uncertain["seller_questions"]))
        self.assertTrue(any("responds to touch" in question for question in uncertain["seller_questions"]))

        backed = self.client.post("/v1/evaluations", json=listing | {
            "known_defects": "No Face ID, unknown part",
        }).json()
        self.assertEqual(backed["defect_comparison"]["method"], "adjusted")
        self.assertEqual(backed["defect_comparison"]["adjustment"]["sample_pairs"], 8)
        self.assertEqual([impact["status"] for impact in backed["defect_impacts"]], ["adjusted", "unknown"])
        self.assertEqual(self.requests, [])

    def test_grouped_defect_deduction_and_clarification_apply_once(self):
        listing = LISTING | {"known_defects": "Broken screen, No display, May issue"}
        self.output = {"lines": [
            {"fault_ids": [1, 3], "amount": 1800, "note": "Assumes related damage to the same display."},
            {"fault_ids": [2], "amount": None, "note": "Which other feature has a problem?"},
        ]}
        response = self.client.post("/v1/evaluations", json=listing)
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        adjustment = result["defect_comparison"]["adjustment"]
        self.assertEqual(adjustment["deduction"], 1800)
        self.assertEqual(set(adjustment["lines"][0]["faults"]), {"Screen damage", "Display failure"})
        self.assertEqual(result["verdict"]["next_step"], "Which other feature has a problem?")
        self.assertEqual([impact["status"] for impact in result["defect_impacts"]].count("unknown"), 1)

    def test_repair_and_independent_defect_share_one_estimate_and_base_range(self):
        listing = LISTING | {
            "model": "iPhone 13", "storage": "128 GB", "battery_health": None, "listed_condition": None,
        }
        baseline = self.client.post("/v1/evaluations", json=listing | {"repairs": "No repairs"}).json()
        listing |= {"repairs": "Aftermarket screen replacement", "known_defects": "recognized speaker fault"}
        self.output = {"lines": [
            {"fault_ids": [1], "amount": 400, "note": "Assumes audio failure at the loudspeaker."},
            {"fault_ids": [2], "amount": 500, "note": "Assumes a working aftermarket screen."},
        ]}
        response = self.client.post("/v1/evaluations", json=listing)
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        self.assertEqual(result["matches"], baseline["matches"])
        self.assertEqual(result["repair_impact"]["status"], "adjusted")
        self.assertEqual(result["repair_impact"]["amount"], 500)
        self.assertEqual(result["defect_comparison"]["adjustment"]["deduction"], 400)
        self.assertEqual(result["defect_comparison"]["adjustment"]["lines"][0]["faults"], ["recognized speaker fault"])
        for boundary in ("low", "high", "median"):
            self.assertEqual(result["comparison"][boundary], baseline["comparison"][boundary] - 900)
        self.assertEqual(len(self.requests), 1)
        self.assertEqual(self.client.post("/v1/evaluations", json=listing).json(), result)
        self.assertEqual(len(self.requests), 1)

        listing["known_defects"] = "cant insert sim card, cant use mobile data, recognized speaker fault"
        self.output = {"lines": [
            {"fault_ids": [1], "amount": 300, "note": "Assumes the SIM tray jams."},
            {"fault_ids": [2], "amount": 700, "note": "Assumes a separate mobile-data problem."},
            {"fault_ids": [3], "amount": 400, "note": "Assumes audio failure at the loudspeaker."},
            {"fault_ids": [4], "amount": 500, "note": "Assumes a working aftermarket screen."},
        ]}
        response = self.client.post("/v1/evaluations", json=listing)
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        self.assertEqual(result["matches"], baseline["matches"])
        self.assertEqual(result["repair_impact"]["amount"], 500)
        adjustment = result["defect_comparison"]["adjustment"]
        self.assertEqual(adjustment["deduction"], 1400)
        self.assertEqual([line["faults"] for line in adjustment["lines"]], [
            ["cant insert sim card"], ["cant use mobile data"], ["recognized speaker fault"],
        ])
        for boundary in ("low", "high", "median"):
            self.assertEqual(result["comparison"][boundary], baseline["comparison"][boundary] - 1900)
        self.assertEqual(len(self.requests), 2)

    def test_repair_only_estimate_and_out_of_range_amount(self):
        listing = LISTING | {"repairs": "Aftermarket screen replacement"}
        baseline = self.client.post("/v1/evaluations", json=listing | {"repairs": "No repairs"}).json()
        over_limit = baseline["comparison"]["low"] * 15 // 100 + 1
        self.output = {"lines": [{"fault_ids": [1], "amount": over_limit, "note": "Too high."}]}
        rejected = self.client.post("/v1/evaluations", json=listing).json()
        self.assertEqual(rejected["repair_impact"]["status"], "verify")
        self.assertIn("temporarily unavailable", rejected["repair_impact"]["reason"])
        self.assertTrue(rejected["ai_estimate_unavailable"])
        self.output = {"lines": [{"fault_ids": [1], "amount": 500, "note": "Assumes an aftermarket display."}]}
        result = self.client.post("/v1/evaluations", json=listing).json()
        self.assertEqual(result["repair_impact"]["amount"], 500)
        self.assertFalse(result["ai_estimate_unavailable"])
        self.assertIsNone(result["defect_comparison"])
        self.assertEqual(result["comparison"]["low"], baseline["comparison"]["low"] - 500)
        self.assertEqual(len(self.requests), 2)

    def test_repair_impact_explains_when_the_no_repair_sample_is_too_small(self):
        listing = LISTING | {"model": "iPhone 11", "storage": "256 GB", "repairs": "Aftermarket screen replacement"}
        result = self.client.post("/v1/evaluations", json=listing).json()
        self.assertEqual(result["status"], "compared")
        self.assertEqual(result["repair_impact"]["status"], "verify")
        self.assertIn("Found 5", result["repair_impact"]["reason"])
        self.assertFalse(result["ai_estimate_unavailable"])
        self.assertEqual(self.requests, [])

    def test_unknown_or_overlapping_repairs_only_get_seller_checks(self):
        for repair in ("Screen replaced", "No aftermarket screen installed"):
            result = self.client.post("/v1/evaluations", json=LISTING | {"repairs": repair}).json()
            self.assertEqual(result["repair_impact"]["status"], "verify")
            self.assertIn(result["repair_impact"]["note"], result["seller_questions"])
        self.assertEqual(self.requests, [])
        self.output = {"lines": [{"fault_ids": [1], "amount": 500, "note": "Assumes Face ID is unavailable."}]}
        listing = LISTING | {"repairs": "Aftermarket screen installed", "known_defects": "No Face ID"}
        result = self.client.post("/v1/evaluations", json=listing).json()
        self.assertEqual(result["repair_impact"]["status"], "verify")
        self.assertIn("overlap", result["repair_impact"]["reason"])
        self.assertEqual(result["defect_comparison"]["adjustment"]["deduction"], 500)
        facts = json.loads(self.requests[0]["messages"][1]["content"])
        self.assertNotIn("repair", facts)

        unclassified = self.client.post("/v1/evaluations", json=listing | {"known_defects": "cant use data"}).json()
        self.assertEqual(unclassified["repair_impact"]["status"], "verify")
        self.assertIn("Clarify which feature", unclassified["repair_impact"]["reason"])

        self.output = {"lines": [
            {"fault_ids": [1], "amount": 300, "note": "Assumes the SIM tray jams."},
            {"fault_ids": [2], "amount": 800, "note": "Assumes the display registers unintended taps."},
            {"fault_ids": [3], "amount": 400, "note": "Assumes audio failure at the loudspeaker."},
        ]}
        response = self.client.post("/v1/evaluations", json=listing | {
            "repairs": "Aftermarket screen replacement",
            "known_defects": "cant insert sim card, Ghost touch, recognized speaker fault",
        })
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        self.assertEqual(result["repair_impact"]["status"], "verify")
        self.assertIn("Ghost touch may overlap with the screen replacement", result["repair_impact"]["reason"])
        self.assertEqual(result["defect_comparison"]["adjustment"]["deduction"], 1500)
        facts = json.loads(self.requests[-1]["messages"][1]["content"])
        self.assertNotIn("repair", facts)

    def test_invalid_ai_deductions_do_not_change_the_reference_or_get_cached(self):
        listing = LISTING | {"known_defects": "Speakers crackle during calls"}
        for ids, amount in (([1, 1], 200), ([1], 100000), ([1], -100)):
            with self.subTest(ids=ids, amount=amount):
                self.output = {"lines": [{"fault_ids": ids, "amount": amount, "note": "Draft."}]}
                response = self.client.post("/v1/evaluations", json=listing)
                self.assertEqual(response.status_code, 200, response.text)
                self.assertIsNone(response.json()["defect_comparison"])
                self.assertTrue(response.json()["ai_estimate_unavailable"])
        self.assertEqual(len(self.requests), 3)
        with closing(sqlite3.connect(self.database)) as connection:
            self.assertEqual(connection.execute("SELECT COUNT(*) FROM ai_defect_estimates").fetchone()[0], 0)

    def test_repair_draft_endpoint_requires_a_reported_fault_and_can_abstain(self):
        self.output = {"low": None, "high": None, "rationale": "Ask for a display diagnosis first."}
        listing = LISTING | {"known_defects": "Screen issue"}
        endpoint = "/v1/repair-quotes/suggest"
        mismatch = self.client.post(endpoint, json={"listing": listing, "fault": "Face ID failure"})
        self.assertEqual(mismatch.status_code, 422)
        self.assertEqual(self.requests, [])
        lookup = self.client.post("/v1/repair-quotes/lookup", json=listing)
        fault, = lookup.json()["faults"]
        unknown = self.client.post(endpoint, json={"listing": listing, "fault": fault})
        self.assertEqual(unknown.status_code, 422, unknown.text)
        self.assertIn("diagnose", unknown.json()["detail"])

        self.output = {"low": 3000, "high": 1500, "rationale": "Invalid range."}
        invalid = self.client.post(endpoint, json={"listing": listing, "fault": fault})
        self.assertEqual(invalid.status_code, 502, invalid.text)
        with closing(sqlite3.connect(self.database)) as connection:
            self.assertEqual(connection.execute("SELECT COUNT(*) FROM repair_suggestions").fetchone()[0], 0)

    def test_vision_uses_image_data_and_normalizes_only_supported_values(self):
        self.output = {
            "status": "listing",
            "description_cut_off": True,
            "fields": {
                "model": "iphone15", "storage": "512gb", "asking_price": "PHP22",
                "battery_health": "181%", "warranty": "Unknown",
                "activation_lock": "Off", "contact": "should be dropped",
            },
        }
        with self.assertLogs("uvicorn.error.api", level="INFO") as logs:
            result = self.extract()
        self.assertEqual(result.status_code, 200, result.text)
        message, = logs.output
        self.assertIn("POST '/v1/extractions' status=200 elapsed_ms=", message)
        self.assertEqual(result.json()["fields"], {
            "model": "iPhone 15", "storage": "512 GB",
            "asking_price": "22000", "activation_lock": "Off",
        })
        self.assertTrue(result.json()["price_needs_confirmation"])
        self.assertTrue(result.json()["notes"])
        sent, = self.requests
        self.assertEqual(sent["model"], VISION_MODEL)
        self.assertEqual(sent["response_format"], {"type": "json_object"})
        self.assertEqual(sent["messages"][1]["content"][1]["image_url"]["url"], f"data:image/png;base64,{self.image}")

    def test_invalid_image_and_missing_key_return_recoverable_errors(self):
        with self.assertLogs("uvicorn.error.api", level="WARNING") as logs:
            bad = self.extract("%%%")
        self.assertEqual(bad.status_code, 422)
        message, = logs.output
        self.assertIn("POST '/v1/extractions' status=422 elapsed_ms=", message)
        self.assertIn(bad.json()["detail"], message)
        self.assertNotIn("%%%", message)
        with (
            patch.dict(os.environ, {"GROQ_API_KEY": ""}),
            self.assertLogs("uvicorn.error.groq", level="ERROR") as logs,
        ):
            unavailable = self.extract()
        self.assertEqual(unavailable.status_code, 503)
        self.assertEqual(unavailable.json()["detail"], "AI is temporarily unavailable. Try again.")
        self.assertIn("GROQ_API_KEY", logs.output[0])
        self.assertEqual(self.requests, [])

    def test_extraction_errors_use_provider_neutral_copy(self):
        for provider_status, status, detail in (
            (401, 503, "AI is temporarily unavailable. Try again."),
            (413, 422, "Could not read this image. Try a smaller screenshot or enter details manually."),
        ):
            with self.subTest(provider_status=provider_status):
                self.provider_status = provider_status
                with self.assertLogs("uvicorn.error", level="WARNING"):
                    response = self.extract()
                self.assertEqual(response.status_code, status)
                self.assertEqual(response.json()["detail"], detail)

    def test_extraction_separates_seller_color_from_model_name(self):
        for seller_text, model in (
            ("Iphone11 white starlight", "iPhone 11"),
            ("iPhone 13 Pro (Sierra Blue)", "iPhone 13 Pro"),
            ("iPhone 11 Pro Max white", "iPhone 11 Pro Max"),
            ("iPhone 13 mini starlight", "iPhone 13 mini starlight"),
        ):
            with self.subTest(seller_text=seller_text):
                self.output = {"status": "listing", "fields": {"model": seller_text}}
                response = self.extract()
                self.assertEqual(response.status_code, 200, response.text)
                self.assertEqual(response.json()["fields"]["model"], model)

    def test_batch_extraction_merges_details_and_returns_conflicts_with_sources(self):
        self.output = {"screenshots": [
            {"screenshot": 2, "status": "listing", "fields": {"battery_health": "87%", "asking_price": "24000"}},
            {"screenshot": 1, "status": "listing", "fields": {"model": "iPhone 13", "storage": "128GB", "asking_price": "22000"}},
            {"screenshot": 3, "status": "unreadable", "fields": {}},
        ]}
        response = self.client.post("/v1/extractions", json={"images_base64": [self.image] * 3})
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        self.assertEqual(result["fields"], {"model": "iPhone 13", "storage": "128 GB", "battery_health": "87"})
        self.assertEqual(result["conflicts"]["asking_price"], [
            {"value": "22000", "screenshot": 1}, {"value": "24000", "screenshot": 2},
        ])
        self.assertIn("screenshot 3", result["notes"][0])
        sent, = self.requests
        content = sent["messages"][-1]["content"]
        self.assertEqual([item["text"] for item in content if item["type"] == "text"], ["Screenshot 1", "Screenshot 2", "Screenshot 3"])

    def test_mixed_language_defect_is_priced_by_symptom_and_unclear_gap_is_held(self):
        notes = "app camera is delayed pag e turn to back or front and naay kang'a sa upper left side"
        repairs = "replaced battery; changed orig LCD; changed backglass"
        self.output = {"status": "listing", "fields": {"known_defects": notes, "repairs": repairs}}
        extracted = self.extract().json()
        self.assertEqual(extracted["fields"], {"known_defects": notes, "repairs": repairs})
        self.assertEqual(len(extracted["readings"]), 4)
        self.assertTrue(any("seller describes as an original LCD" in row["meaning"] for row in extracted["readings"]))

        self.output = {"lines": [{"fault_ids": [1], "amount": 350, "note": "Assumes the delay only occurs when switching cameras."}]}
        listing = LISTING | extracted["fields"]
        evaluation = self.client.post("/v1/evaluations", json=listing)
        self.assertEqual(evaluation.status_code, 200, evaluation.text)
        result = evaluation.json()
        self.assertEqual(result["defect_comparison"]["adjustment"]["deduction"], 350)
        self.assertEqual(result["defect_impacts"], [
            {"label": "Camera switching lag", "status": "adjusted"},
            {"label": "Possible gap or separation at the upper-left corner.", "status": "unknown"},
        ])
        self.assertEqual(result["repair_impact"]["label"], repairs)
        self.assertIn("upper-left corner", result["verdict"]["next_step"])
        facts = json.loads(self.requests[-1]["messages"][1]["content"])
        self.assertEqual([fault["description"] for fault in facts["faults"]], ["camera switching lag"])
        self.assertEqual(len(self.requests), 2)

        self.output = {"reply": "Ask for a close-up of the corner.", "updates": []}
        self.assertEqual(self.chat("What should I check?", listing).status_code, 200)
        context = json.loads(self.requests[-1]["messages"][1]["content"])["current_context"]
        self.assertEqual(context["listing"]["known_defects"], notes)
        self.assertEqual(context["comparison"]["readings"], result["readings"])

    def test_manual_interpretation_holds_uncertain_clauses_and_rejects_unbacked_quotes(self):
        self.output = {"readings": [
            {"field": "known_defects", "original": "naay lain nga problema", "meaning": "Other problem mentioned.",
             "question": "Which feature is affected?"},
            {"field": "known_defects", "original": "Invented quote", "meaning": "Display failure", "question": None},
        ]}
        response = self.client.post("/v1/evaluations", json=LISTING | {"known_defects": "naay lain nga problema"})
        self.assertEqual(response.status_code, 200, response.text)
        result = response.json()
        self.assertEqual(result["verdict"]["next_step"], "Which feature is affected?")
        self.assertEqual(result["defect_impacts"], [{"label": "Other problem mentioned.", "status": "unknown"}])
        self.assertIsNone(result["defect_comparison"])
        self.assertEqual(len(self.requests), 1)

    def test_vision_interpretation_is_reused_for_pricing(self):
        notes = "guba ang rear camera"
        self.output = {"status": "listing", "fields": {"known_defects": notes}, "readings": [{
            "field": "known_defects", "original": notes, "meaning": "Rear camera not working", "question": None,
        }]}
        extraction = self.extract().json()
        self.assertEqual(extraction["fields"]["known_defects"], notes)
        self.assertEqual(extraction["readings"][0]["meaning"], "Rear camera not working")

        self.output = {"lines": [{"fault_ids": [1], "amount": 700, "note": "Assumes the rear camera cannot take photos."}]}
        response = self.client.post("/v1/evaluations", json=LISTING | extraction["fields"])
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["defect_impacts"], [{"label": "Rear camera failure", "status": "adjusted"}])
        self.assertEqual(len(self.requests), 2)

    def test_batch_extraction_checks_limits_listing_identity_and_equivalent_prices(self):
        endpoint = "/v1/extractions"
        for images in ([], [self.image] * 4):
            self.assertEqual(self.client.post(endpoint, json={"images_base64": images}).status_code, 422)
        bad = self.client.post(endpoint, json={"images_base64": [self.image, "%%%"]})
        self.assertEqual(bad.status_code, 422)
        self.assertIn("Screenshot 2", bad.json()["detail"])
        self.assertEqual(self.requests, [])

        body = {"images_base64": [self.image] * 2}
        self.output = {"mixed_listings": True, "screenshots": []}
        self.assertEqual(self.client.post(endpoint, json=body).status_code, 422)
        self.output = {"screenshots": [
            {"screenshot": 1, "status": "listing", "fields": {"asking_price": "PHP22"}},
            {"screenshot": 2, "status": "listing", "fields": {"asking_price": "₱22,000"}},
        ]}
        result = self.client.post(endpoint, json=body).json()
        self.assertEqual(result["fields"], {"asking_price": "22000"})
        self.assertEqual(result["conflicts"], {})
        self.assertFalse(result["price_needs_confirmation"])

    def test_provider_rate_limit_and_unreadable_listing(self):
        self.provider_status = 429
        self.provider_error_body = {"error": {
            "code": "rate_limit_exceeded",
            "message": "provider error with private request content",
        }}
        with self.assertLogs("uvicorn.error", level="WARNING") as logs:
            response = self.extract()
        self.assertEqual(response.status_code, 429)
        self.assertEqual(response.headers["Retry-After"], "10")
        provider_log, api_log = logs.output
        self.assertIn("provider_code=rate_limit_exceeded", provider_log)
        self.assertNotIn("private request content", provider_log)
        self.assertIn(response.json()["detail"], api_log)
        self.provider_status = 200
        self.output = {"status": "unreadable", "fields": {}}
        self.assertEqual(self.extract().status_code, 422)

    def test_groq_requests_share_a_connection_pool(self):
        self.output = {"status": "listing", "fields": {"model": "iPhone 15"}}
        self.assertEqual(self.extract().status_code, 200)
        self.assertEqual(self.extract().status_code, 200)
        self.assertEqual(len(self.requests), 2)
        self.assertEqual(self.transport.opens, 1)

    def test_timeout_logs_the_network_stage_without_request_content(self):
        for error in (httpx.ConnectTimeout, httpx.WriteTimeout, httpx.ReadTimeout):
            with self.subTest(error=error):
                self.provider_error = error
                with self.assertLogs("uvicorn.error", level="WARNING") as logs:
                    response = self.extract()
                self.assertEqual(response.status_code, 504)
                message, retry_log, repeated_failure, api_log = logs.output
                self.assertIn(f"type={error.__name__}", message)
                self.assertIn("elapsed_ms=", message)
                self.assertIn("retrying with one screenshot", retry_log)
                self.assertIn(f"type={error.__name__}", repeated_failure)
                self.assertNotIn("unsanitized upstream error", message)
                self.assertIn(response.json()["detail"], api_log)

    def test_invalid_groq_reply_logs_the_validation_message_without_listing_content(self):
        self.output = {"status": "listing", "fields": {"asking_price": ["private listing content"]}}
        with self.assertLogs("uvicorn.error", level="WARNING") as logs:
            response = self.extract()
        self.assertEqual(response.status_code, 502)
        provider_log, retry_log, repeated_failure, api_log = logs.output
        self.assertIn("Input should be a valid string", provider_log)
        self.assertNotIn("private listing content", provider_log)
        self.assertIn("retrying with one screenshot", retry_log)
        self.assertIn("Input should be a valid string", repeated_failure)
        self.assertIn(response.json()["detail"], api_log)

    def test_batch_extraction_recovers_with_one_screenshot_after_provider_failure(self):
        self.next_provider_response = httpx.Response(503, json={"error": {"code": "service_unavailable"}})
        self.output = {"status": "listing", "fields": {"model": "iPhone 15", "storage": "512 GB"}}
        with self.assertLogs("uvicorn.error", level="WARNING"):
            response = self.client.post("/v1/extractions", json={"images_base64": [self.image] * 2})
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["fields"], self.output["fields"])
        self.assertIn("first screenshot", response.json()["notes"][0])
        for index, expected_images in enumerate((2, 1)):
            content = self.requests[index]["messages"][-1]["content"]
            self.assertEqual(sum(item["type"] == "image_url" for item in content), expected_images)

    def test_chat_receives_current_evaluation_and_returns_only_supported_proposals(self):
        self.output = {
            "reply": "I found two details to check.",
            "updates": [
                {"field": "battery_health", "value": "76", "evidence": "76%"},
                {"field": "repairs", "value": "Screen replaced", "evidence": "palit LCD"},
                {"field": "asking_price", "value": "54000", "evidence": "76%"},
                {"field": "warranty", "value": "Two months", "evidence": "a nonexistent quote"},
            ],
        }
        response = self.chat("Sabi ng seller palit LCD at 76% battery health.")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual([item["field"] for item in response.json()["updates"]], ["battery_health", "repairs"])
        sent, = self.requests
        self.assertEqual(sent["model"], CHAT_MODEL)
        self.assertTrue(sent["response_format"]["json_schema"]["strict"])
        context = json.loads(sent["messages"][-1]["content"])["current_context"]
        self.assertEqual(context["comparison"]["matched_count"], 8)
        self.assertEqual(context["comparison"]["comparison"]["low"], 31500)
        self.assertEqual(context["listing"]["battery_health"], 80)

    def test_chat_follow_up_keeps_history_when_retrying_a_tool_use_failure(self):
        listing = LISTING | {
            "model": "iPhone 14", "storage": "256 GB", "asking_price": 22000,
            "known_defects": "Very minor scratches",
        }
        question = "How do these defects affect the evaluation?"
        self.output = {"reply": "Check the scratches in person.", "updates": []}
        first = self.chat(question, listing)
        self.assertEqual(first.status_code, 200, first.text)
        history = [
            {"role": "user", "content": question},
            {"role": "assistant", "content": first.json()["reply"]},
        ]
        self.next_provider_response = httpx.Response(400, json={"error": {"code": "tool_use_failed"}})
        follow_up = "Kung na-demo nang maayos, okay ba ang presyo?"
        self.output = {"reply": "Compare the price and test the phone before paying.", "updates": []}

        with self.assertLogs("uvicorn.error.groq", level="WARNING") as logs:
            response = self.chat(follow_up, listing, history=history)

        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json(), self.output)
        _, rejected, retried = self.requests
        self.assertLess(retried["temperature"], rejected["temperature"])
        self.assertEqual(retried["messages"], rejected["messages"])
        self.assertEqual(retried["response_format"], rejected["response_format"])
        self.assertEqual([message["role"] for message in retried["messages"]], ["system", "user"])
        context = json.loads(retried["messages"][-1]["content"])
        self.assertEqual(context["conversation_history"], history)
        self.assertEqual(context["latest_buyer_message"], follow_up)
        self.assertEqual(context["current_context"]["listing"]["asking_price"], 22000)
        self.assertIn("provider_code=tool_use_failed retrying=true", logs.output[0])

    def test_chat_retries_only_the_tool_use_error_once(self):
        self.provider_status = 400
        for code, expected_attempts in (("tool_use_failed", 2), ("invalid_request_error", 1)):
            with self.subTest(code=code):
                self.provider_error_body = {"error": {"code": code}}
                self.requests.clear()
                with self.assertLogs("uvicorn.error", level="WARNING"):
                    response = self.chat("What should I check in person?")
                self.assertEqual(response.status_code, 200)
                self.assertIn("What to check with the seller", response.json()["reply"])
                self.assertEqual(len(self.requests), expected_attempts)

    def test_chat_timeout_returns_current_price_evidence_without_inventing_an_update(self):
        self.provider_error = httpx.ReadTimeout
        with self.assertLogs("uvicorn.error", level="WARNING") as logs:
            response = self.chat("What if the battery health is 70%?")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertIn("For the current listing", response.json()["reply"])
        self.assertIn("₱24,500", response.json()["reply"])
        self.assertEqual(response.json()["updates"], [])
        self.assertTrue(any("Using local chat reply status=504" in line for line in logs.output))

    def test_chat_context_keeps_the_buying_verdict_alongside_the_reference(self):
        self.output = {"reply": "Ask about reset and activation first.", "updates": []}
        response = self.chat(
            "What should I check?",
            LISTING | {"known_defects": "No Face ID, no to reset & update"},
        )
        self.assertEqual(response.status_code, 200, response.text)
        context = json.loads(self.requests[0]["messages"][-1]["content"])["current_context"]
        evaluation = context["comparison"]
        self.assertEqual(evaluation["verdict"]["kind"], "verify_before_buying")
        self.assertIn("reset and activated", evaluation["verdict"]["next_step"])
        self.assertEqual(evaluation["comparison"]["low"], 31500)

    def test_chat_receives_the_calculated_face_id_adjustment(self):
        self.output = {
            "reply": "**Mataas ang ₱16,000**\n\n**Bakit?**\n"
            "Hanggang ₱15,374 ang adjusted range. Kasama na ang ₱1,500 na Face ID deduction.\n\n"
            "**Bago bilhin**\n- Ipa-demo ang Face ID sa seller.\n"
            + "Supplemental detail for a long reply. " * 20 + "Keep this last detail.",
            "updates": [],
        }
        history = [
            {"role": "user", "content": "Sulit ba ito sa ₱16,000?"},
            {"role": "assistant", "content": "Mataas ang presyo."},
        ]
        response = self.chat("bakit?", LISTING | {
            "model": "iPhone 13", "storage": "128 GB", "battery_health": 87,
            "asking_price": 16000, "known_defects": "Face ID not working",
        }, history=history)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json(), self.output)
        self.assertGreater(len(response.json()["reply"]), 800)
        context = json.loads(self.requests[0]["messages"][-1]["content"])
        self.assertEqual(context["latest_buyer_message"], "bakit?")
        self.assertEqual(context["conversation_history"], history)
        evaluation = context["current_context"]["comparison"]
        self.assertIn("₱13,225–₱15,374", context["current_context"]["price_evidence"])
        self.assertIn("₱626 above the upper end", context["current_context"]["price_evidence"])
        self.assertIn("already includes the ₱1,500 deduction", context["current_context"]["price_evidence"])
        self.assertIn("deduction itself is estimated from 8 pairs", context["current_context"]["price_evidence"])
        self.assertEqual(evaluation["defect_comparison"]["method"], "adjusted")
        self.assertEqual(evaluation["defect_comparison"]["adjustment"]["deduction"], 1500)
        self.assertEqual(evaluation["comparison"]["high"], 15374)

    def test_hypothetical_does_not_confirm_update_even_if_model_proposes_one(self):
        self.output = {
            "reply": "A lower battery percentage could change the matching group.",
            "updates": [{"field": "battery_health", "value": "76", "evidence": "76%"}],
        }
        response = self.chat("Paano kung 76% ang battery health?")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["updates"], [])

    def test_spelled_out_battery_correction_is_proposed_even_after_a_generic_reply(self):
        self.output = {"reply": "Got it!", "updates": []}
        message = "oh theres a mistake the seller meant 90 percent of battery"
        for current in (80, None):
            with self.subTest(current=current):
                response = self.chat(message, LISTING | {"battery_health": current})
                self.assertEqual(response.status_code, 200, response.text)
                self.assertEqual(response.json()["updates"], [
                    {
                        "field": "battery_health",
                        "value": "90",
                        "evidence": "90 percent of battery",
                    },
                ])

    def test_chat_accepts_full_phrase_as_evidence_for_a_percentage(self):
        evidence = "seller confirmed battery health is 90 percent"
        self.output = {
            "reply": "Review the correction.",
            "updates": [{"field": "battery_health", "value": "90 percent", "evidence": evidence}],
        }
        response = self.chat(f"The {evidence}. How does that affect the price?")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["updates"][0]["value"], "90")
        self.assertEqual(response.json()["updates"][0]["evidence"], evidence)

    def test_battery_fallback_skips_negations_charge_levels_and_ambiguous_readings(self):
        self.output = {"reply": "Can you confirm the battery health?", "updates": []}
        for message in (
            "If the seller meant 90 percent of battery, that would help.",
            "Is the battery 90 percent",
            "It is not 90 percent of battery.",
            "The battery is 90% charged.",
            "The battery is 90%. The battery is 84%.",
        ):
            with self.subTest(message=message):
                response = self.chat(message)
                self.assertEqual(response.status_code, 200, response.text)
                self.assertEqual(response.json()["updates"], [])


if __name__ == "__main__":
    unittest.main()
