import json
import os
import shutil
import tempfile
import unittest

import helpers as H


class FinalReportTests(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.t)
        self.out = os.path.join(self.t, "r.docx")
        self.lease = os.path.join(self.t, "lease.redacted.txt")
        shutil.copy(H.LEASE, self.lease)

    def write(self, d):
        p = os.path.join(self.t, "l.json")
        with open(p, "w", encoding="utf-8") as f:
            json.dump(d, f)
        return p

    def final(self, d, *extra):
        return H.py("build_report.py", self.write(d), self.out, "--final", *extra)

    def good(self):
        d = H.gold()
        for tpc in d["state_law_topics"]:
            tpc["source_url"] = "https://leg.state.gov/statute/123"
        return d

    def confirm(self):
        return H.py("redact.py", "confirm", self.lease, "--by", "Tester", "--yes")

    def refused(self, d, needle, *extra):
        r = self.final(d, *extra)
        self.assertNotEqual(r.returncode, 0, r.stdout)
        self.assertIn(needle, r.stdout)
        self.assertFalse(os.path.exists(self.out))

    def test_sample_mode_builds(self):
        r = self.final(H.gold(), "--sample")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_requires_lease_text(self):
        self.refused(self.good(), "--lease-text FILE is required")

    def test_requires_redaction_confirmation(self):
        self.refused(self.good(), "REDACTION", "--lease-text", self.lease)

    def test_confirmation_invalidated_by_edit(self):
        self.assertEqual(self.confirm().returncode, 0)
        with open(self.lease, "a") as f:
            f.write("\nchanged")
        self.refused(self.good(), "changed after it was confirmed", "--lease-text", self.lease)

    def test_success_non_sample(self):
        self.assertEqual(self.confirm().returncode, 0)
        r = self.final(self.good(), "--lease-text", self.lease)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(os.path.getsize(self.out) > 0)

    def test_invented_quote_blocks(self):
        self.confirm()
        d = self.good(); d["key_dates"][0]["source"]["quote"] = "Rent is due in advance on January 1, 2027 forever."
        self.refused(d, "QUOTE NOT FOUND", "--lease-text", self.lease)

    def test_missing_human_review(self):
        d = self.good(); d["document"]["human_review"]["completed_by"] = None
        self.refused(d, "human_review.completed_by", "--sample")

    def test_open_reviewer_question(self):
        d = H.gold(); d["reviewer_questions"] = ["Is page 3 complete?"]
        self.refused(d, "open reviewer question", "--sample")

    def test_scan_issue_needs_resolution(self):
        d = H.gold(); d["document"]["scan_issues"] = [{"page": 2, "problem": "blurry"}]
        self.refused(d, "no 'resolution'", "--sample")

    def test_unverified_state_topic(self):
        d = H.gold(); d["state_law_topics"][0]["human_verified"] = False
        self.refused(d, "not verified", "--sample")

    def test_state_url_must_be_https(self):
        d = H.gold(); d["state_law_topics"][0]["source_url"] = "http://leg.state.gov/x"
        self.refused(d, "https", "--sample")

    def test_placeholder_url_blocked_when_real(self):
        self.confirm()
        d = H.gold()
        self.refused(d, "placeholder host", "--lease-text", self.lease)

    def test_check_status_needs_note(self):
        d = H.gold()
        it = next(i for i in d["key_dates"] if i["status"] == "check"); it["reviewer_note"] = None
        self.refused(d, "no reviewer_note", "--sample")

    def test_no_state_topics_omits_section(self):
        d = H.gold(); d["state_law_topics"] = []
        r = self.final(d, "--sample")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        from docx import Document
        text = "\n".join(p.text for p in Document(self.out).paragraphs)
        self.assertIn("does not cover state or local", text)
        self.assertNotIn("State rules to check", text)

    def test_structure_error_blocks(self):
        d = H.gold(); d["key_dates"][0]["status"] = "maybe"
        self.refused(d, "STRUCTURE", "--sample")


if __name__ == "__main__":
    unittest.main()
