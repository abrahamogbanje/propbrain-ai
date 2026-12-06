"""Hook tests: real temporary git repos, a fake GitHub API server, and a real push to a bare repo."""
import http.server
import os
import shutil
import subprocess
import tempfile
import threading
import unittest

import helpers as H

LIB = os.path.join(H.ROOT, ".githooks", "lib.sh")
SKIP = not shutil.which("git") or not shutil.which("bash") or not shutil.which("curl")


class FakeGitHub:
    def __init__(self, status):
        outer = self
        self.status = status
        self.paths = []

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                outer.paths.append(self.path)
                self.send_response(outer.status)
                self.end_headers()
                self.wfile.write(b"{}")

            def log_message(self, *a):
                pass

        self.srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.srv.server_address[1]}"
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()

    def close(self):
        self.srv.shutdown()
        self.srv.server_close()


def probe(url, api, extra_env=None, cwd=None):
    env = {"PROPBRAIN_NO_GH": "1", "PROPBRAIN_API_BASE": api}
    env.update(extra_env or {})
    return H.run(["bash", "-c", f'. "{LIB}"; pb_check_private "$1"', "x", url], env=env, cwd=cwd or tempfile.gettempdir())


@unittest.skipIf(SKIP, "needs git, bash and curl")
class PrivacyProbeTests(unittest.TestCase):
    def check(self, status, expect_ok, url="https://github.com/me/propbrain-ai.git"):
        srv = FakeGitHub(status)
        try:
            r = probe(url, srv.url)
        finally:
            srv.close()
        self.assertEqual(r.returncode == 0, expect_ok, f"{status}: {r.stderr}")
        return r, srv

    def test_200_public_blocks(self):
        r, srv = self.check(200, False)
        self.assertIn("PUBLIC", r.stderr)
        self.assertEqual(srv.paths, ["/repos/me/propbrain-ai"])

    def test_404_private_ok(self):
        self.check(404, True)

    def test_other_codes_fail_closed(self):
        for code in (500, 403, 429, 301):
            r, _ = self.check(code, False)
            self.assertIn("could not verify", r.stderr)

    def test_unreachable_fails_closed(self):
        r = probe("https://github.com/me/x", "http://127.0.0.1:1")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("could not verify", r.stderr)

    def test_url_formats(self):
        for url in ("https://github.com/me/propbrain-ai", "git@github.com:me/propbrain-ai.git", "ssh://git@github.com/me/propbrain-ai.git", "https://github.com/me/propbrain-ai/"):
            _, srv = self.check(404, True, url)
            self.assertEqual(srv.paths, ["/repos/me/propbrain-ai"], url)

    def test_non_github_blocked_unless_confirmed(self):
        srv = FakeGitHub(404)
        try:
            for url in ("https://gitlab.com/me/x.git", "/some/local/path", "https://github.com/onlyowner", "https://github.com/a/b/c"):
                self.assertNotEqual(probe(url, srv.url).returncode, 0, url)
            self.assertEqual(srv.paths, [])
            with tempfile.TemporaryDirectory() as t:
                subprocess.run(["git", "init", "-q", t], check=True)
                subprocess.run(["git", "-C", t, "config", "propbrain.privateConfirmed", "https://gitlab.com/me/x.git"], check=True)
                self.assertEqual(probe("https://gitlab.com/me/x.git", srv.url, cwd=t).returncode, 0)
        finally:
            srv.close()

    def test_allow_public_override(self):
        srv = FakeGitHub(200)
        try:
            with tempfile.TemporaryDirectory() as t:
                subprocess.run(["git", "init", "-q", t], check=True)
                subprocess.run(["git", "-C", t, "config", "propbrain.allowPublic", "true"], check=True)
                self.assertEqual(probe("https://github.com/me/x", srv.url, cwd=t).returncode, 0)
        finally:
            srv.close()


@unittest.skipIf(SKIP, "needs git, bash and curl")
class HookRepoTests(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.t, True)
        self.repo = os.path.join(self.t, "repo")
        os.makedirs(self.repo)
        shutil.copytree(os.path.join(H.ROOT, ".githooks"), os.path.join(self.repo, ".githooks"))
        self.g("init", "-q")
        for k, v in (("user.email", "t@example.org"), ("user.name", "T"), ("core.hooksPath", ".githooks"), ("commit.gpgsign", "false")):
            self.g("config", k, v)
        for f in os.listdir(os.path.join(self.repo, ".githooks")):
            os.chmod(os.path.join(self.repo, ".githooks", f), 0o755)

    def g(self, *a, env=None):
        return H.run(["git", *a], cwd=self.repo, env=env)

    def write(self, rel, text="hello\n"):
        p = os.path.join(self.repo, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            f.write(text)

    def commit(self, rel, text="hello\n", *flags):
        self.write(rel, text)
        self.g("add", "-f", rel)
        return self.g("commit", "-q", "-m", "t", *flags)

    def test_allows_normal_files(self):
        self.assertEqual(self.commit("README.md", "# hi\n").returncode, 0)
        self.assertEqual(self.commit("scripts/tool.py", "print(1)\n").returncode, 0)

    def test_blocks_customer_and_document_files(self):
        for rel in ("Customer_Reports/a/report.docx", "x.customer.json", "john.lease.txt", "n.redacted.txt", "n.redactions.txt",
                    "lease.pdf", "scan.PNG", "Report.DOCX", "data.csv", "notes/out.json", "cal.ics", "lease.redacted.txt.confirmed",
                    "orders/o1.txt", "uploads/x.txt", "photo.jpeg"):
            r = self.commit(rel)
            self.assertNotEqual(r.returncode, 0, rel)
            self.assertIn("BLOCKED", r.stdout + r.stderr, rel)
            self.g("reset", "-q")

    def test_allow_list_files_pass(self):
        for rel in ("Sample_Leases/fictional_lease.pdf", "Sample_Leases/gold_output.json", "Extraction/blank_output.json", "Report_Template/sample_report.docx"):
            self.assertEqual(self.commit(rel).returncode, 0, rel)

    def test_blocks_secrets_and_ssn(self):
        key = "sk-" + "a1B2c3D4" * 4
        ssn = "-".join(["123", "45", "6789"])
        for text in (f"KEY={key}\n", f"tenant ssn {ssn}\n", "-----BEGIN " + "RSA PRIVATE KEY-----\n", "t=" + "ghp_" + "A" * 36 + "\n"):
            r = self.commit("notes.md", text)
            self.assertNotEqual(r.returncode, 0, text)
            self.g("reset", "-q")

    def test_blocks_lease_page_markers_but_not_inline_mentions(self):
        r = self.commit("notes.md", "[[PAGE 1]]\nSome lease words here\n")
        self.assertNotEqual(r.returncode, 0)
        self.g("reset", "-q")
        self.assertEqual(self.commit("notes.md", "Use [[PAGE n]] markers in the text.\n").returncode, 0)
        self.assertEqual(self.commit("Sample_Leases/fictional_lease.txt", "[[PAGE 1]]\nfictional\n").returncode, 0)

    def test_email_is_warning_only(self):
        r = self.commit("notes.md", "contact me@" + "mail.test-domain.io\n")
        self.assertEqual(r.returncode, 0)
        self.assertIn("WARNING", r.stdout + r.stderr)

    def test_pre_push_catches_no_verify_commit_and_checks_privacy(self):
        bare = os.path.join(self.t, "remote.git")
        subprocess.run(["git", "init", "-q", "--bare", bare], check=True)
        self.g("remote", "add", "origin", bare)
        self.assertEqual(self.commit("README.md", "# x\n").returncode, 0)
        # non-GitHub remote: blocked until the user confirms it is private
        r = self.g("push", "-q", "origin", "HEAD:main")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("cannot verify", r.stdout + r.stderr)
        self.g("config", "propbrain.privateConfirmed", bare)
        self.assertEqual(self.g("push", "-q", "origin", "HEAD:main").returncode, 0)
        # a customer file committed with --no-verify must still be stopped at push time
        self.assertEqual(self.commit("Customer_Reports/c1/report.docx", "secret", "--no-verify").returncode, 0)
        r = self.g("push", "-q", "origin", "HEAD:main")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("BLOCKED", r.stdout + r.stderr)
        out = subprocess.run(["git", "-C", bare, "log", "--oneline", "main"], capture_output=True, text=True).stdout
        self.assertEqual(len(out.strip().splitlines()), 1)

    def test_pre_push_new_branch_checks_all_commits(self):
        bare = os.path.join(self.t, "remote.git")
        subprocess.run(["git", "init", "-q", "--bare", bare], check=True)
        self.g("remote", "add", "origin", bare)
        self.g("config", "propbrain.privateConfirmed", bare)
        self.commit("lease.pdf", "x", "--no-verify")
        r = self.g("push", "-q", "origin", "HEAD:feature")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("lease.pdf", r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
