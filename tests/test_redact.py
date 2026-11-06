import os
import shutil
import tempfile
import unittest

import helpers as H
import redact as R


class RedactTests(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.t)

    def f(self, name, text):
        p = os.path.join(self.t, name)
        with open(p, "w", encoding="utf-8") as fh:
            fh.write(text)
        return p

    def apply(self, text, rules, *extra):
        src, rl = self.f("a.txt", text), self.f("r.txt", rules)
        out = os.path.join(self.t, "out.txt")
        return H.py("redact.py", "apply", src, rl, "-o", out, *extra), out

    def test_apply_ok_and_restore(self):
        r, out = self.apply("Tenant Jane Roe pays rent.", "Jane Roe => TENANT_1\n")
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("TENANT_1", open(out).read())
        back = os.path.join(self.t, "back.txt")
        H.py("redact.py", "restore", out, os.path.join(self.t, "r.txt"), "-o", back)
        self.assertEqual(open(back).read(), "Tenant Jane Roe pays rent.")

    def test_no_rules_fails_unless_flag(self):
        r, out = self.apply("Nothing here.", "# empty\n")
        self.assertEqual(r.returncode, 1)
        self.assertFalse(os.path.exists(out))
        r, out = self.apply("Nothing here.", "# empty\n", "--no-rules")
        self.assertEqual(r.returncode, 0)

    def test_unmatched_rule_fails(self):
        r, out = self.apply("Tenant Jane Roe.", "Jane Roe => T1\nJon Doe => T2\n")
        self.assertEqual(r.returncode, 1)
        self.assertIn("matched nothing", r.stdout)
        self.assertFalse(os.path.exists(out))
        r, out = self.apply("Tenant Jane Roe.", "Jane Roe => T1\nJon Doe => T2\n", "--allow-unmatched")
        self.assertEqual(r.returncode, 0)

    def test_residual_details_fail(self):
        for text in ("Email jane@example.org now.", "Call 555-123-4567.", "SSN " + "-".join(["123", "45", "6789"]) + " here.",
                     "Account 123456789012.", "Lives at 42 Maple Street apt 3."):
            r, out = self.apply(text + " Jane Roe.", "Jane Roe => T1\n")
            self.assertEqual(r.returncode, 1, text)
            self.assertFalse(os.path.exists(out), text)
        r, out = self.apply("Call 555-123-4567. Jane Roe.", "Jane Roe => T1\n", "--accept-residual")
        self.assertEqual(r.returncode, 0)

    def test_confirm_status_cycle(self):
        p = self.f("x.redacted.txt", "hello")
        self.assertEqual(H.py("redact.py", "status", p).returncode, 1)
        self.assertEqual(H.py("redact.py", "confirm", p, "--by", "Me", "--yes").returncode, 0)
        self.assertEqual(H.py("redact.py", "status", p).returncode, 0)
        with open(p, "a") as fh:
            fh.write("x")
        self.assertEqual(H.py("redact.py", "status", p).returncode, 1)

    def test_confirm_refuses_without_tty(self):
        p = self.f("x.redacted.txt", "hello")
        r = H.py("redact.py", "confirm", p, input_text="yes\n")
        self.assertNotEqual(r.returncode, 0)
        self.assertFalse(os.path.exists(p + ".confirmed"))


if __name__ == "__main__":
    unittest.main()
