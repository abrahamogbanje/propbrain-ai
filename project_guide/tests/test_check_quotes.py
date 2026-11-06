import unittest

import check_quotes as C
import helpers as H


class QuoteTests(unittest.TestCase):
    def cats(self, d, raw=None):
        return [c for c, _ in C.all_problems(d, raw or H.lease_text()) if c != "WARNING"]

    def test_gold_clean(self):
        self.assertEqual(self.cats(H.gold()), [])

    def test_invented_quote(self):
        d = H.gold(); d["key_dates"][0]["source"]["quote"] = "The tenant shall pay January 1, 2027 in advance."
        self.assertIn("QUOTE NOT FOUND", self.cats(d))

    def test_wrong_page(self):
        d = H.gold(); d["key_dates"][0]["source"]["page"] = 3
        self.assertIn("WRONG PAGE", self.cats(d))

    def test_page_count_mismatch(self):
        d = H.gold(); d["document"]["pages_received"] = 3
        self.assertIn("PAGE COUNT", self.cats(d))

    def test_structure_problem_reported_first(self):
        d = H.gold(); d["key_dates"][0]["status"] = "maybe"
        self.assertIn("STRUCTURE", self.cats(d))

    def test_evidence_problem_reported(self):
        d = H.gold(); d["money_terms"][0]["amount_usd"] = 1
        self.assertIn("EVIDENCE", self.cats(d))

    def test_curly_quotes_and_spacing_ignored(self):
        raw = "[[PAGE 1]]\nIt’s   a   test of the   rent is $1,500 clause.\n"
        d = H.gold()
        d["document"]["pages_received"] = 1
        self.assertEqual([c for c, _ in C.text_problems({"document": {"pages_received": 1}, "x": {"quote": "It's a test of the rent is $1,500 clause.", "page": 1}}, raw)], [])


if __name__ == "__main__":
    unittest.main()
