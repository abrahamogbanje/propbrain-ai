#!/usr/bin/env python3
"""Run the extraction prompt through an LLM API and measure how well it does.

Usage:
  python3 scripts/run_extraction.py Sample_Leases/fictional_lease.txt [--runs 3] [--out runs/NAME]

What it does, for each run:
  1. builds the request from Extraction/system_prompt.txt and Extraction/message_template.txt
  2. calls an OpenAI-compatible /chat/completions endpoint (standard library only)
  3. checks the reply with the same rules as check_quotes.py (structure, evidence, quotes in the text)
  4. if the reply is invalid, asks once more with the exact problems listed, then stops
  5. scores the result against the answer key with score_extraction.py --raw
  6. times every call and writes a summary table to <out>/summary.md

Settings come from the environment or a local .env file (never committed). See .env.example:
  LLM_API_KEY, LLM_MODEL, LLM_BASE_URL

Data rule (docs/data_handling.md): only redacted text goes to an AI provider. This script therefore
accepts only (a) files inside Sample_Leases/ (fictional) or (b) a redacted file that a human has
confirmed with `redact.py confirm`. It refuses anything else.

Exit code 0 only if every run produced valid JSON and passed every score check.
"""
import argparse
import json
import os
import re
import statistics
import subprocess
import sys
import time
import urllib.error
import urllib.request
from datetime import date, datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import check_quotes as C  # noqa: E402
import redact as R  # noqa: E402

SAMPLE_DIR = os.path.join(ROOT, "Sample_Leases")
DEFAULT_EXPECTED = os.path.join(SAMPLE_DIR, "expected.json")
RETRY_STATUSES = {429, 500, 502, 503, 504}


class ApiError(Exception):
    """The API call failed in a way that retrying will not fix (or retries ran out)."""


def load_dotenv(path):
    """Read KEY=VALUE lines into os.environ without overriding values already set."""
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        return
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        key, value = key.strip(), value.strip().strip('"').strip("'")
        if key and value and key not in os.environ:
            os.environ[key] = value


def read_env():
    missing = [k for k in ("LLM_API_KEY", "LLM_MODEL", "LLM_BASE_URL") if not os.environ.get(k)]
    if missing:
        sys.exit("ERROR: set " + ", ".join(missing) + " (environment or .env file; see .env.example). "
                 "Read the provider's data-use terms before choosing one.")
    return os.environ["LLM_BASE_URL"].rstrip("/"), os.environ["LLM_API_KEY"], os.environ["LLM_MODEL"]


def check_input_allowed(path):
    """Fictional sample leases are always allowed. Anything else must be a human-confirmed redaction."""
    real = os.path.realpath(path)
    if os.path.commonpath([real, os.path.realpath(SAMPLE_DIR)]) == os.path.realpath(SAMPLE_DIR):
        return
    ok, msg = R.confirmation_ok(path)
    if not ok:
        sys.exit(f"REFUSED: {msg}. Only fictional sample leases or confirmed redacted text may be sent to an AI provider.")


def build_messages(lease_text, state="not provided", today=None, source="digital PDF", pages="1"):
    with open(os.path.join(ROOT, "Extraction", "system_prompt.txt"), encoding="utf-8") as f:
        system = f.read()
    with open(os.path.join(ROOT, "Extraction", "message_template.txt"), encoding="utf-8") as f:
        user = f.read()
    fills = {
        '{{state, or "not provided"}}': state,
        "{{yyyy-mm-dd}}": today or date.today().isoformat(),
        "{{digital PDF | scanned and OCR'd | phone photos}}": source,
        "{{number}}": str(pages),
        "{{paste the redacted lease text here}}": lease_text,
    }
    for placeholder, value in fills.items():
        user = user.replace(placeholder, value)
    return [{"role": "system", "content": system}, {"role": "user", "content": user}]


def extract_json(text):
    """Pull one JSON object out of a model reply, tolerating code fences and surrounding words."""
    text = re.sub(r"^```(?:json)?\s*|\s*```$", "", text.strip(), flags=re.IGNORECASE)
    start, end = text.find("{"), text.rfind("}")
    if start == -1 or end <= start:
        raise ValueError("no JSON object found in the reply")
    return json.loads(text[start:end + 1])


def post_chat(base_url, key, model, messages, timeout=120, max_tokens=4096,
              sleep=time.sleep, opener=urllib.request.urlopen, attempts=4):
    """One chat completion. Retries rate limits and server errors with backoff. Returns (text, usage)."""
    body = json.dumps({"model": model, "messages": messages, "temperature": 0,
                       "max_tokens": max_tokens}).encode("utf-8")
    req = urllib.request.Request(base_url + "/chat/completions", data=body, method="POST", headers={
        "Content-Type": "application/json", "Authorization": f"Bearer {key}"})
    for n in range(attempts):
        try:
            with opener(req, timeout=timeout) as resp:
                payload = json.loads(resp.read().decode("utf-8"))
            return payload["choices"][0]["message"]["content"], payload.get("usage") or {}
        except urllib.error.HTTPError as e:
            if e.code in RETRY_STATUSES and n < attempts - 1:
                wait = 2 ** (n + 1)
                retry_after = e.headers.get("Retry-After") if e.headers else None
                if retry_after and retry_after.isdigit():
                    wait = min(int(retry_after), 60)
                sleep(wait)
                continue
            raise ApiError(f"API returned HTTP {e.code}") from None
        except (urllib.error.URLError, TimeoutError) as e:
            if n < attempts - 1:
                sleep(2 ** (n + 1))
                continue
            raise ApiError(f"could not reach the API: {getattr(e, 'reason', e)}") from None
        except (KeyError, IndexError, ValueError):
            raise ApiError("the API reply did not have the expected shape") from None
    raise ApiError("API retries ran out")


def run_once(messages, lease_text, cfg, retries=1, **post_kw):
    """One extraction: call, validate, and re-ask up to `retries` times with the problems listed."""
    base_url, key, model = cfg
    messages = list(messages)
    total_latency, tokens, data, problems, raw = 0.0, 0, None, [], ""
    for attempt in range(1, retries + 2):
        t0 = time.perf_counter()
        raw, usage = post_chat(base_url, key, model, messages, **post_kw)
        total_latency += time.perf_counter() - t0
        tokens += int(usage.get("total_tokens") or 0)
        try:
            data = extract_json(raw)
            problems = [f"{kind}: {msg}" for kind, msg in C.all_problems(data, lease_text)]
        except ValueError as e:
            data, problems = None, [f"not valid JSON: {e}"]
        if not problems:
            return {"ok": True, "attempts": attempt, "latency": total_latency, "tokens": tokens,
                    "data": data, "problems": [], "raw": raw}
        if attempt <= retries:
            messages += [{"role": "assistant", "content": raw},
                         {"role": "user", "content": "Your JSON failed these checks:\n- " + "\n- ".join(problems[:10]) +
                          "\nReturn the corrected JSON object only, following every rule in your instructions."}]
    return {"ok": False, "attempts": retries + 1, "latency": total_latency, "tokens": tokens,
            "data": data, "problems": problems, "raw": raw}


def score(expected_path, output_path):
    """Run score_extraction.py --raw and count its PASS/FAIL lines. Returns (passed, total, failures)."""
    proc = subprocess.run([sys.executable, os.path.join(HERE, "score_extraction.py"), expected_path, output_path, "--raw"],
                          capture_output=True, text=True)
    lines = [ln for ln in proc.stdout.splitlines() if ln.startswith(("PASS", "FAIL"))]
    failures = [ln for ln in lines if ln.startswith("FAIL")]
    return len(lines) - len(failures), len(lines), failures


def summary_markdown(model, source_name, rows):
    ok_rows = [r for r in rows if r["ok"]]
    lat = [r["latency"] for r in rows]
    pct = [100.0 * r["passed"] / r["total"] for r in rows if r["total"]]
    out = [f"# Extraction run: {datetime.now(timezone.utc):%Y-%m-%d %H:%M} UTC", "",
           f"Model: `{model}`  |  Input: `{source_name}` (fictional or confirmed-redacted text only)", "",
           "| Run | Attempts | Valid JSON | Latency (s) | Score checks passed |", "| --- | --- | --- | --- | --- |"]
    for i, r in enumerate(rows, 1):
        out.append(f"| {i} | {r['attempts']} | {'yes' if r['ok'] else 'no'} | {r['latency']:.1f} | "
                   f"{r['passed']}/{r['total']} |" if r["total"] else
                   f"| {i} | {r['attempts']} | {'yes' if r['ok'] else 'no'} | {r['latency']:.1f} | n/a |")
    out += ["", f"- Valid on first attempt: {sum(1 for r in rows if r['ok'] and r['attempts'] == 1)}/{len(rows)}",
            f"- Valid after at most one retry: {len(ok_rows)}/{len(rows)}",
            f"- Median latency per run (including any retry): {statistics.median(lat):.1f} s"]
    if pct:
        out.append(f"- Mean score-check pass rate: {statistics.mean(pct):.0f}%")
    out.append("")
    return "\n".join(out)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Run the extraction prompt through an LLM API and score it.")
    ap.add_argument("lease_text")
    ap.add_argument("--runs", type=int, default=3, help="repeat runs; the README asks for three")
    ap.add_argument("--out", help="output folder (default runs/<UTC timestamp> inside this project)")
    ap.add_argument("--expected", help="answer key; defaults to the fictional lease's when the input is in Sample_Leases/")
    ap.add_argument("--state", default="not provided")
    ap.add_argument("--today", help="yyyy-mm-dd, default today")
    ap.add_argument("--source", default="digital PDF")
    ap.add_argument("--pages", default="1")
    ap.add_argument("--timeout", type=int, default=120)
    ap.add_argument("--max-tokens", type=int, default=4096)
    args = ap.parse_args(argv)
    if args.runs < 1:
        sys.exit("ERROR: --runs must be at least 1")

    check_input_allowed(args.lease_text)
    load_dotenv(os.path.join(ROOT, ".env"))
    cfg = read_env()
    try:
        with open(args.lease_text, encoding="utf-8") as f:
            lease_text = f.read()
    except OSError as e:
        sys.exit(f"ERROR: cannot read {args.lease_text}: {e.strerror}")
    expected = args.expected or (DEFAULT_EXPECTED if os.path.realpath(args.lease_text).startswith(
        os.path.realpath(SAMPLE_DIR)) else None)

    out_dir = args.out or os.path.join(ROOT, "runs", datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S"))
    os.makedirs(out_dir, exist_ok=True)
    messages = build_messages(lease_text, args.state, args.today, args.source, args.pages)

    rows = []
    for i in range(1, args.runs + 1):
        try:
            r = run_once(messages, lease_text, cfg, timeout=args.timeout, max_tokens=args.max_tokens)
        except ApiError as e:
            print(f"run {i}: {e}")
            rows.append({"ok": False, "attempts": 1, "latency": 0.0, "tokens": 0, "passed": 0, "total": 0})
            continue
        r["passed"] = r["total"] = 0
        if r["data"] is not None:
            path = os.path.join(out_dir, f"run{i}.json")
            with open(path, "w", encoding="utf-8") as f:
                json.dump(r["data"], f, indent=2)
            if expected and r["ok"]:
                r["passed"], r["total"], fails = score(expected, path)
                for ln in fails:
                    print(f"run {i}: {ln}")
        if not r["ok"]:
            with open(os.path.join(out_dir, f"run{i}.raw.log"), "w", encoding="utf-8") as f:
                f.write(r["raw"])
            print(f"run {i}: invalid after {r['attempts']} attempts: " + "; ".join(r["problems"][:3]))
        rows.append(r)
        print(f"run {i}: attempts={r['attempts']} valid={r['ok']} latency={r['latency']:.1f}s "
              f"checks={r['passed']}/{r['total']}")

    md = summary_markdown(cfg[2], os.path.basename(args.lease_text), rows)
    with open(os.path.join(out_dir, "summary.md"), "w", encoding="utf-8") as f:
        f.write(md)
    print("\n" + md + f"\nSaved in {out_dir}")
    all_good = all(r["ok"] and (not r["total"] or r["passed"] == r["total"]) for r in rows)
    return 0 if all_good else 1


if __name__ == "__main__":
    sys.exit(main())
