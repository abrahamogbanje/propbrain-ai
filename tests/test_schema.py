import json
import os
import tempfile
import unittest

import helpers as H
import lease_schema as L


class SchemaTests(unittest.TestCase):
    def test_gold_is_valid(self):
        self.assertEqual(L.validate(H.gold()), [])

    def test_missing_sections(self):
        for k in ("document", "key_dates", "money_terms", "flags"):
            d = H.gold()
            del d[k]
            self.assertTrue(L.validate(d), k)

    def test_wrong_types(self):
        d = H.gold(); d["key_dates"] = "oops"
        self.assertTrue(any("key_dates" in p for p in L.validate(d)))
        d = H.gold(); d["money_terms"][0]["amount_usd"] = "$1,500"
        self.assertTrue(any("amount_usd" in p for p in L.validate(d)))
        d = H.gold(); d["document"]["pages_received"] = "4"
        self.assertTrue(any("pages_received" in p for p in L.validate(d)))
        d = H.gold(); d["document"]["pages_received"] = True
        self.assertTrue(L.validate(d))
        self.assertTrue(L.validate([]))

    def test_bad_enum_and_dates(self):
        d = H.gold(); d["key_dates"][0]["status"] = "probably"
        self.assertTrue(any("status" in p for p in L.validate(d)))
        d = H.gold(); d["key_dates"][0]["date"] = "2027-02-30"
        self.assertTrue(any("date" in p for p in L.validate(d)))
        d = H.gold(); d["key_dates"][0]["date"] = "01/01/2027"
        self.assertTrue(L.validate(d))
        d = H.gold(); d["flags"][0]["type"] = "scary"
        self.assertTrue(L.validate(d))

    def test_duplicate_ids(self):
        d = H.gold(); d["key_dates"][1]["id"] = d["key_dates"][0]["id"]
        self.assertTrue(any("duplicate" in p for p in L.validate(d)))

    def test_load_json_handles_truncated_and_missing(self):
        with tempfile.TemporaryDirectory() as t:
            p = os.path.join(t, "x.json")
            with open(p, "w") as f:
                f.write('{"document": {"pages_re')
            with self.assertRaises(SystemExit) as cm:
                L.load_json(p)
            self.assertIn("not valid JSON", str(cm.exception))
            with self.assertRaises(SystemExit):
                L.load_json(os.path.join(t, "nope.json"))
            with open(p, "w") as f:
                f.write("[1,2]")
            with self.assertRaises(SystemExit):
                L.load_json(p)

    def test_scripts_fail_cleanly_on_truncated_json(self):
        with tempfile.TemporaryDirectory() as t:
            p = os.path.join(t, "x.json")
            with open(p, "w") as f:
                f.write("{")
            for r in (H.py("check_quotes.py", H.LEASE, p), H.py("make_ics.py", p, os.path.join(t, "o.ics")),
                      H.py("build_report.py", p, os.path.join(t, "o.docx"))):
                self.assertNotEqual(r.returncode, 0)
                self.assertNotIn("Traceback", r.stderr)


if __name__ == "__main__":
    unittest.main()
