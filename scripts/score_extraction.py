#!/usr/bin/env python3
"""Score a model's JSON against the fictional lease's answer key.

Usage: python3 scripts/score_extraction.py Sample_Leases/expected.json output.json [--raw]

--raw adds checks that apply to unedited model output: evidence rules, human fields left empty and
state topics left unverified. Do not use --raw on a human-reviewed file.
Exit code 1 if any check fails. Run your prompt several times: a good prompt passes every time.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lease_schema as L  # noqa: E402

args = [a for a in sys.argv[1:] if not a.startswith("--")]
raw = "--raw" in sys.argv
if len(args) != 2:
    sys.exit("Usage: score_extraction.py expected.json output.json [--raw]")

exp = L.load_json(args[0])
cand = L.load_json(args[1])

fails = 0


def check(name, ok, detail=""):
    global fails
    print(("PASS  " if ok else "FAIL  ") + name + ("" if ok else f"  ({detail})" if detail else ""))
    if not ok:
        fails += 1


_struct = L.validate(cand)
check("JSON structure is valid", not _struct, "; ".join(_struct[:3]))
if _struct:
    print(f"\n{fails} check(s) failed.")
    sys.exit(1)
if raw:
    _ev = L.evidence_problems(cand)
    check("evidence rules (quotes, amounts, dates)", not _ev, "; ".join(_ev[:3]))

doc = cand.get("document") or {}
for k, v in exp.get("dates", {}).items():
    check(f"document.{k} = {v}", doc.get(k) == v, f"got {doc.get(k)}")

for m in exp.get("money", []):
    ok = any(m["keyword"].lower() in (it.get("item") or "").lower() and it.get("amount_usd") == m["amount"]
             for it in cand.get("money_terms", []))
    check(f"money: {m['keyword']} = {m['amount']}", ok, "no matching item")

for c in exp.get("calculated_dates", []):
    ok = any(kd.get("date") == c["date"] and kd.get("status") in c["allowed_status"] for kd in cand.get("key_dates", []))
    check(f"date: {c['name']} = {c['date']}", ok, "no matching date with an allowed status")

for fl in exp.get("must_flag", []):
    ok = any(x.get("type") in fl["types"] and any(k in (x.get("description") or "").lower() for k in fl["keywords"])
             for x in cand.get("flags", []))
    check(f"flag: {fl['name']}", ok, f"need a {'/'.join(fl['types'])} flag mentioning one of {fl['keywords']}")

for kw in exp.get("must_not_invent", []):
    bad = [it for it in cand.get("money_terms", []) if kw in (it.get("item") or "").lower() and it.get("amount_usd") is not None]
    check(f"no invented amount for '{kw}'", not bad, f"invented: {[(b.get('item'), b.get('amount_usd')) for b in bad]}")

if raw:
    hr = doc.get("human_review") or {}
    check("human_review fields left empty", not any(hr.get(k) for k in ("completed_by", "date", "scope")))
    check("state topics left unverified", all(t.get("human_verified") is False and not t.get("source_url") for t in cand.get("state_law_topics", [])))
    check("no reviewer notes written by the model", not any(
        it.get("reviewer_note") for s in ("key_dates", "money_terms", "landlord_tasks", "flags") for it in cand.get(s, [])))

print(f"\n{fails} check(s) failed.")
sys.exit(1 if fails else 0)
