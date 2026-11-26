import os
import unittest
from datetime import date, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from fastapi.testclient import TestClient

from app.main import create_app

LISTING = {
    "model": "iPhone 13",
    "storage": "128 GB",
    "asking_price": 10000,
    "battery_health": 88,
    "listed_condition": "Good",
    "known_defects": "Cracked screen, touch works",
}
FAULT = "Cracked screen with working touch"
TODAY = date(2026, 11, 24)
QUOTE = {
    "listing": LISTING,
    "fault": FAULT,
    "amount": 2000,
    "source": "Example repair shop, quote 1124",
    "location": "Quezon City",
    "quoted_on": TODAY.isoformat(),
}
QUOTES = "/v1/repair-quotes"


class RepairQuoteTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.dict(os.environ, {"GROQ_API_KEY": ""}))
        directory = self.enterContext(TemporaryDirectory())
        self.database = Path(directory) / "quotes.sqlite3"
        self.clock = self.enterContext(patch("app.repair_quotes.quote_today", return_value=TODAY))
        self.client = self.enterContext(TestClient(create_app(self.database, dataset="sample")))

    def lookup(self, listing=None):
        reply = self.client.post(f"{QUOTES}/lookup", json=listing or LISTING)
        self.assertEqual(reply.status_code, 200, reply.text)
        return reply.json()

    def test_quote_is_saved_once_reused_and_separate_from_the_price_verdict(self):
        initial = self.client.post("/v1/evaluations", json=LISTING).json()
        self.assertEqual(self.lookup()["faults"], [FAULT])
        saved = self.client.post(QUOTES, json=QUOTE)
        self.assertEqual(saved.status_code, 200, saved.text)
        quote = saved.json()
        self.assertTrue(quote["id"])
        self.assertEqual(
            {key: quote[key] for key in QUOTE if key != "listing"},
            {key: value for key, value in QUOTE.items() if key != "listing"},
        )
        self.assertEqual(self.client.post(QUOTES, json=QUOTE).json()["id"], quote["id"])

        with TestClient(create_app(self.database, dataset="sample")) as restarted:
            response = restarted.post(
                f"{QUOTES}/lookup",
                json=LISTING | {"model": "iphone 13 blue", "storage": "128GB", "asking_price": 12500},
            )
            self.assertEqual(response.json()["quotes"], [quote])
        self.assertEqual(self.client.post("/v1/evaluations", json=LISTING).json(), initial)

    def test_lookup_keeps_working_phone_range_when_direct_fault_matches_exist(self):
        response = self.client.post("/v1/evaluations", json=LISTING)
        self.assertEqual(response.json()["defect_comparison"]["method"], "same_defect")
        working = self.client.post(
            "/v1/evaluations", json=LISTING | {"known_defects": None},
        ).json()["comparison"]
        result = self.lookup()
        self.assertEqual(result["base_range"], {"low": working["low"], "high": working["high"]})

    def test_different_device_fault_or_severity_and_expired_quotes_remain_separate(self):
        self.assertEqual(self.client.post(QUOTES, json=QUOTE).status_code, 200)
        for change in (
            {"model": "iPhone 14"},
            {"storage": "256 GB"},
            {"known_defects": "Cracked screen"},
            {"known_defects": "Display failure"},
        ):
            with self.subTest(change=change):
                self.assertEqual(self.lookup(LISTING | change)["quotes"], [])
        self.clock.return_value = TODAY + timedelta(days=91)
        self.assertEqual(self.lookup()["quotes"], [])

    def test_saved_quotes_require_reported_fault_and_recent_sourced_amount(self):
        for changes in (
            {"fault": "Display failure"},
            {"amount": 0},
            {"amount": "2000"},
            {"source": " "},
            {"location": ""},
            {"quoted_on": (TODAY + timedelta(days=1)).isoformat()},
            {"quoted_on": (TODAY - timedelta(days=91)).isoformat()},
            {"quoted_on": "2026-11-24T00:00:00"},
            {"listing": LISTING | {"activation_locked": True}},
        ):
            with self.subTest(changes=changes):
                self.assertEqual(self.client.post(QUOTES, json=QUOTE | changes).status_code, 422)
        self.assertEqual(self.lookup()["quotes"], [])
        self.assertEqual(
            self.lookup(LISTING | {"activation_locked": True}),
            {"faults": [], "quotes": [], "base_range": None},
        )

    def test_broad_fault_labels_preserve_different_symptoms_in_the_same_category(self):
        listing = LISTING | {"known_defects": "Earpiece not working, loudspeaker not working"}
        self.assertEqual(self.lookup(listing)["faults"], ["Earpiece not working", "loudspeaker not working"])
        saved = self.client.post(
            QUOTES, json=QUOTE | {"listing": listing, "fault": "Earpiece not working"},
        )
        self.assertEqual(saved.status_code, 200, saved.text)
        self.assertEqual(
            self.lookup(listing | {"known_defects": "EARPIECE NOT WORKING"})["quotes"][0]["id"],
            saved.json()["id"],
        )
        self.assertEqual(self.lookup(listing | {"known_defects": "loudspeaker not working"})["quotes"], [])
