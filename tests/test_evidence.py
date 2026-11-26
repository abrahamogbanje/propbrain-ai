import unittest

import helpers as H
import lease_schema as L


class EvidenceTests(unittest.TestCase):
    def test_gold_passes(self):
        self.assertEqual(L.evidence_problems(H.gold()), [])

    def test_stated_item_without_quote(self):
        d = H.gold(); d["money_terms"][0]["source"]["quote"] = None
        self.assertTrue(any("needs source" in p for p in L.evidence_problems(d)))
        d = H.gold(); d["key_dates"][0]["source"] = None
        self.assertTrue(L.evidence_problems(d))

    def test_quote_length_limits(self):
        d = H.gold(); d["key_dates"][0]["source"]["quote"] = "starts January 1, 2027"[:8]
        self.assertTrue(any("too short" in p for p in L.evidence_problems(d)))
        d = H.gold(); d["key_dates"][0]["source"]["quote"] = "word " * 30 + "January 1, 2027"
        self.assertTrue(any("too long" in p for p in L.evidence_problems(d)))

    def test_page_beyond_received(self):
        d = H.gold(); d["key_dates"][0]["source"]["page"] = 99
        self.assertTrue(any("page 99" in p for p in L.evidence_problems(d)))

    def test_amount_must_be_in_quote(self):
        d = H.gold(); d["money_terms"][0]["amount_usd"] = 1600
        self.assertTrue(any("does not appear" in p for p in L.evidence_problems(d)))

    def test_date_must_be_in_quote(self):
        d = H.gold(); d["key_dates"][0]["date"] = "2027-01-02"
        self.assertTrue(any("does not appear" in p for p in L.evidence_problems(d)))

    def test_not_found_must_be_empty(self):
        d = H.gold()
        it = next(i for i in d["money_terms"] if i["status"] == "not_found")
        it["amount_usd"] = 50
        self.assertTrue(any("not_found" in p for p in L.evidence_problems(d)))

    def test_calculated_needs_calculation(self):
        d = H.gold(); d["key_dates"][0]["status"] = "calculated"; d["key_dates"][0]["calculation"] = None
        self.assertTrue(any("calculation" in p for p in L.evidence_problems(d)))

    def test_calendar_needs_date(self):
        d = H.gold(); d["key_dates"][0]["date"] = None; d["key_dates"][0]["status"] = "check"
        d["key_dates"][0]["calendar"] = {"include": True, "reminder_days_before": 7}
        self.assertTrue(any("no date" in p for p in L.evidence_problems(d)))

    def test_conflict_needs_conflict_flag(self):
        d = H.gold(); d["flags"] = [f for f in d["flags"] if f["type"] != "conflict"]
        self.assertTrue(any("no flag of type 'conflict'" in p for p in L.evidence_problems(d)))

    def test_unclear_flag_needs_quote(self):
        d = H.gold()
        fl = next(f for f in d["flags"] if f["type"] == "unclear")
        fl["source"] = {"page": 1, "clause": "1", "quote": None}
        self.assertTrue(any("needs a source quote" in p for p in L.evidence_problems(d)))

    def test_date_forms(self):
        for text in ("on January 1, 2027.", "Jan. 1st, 2027", "1 January 2027", "01/01/2027", "1/1/27", "2027-01-01", "the 1st of January, 2027"):
            self.assertTrue(L.date_in_text("2027-01-01", text), text)
        for text in ("January 11, 2027", "January 1, 2028", "February 1, 2027"):
            self.assertFalse(L.date_in_text("2027-01-01", text), text)

    def test_money_forms(self):
        self.assertTrue(L.money_in_text(1500, "rent is $1,500 monthly"))
        self.assertTrue(L.money_in_text(1500, "rent is $1500.00"))
        self.assertTrue(L.money_in_text(37.5, "fee of $37.50"))
        self.assertFalse(L.money_in_text(150, "rent is $1,500"))
        self.assertFalse(L.money_in_text(500, "rent is $1,500"))
        self.assertTrue(L.money_in_text(None, "anything"))


if __name__ == "__main__":
    unittest.main()
