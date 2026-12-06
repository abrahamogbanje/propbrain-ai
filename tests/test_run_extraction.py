import contextlib
import copy
import io
import json
import os
import tempfile
import unittest
import urllib.error
from email.message import Message
from unittest import mock

import helpers as H
import redact as R
import run_extraction as X

def write(path, text, mode="w"):
    with open(path, mode, encoding="utf-8") as f:
        f.write(text)


def confirm(path, **extra):
    write(R.sidecar(path), json.dumps({"sha256": R.sha256_of(path), **extra}))


CFG = ("https://llm.example/v1", "test-key-123", "test-model")


def reply(text, tokens=100):
    """A fake HTTP response as urlopen returns it."""
    body = json.dumps({"choices": [{"message": {"content": text}}], "usage": {"total_tokens": tokens}}).encode()

    class Resp(io.BytesIO):
        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

    return Resp(body)


def http_error(code, retry_after=None):
    hdrs = Message()
    if retry_after:
        hdrs["Retry-After"] = retry_after
    return urllib.error.HTTPError("https://llm.example/v1/chat/completions", code, "err", hdrs, io.BytesIO(b"{}"))


class FakeOpener:
    """Returns or raises each queued item in turn, like urlopen would."""

    def __init__(self, *items):
        self.items, self.calls = list(items), 0

    def __call__(self, req, timeout=None):
        self.calls += 1
        item = self.items.pop(0)
        if isinstance(item, Exception):
            raise item
        return item


class ParsingTests(unittest.TestCase):
    def test_plain_and_fenced_json(self):
        self.assertEqual(X.extract_json('{"a": 1}'), {"a": 1})
        self.assertEqual(X.extract_json('```json\n{"a": 1}\n```'), {"a": 1})
        self.assertEqual(X.extract_json('Here you go:\n{"a": 1}\nThanks'), {"a": 1})

    def test_garbage_is_rejected(self):
        for bad in ("no json here", "", "{not valid}"):
            with self.assertRaises(ValueError):
                X.extract_json(bad)

    def test_messages_fill_every_placeholder(self):
        msgs = X.build_messages("LEASE BODY", state="Texas", today="2026-01-15", source="scanned", pages=4)
        self.assertEqual([m["role"] for m in msgs], ["system", "user"])
        self.assertNotIn("{{", msgs[1]["content"])
        for piece in ("LEASE BODY", "Texas", "2026-01-15", "scanned"):
            self.assertIn(piece, msgs[1]["content"])
        self.assertIn("lease abstraction assistant", msgs[0]["content"])


class RunOnceTests(unittest.TestCase):
    def setUp(self):
        self.lease = H.lease_text()
        self.msgs = X.build_messages(self.lease)

    def run_with(self, *replies, retries=1):
        with mock.patch.object(X, "post_chat", side_effect=[(r, {"total_tokens": 10}) for r in replies]) as m:
            result = X.run_once(self.msgs, self.lease, CFG, retries=retries)
        return result, m

    def test_valid_reply_passes_first_time(self):
        r, m = self.run_with(json.dumps(H.gold()))
        self.assertTrue(r["ok"])
        self.assertEqual((r["attempts"], m.call_count, r["tokens"]), (1, 1, 10))

    def test_invalid_json_triggers_one_retry_with_the_problem_listed(self):
        r, m = self.run_with("sorry, no JSON", json.dumps(H.gold()))
        self.assertTrue(r["ok"])
        self.assertEqual(r["attempts"], 2)
        second_messages = m.call_args_list[1][0][3]
        self.assertEqual(second_messages[-2], {"role": "assistant", "content": "sorry, no JSON"})
        self.assertIn("not valid JSON", second_messages[-1]["content"])

    def test_gives_up_after_one_retry(self):
        r, m = self.run_with("bad", "still bad")
        self.assertFalse(r["ok"])
        self.assertEqual((r["attempts"], m.call_count), (2, 2))
        self.assertTrue(r["problems"])

    def test_invented_quote_is_caught(self):
        bad = H.gold()
        bad["money_terms"][0]["source"]["quote"] = "the tenant shall pay one million dollars each month always"
        r, _ = self.run_with(json.dumps(bad), json.dumps(bad))
        self.assertFalse(r["ok"])
        self.assertTrue(any("quote" in p.lower() or "text" in p.lower() for p in r["problems"]))

    def test_original_messages_are_not_modified_by_the_retry(self):
        before = copy.deepcopy(self.msgs)
        self.run_with("bad", json.dumps(H.gold()))
        self.assertEqual(self.msgs, before)


class HttpTests(unittest.TestCase):
    def call(self, opener, sleeps):
        return X.post_chat(CFG[0], CFG[1], CFG[2], [{"role": "user", "content": "hi"}],
                           sleep=sleeps.append, opener=opener)

    def test_rate_limit_backs_off_then_succeeds(self):
        sleeps = []
        opener = FakeOpener(http_error(429), http_error(429), reply("ok"))
        text, usage = self.call(opener, sleeps)
        self.assertEqual((text, opener.calls, sleeps), ("ok", 3, [2, 4]))

    def test_retry_after_header_is_honoured(self):
        sleeps = []
        self.call(FakeOpener(http_error(429, "7"), reply("ok")), sleeps)
        self.assertEqual(sleeps, [7])

    def test_bad_key_is_not_retried_and_never_echoed(self):
        sleeps = []
        opener = FakeOpener(http_error(401))
        with self.assertRaises(X.ApiError) as cm:
            self.call(opener, sleeps)
        self.assertEqual((opener.calls, sleeps), (1, []))
        self.assertNotIn(CFG[1], str(cm.exception))

    def test_gives_up_after_repeated_server_errors(self):
        sleeps = []
        opener = FakeOpener(*[http_error(503) for _ in range(4)])
        with self.assertRaises(X.ApiError):
            self.call(opener, sleeps)
        self.assertEqual(opener.calls, 4)

    def test_unexpected_reply_shape(self):
        class Bad(io.BytesIO):
            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

        with self.assertRaises(X.ApiError):
            self.call(FakeOpener(Bad(b'{"nope": 1}')), [])


class SafetyTests(unittest.TestCase):
    def test_sample_lease_is_allowed(self):
        X.check_input_allowed(H.LEASE)

    def test_unconfirmed_file_outside_samples_is_refused(self):
        with tempfile.TemporaryDirectory(dir=H.ROOT) as d:
            p = os.path.join(d, "x.redacted.txt")
            write(p, "text")
            with self.assertRaises(SystemExit) as cm:
                X.check_input_allowed(p)
            self.assertIn("REFUSED", str(cm.exception))

    def test_confirmed_redacted_file_is_allowed(self):
        with tempfile.TemporaryDirectory(dir=H.ROOT) as d:
            p = os.path.join(d, "x.redacted.txt")
            write(p, "text")
            confirm(p, confirmed_by="tester", confirmed_at="now")
            X.check_input_allowed(p)

    def test_edit_after_confirmation_is_refused(self):
        with tempfile.TemporaryDirectory(dir=H.ROOT) as d:
            p = os.path.join(d, "x.redacted.txt")
            write(p, "text")
            confirm(p, confirmed_by="tester")
            write(p, " changed", "a")
            with self.assertRaises(SystemExit):
                X.check_input_allowed(p)

    def test_missing_settings_are_named(self):
        with mock.patch.dict(os.environ, {}, clear=True):
            with self.assertRaises(SystemExit) as cm:
                X.read_env()
        for name in ("LLM_API_KEY", "LLM_MODEL", "LLM_BASE_URL"):
            self.assertIn(name, str(cm.exception))

    def test_dotenv_does_not_override_real_environment(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, ".env")
            write(p, "# c\nLLM_MODEL=from-file\nLLM_BASE_URL='https://x/v1'\n")
            with mock.patch.dict(os.environ, {"LLM_MODEL": "from-env"}, clear=True):
                X.load_dotenv(p)
                self.assertEqual(os.environ["LLM_MODEL"], "from-env")
                self.assertEqual(os.environ["LLM_BASE_URL"], "https://x/v1")


class EndToEndTests(unittest.TestCase):
    def test_three_runs_write_summary_and_never_the_key(self):
        env = {"LLM_API_KEY": CFG[1], "LLM_MODEL": CFG[2], "LLM_BASE_URL": CFG[0]}
        with tempfile.TemporaryDirectory() as out, mock.patch.dict(os.environ, env, clear=True), \
                mock.patch.object(X, "post_chat", side_effect=lambda *a, **k: (json.dumps(H.gold()), {"total_tokens": 5})):
            with contextlib.redirect_stdout(io.StringIO()):
                code = X.main([H.LEASE, "--runs", "3", "--out", out])
            names = sorted(os.listdir(out))
            texts = {}
            for n in names:
                with open(os.path.join(out, n), encoding="utf-8") as f:
                    texts[n] = f.read()

        # The gold file is human-reviewed, so it fails exactly the three raw-output-only checks.
        # That makes the exit code 1 and proves scoring ran and counted every check.
        self.assertEqual(code, 1)
        self.assertEqual(names, ["run1.json", "run2.json", "run3.json", "summary.md"])
        summary = texts["summary.md"]
        self.assertIn("Median latency", summary)
        self.assertIn("Valid on first attempt: 3/3", summary)
        passed, total, failures = X.score(X.DEFAULT_EXPECTED, os.path.join(H.ROOT, "Sample_Leases", "gold_output.json"))
        self.assertEqual(len(failures), 3)
        self.assertIn(f"| {passed}/{total} |", summary)
        self.assertNotIn(CFG[1], "".join(texts.values()))

    def test_api_failure_is_reported_not_crashed(self):
        env = {"LLM_API_KEY": CFG[1], "LLM_MODEL": CFG[2], "LLM_BASE_URL": CFG[0]}
        with tempfile.TemporaryDirectory() as out, mock.patch.dict(os.environ, env, clear=True), \
                mock.patch.object(X, "post_chat", side_effect=X.ApiError("API returned HTTP 401")):
            with contextlib.redirect_stdout(io.StringIO()):
                code = X.main([H.LEASE, "--runs", "2", "--out", out])
        self.assertEqual(code, 1)


if __name__ == "__main__":
    unittest.main()
