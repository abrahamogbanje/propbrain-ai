#!/usr/bin/env bash
# PropBrain v2.1 upgrade: applies the P0-P2 improvements to a repository created by setup_propbrain_v2.sh.
# Run from the repository root:   bash upgrade_to_v2_1.sh [--no-hooks] [--skip-test]
#  - replaces tool files (scripts/, .githooks/, tests/); the old copies are saved in .upgrade_backup/<time>/
#  - never overwrites your docs: new docs are written only if missing; workflow docs get an appended v2.1 section
#  - enables the git hooks (core.hooksPath) and runs the privacy check and the selftest
# Safe to run twice.
set -euo pipefail

NO_HOOKS=0; SKIP_TEST=0
for a in "$@"; do
  case "$a" in
    --no-hooks) NO_HOOKS=1 ;;
    --skip-test) SKIP_TEST=1 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Unknown option: $a"; exit 2 ;;
  esac
done

if [[ ! -f scripts/check_quotes.py || ! -d Sample_Leases || ! -f .gitignore ]]; then
  echo "Run this from the root of your propbrain repository (the folder containing scripts/ and Sample_Leases/)."; exit 1
fi
TS="$(date +%Y%m%d-%H%M%S)"
BK=".upgrade_backup/$TS"
changed=0; kept=0

put_tool() {   # put_tool PATH MODE  (content on stdin)
  local p="$1" mode="$2" tmp
  tmp="$(mktemp)"; cat > "$tmp"
  mkdir -p "$(dirname "$p")"
  if [[ -f "$p" ]] && cmp -s "$tmp" "$p"; then rm -f "$tmp"; chmod "$mode" "$p"; return; fi
  if [[ -f "$p" ]]; then mkdir -p "$BK/$(dirname "$p")"; cp -p "$p" "$BK/$p"; echo "  updated  $p (old copy in $BK/)"; else echo "  added    $p"; fi
  mv "$tmp" "$p"; chmod "$mode" "$p"; changed=$((changed+1))
}
put_new() {    # put_new PATH  (content on stdin) - never overwrites
  local p="$1" tmp
  tmp="$(mktemp)"; cat > "$tmp"
  if [[ -e "$p" ]]; then rm -f "$tmp"; echo "  kept     $p (already exists)"; kept=$((kept+1)); return; fi
  mkdir -p "$(dirname "$p")"; mv "$tmp" "$p"; echo "  added    $p"; changed=$((changed+1))
}
append_once() { # append_once PATH  (block on stdin; the block's first <!-- marker --> line makes it idempotent)
  local p="$1" tmp
  tmp="$(mktemp)"; cat > "$tmp"
  if [[ ! -f "$p" ]]; then mkdir -p "$(dirname "$p")"; cp "$tmp" "$p"; rm -f "$tmp"; echo "  added    $p"; changed=$((changed+1)); return; fi
  if grep -q 'propbrain-v2.1' "$p" 2>/dev/null && [[ "$p" != *.csv ]]; then rm -f "$tmp"; echo "  kept     $p (v2.1 section already there)"; kept=$((kept+1)); return; fi
  if [[ "$p" == *.csv ]] && grep -q '^Redaction,Read the full redacted text' "$p"; then rm -f "$tmp"; echo "  kept     $p (rows already there)"; kept=$((kept+1)); return; fi
  mkdir -p "$BK/$(dirname "$p")"; cp -p "$p" "$BK/$p"
  [[ -n "$(tail -c1 "$p")" ]] && echo >> "$p"
  cat "$tmp" >> "$p"; rm -f "$tmp"; echo "  extended $p"; changed=$((changed+1))
}

put_doc_if_unchanged() {  # put_doc_if_unchanged PATH OLD_SHA256 (new content on stdin): replace only an untouched v2 file
  local p="$1" old="$2" tmp cur
  tmp="$(mktemp)"; cat > "$tmp"
  if [[ ! -f "$p" ]]; then mkdir -p "$(dirname "$p")"; mv "$tmp" "$p"; echo "  added    $p"; changed=$((changed+1)); return; fi
  if cmp -s "$tmp" "$p"; then rm -f "$tmp"; return; fi
  cur="$( (sha256sum "$p" 2>/dev/null || shasum -a 256 "$p") | cut -d' ' -f1)"
  if [[ "$cur" == "$old" ]]; then
    mkdir -p "$BK/$(dirname "$p")"; cp -p "$p" "$BK/$p"; mv "$tmp" "$p"; echo "  updated  $p (old copy in $BK/)"; changed=$((changed+1))
  else
    mv "$tmp" "$p.v2.1"; echo "  NOTE     $p has your edits, so it was left alone; the filled-in version is $p.v2.1"; changed=$((changed+1))
  fi
}

echo "Tools (scripts, hooks, tests):"
put_tool 'scripts/lease_schema.py' 644 <<'PB_EOF_1'
"""Shared structure and evidence rules for the lease JSON. No third-party packages.

validate(d)          -> list of structure problems (types, enums, dates, ids)
evidence_problems(d) -> list of evidence problems (quotes missing, amounts/dates not in the quote ...)
load_json(path)      -> parsed JSON, or exits with a plain-English message (never a traceback)

These checks catch sloppy or invented output. They do NOT prove that a date or amount is
right: a human still checks every item against the lease.
"""
import json
import re
import sys
from datetime import date

STATUSES = {"stated", "calculated", "check", "not_found", "conflict"}
LEASE_TYPES = {"fixed_term", "month_to_month", "other", None}
FLAG_TYPES = {"unclear", "unusual", "missing", "conflict"}
SECTIONS = ("key_dates", "money_terms", "landlord_tasks")
MONTHS = ["january", "february", "march", "april", "may", "june", "july", "august",
          "september", "october", "november", "december"]


def load_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        sys.exit(f"ERROR: file not found: {path}")
    except json.JSONDecodeError as e:
        sys.exit(f"ERROR: {path} is not valid JSON ({e.msg} at line {e.lineno}, column {e.colno}). "
                 "If the AI reply was cut off, ask it to continue or run it again.")
    except UnicodeDecodeError:
        sys.exit(f"ERROR: {path} is not UTF-8 text")
    if not isinstance(data, dict):
        sys.exit(f"ERROR: {path}: the top level must be a JSON object")
    return data


def _iso(v):
    if not isinstance(v, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
        return False
    try:
        date.fromisoformat(v)
        return True
    except ValueError:
        return False


def _is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def _is_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def validate(d):
    p = []
    if not isinstance(d, dict):
        return ["top level is not an object"]
    doc = d.get("document")
    if not isinstance(doc, dict):
        p.append("document: missing or not an object")
        doc = {}
    else:
        pr = doc.get("pages_received")
        if not _is_int(pr) or pr < 1:
            p.append("document.pages_received must be a whole number of at least 1")
        if doc.get("lease_type") not in LEASE_TYPES:
            p.append(f"document.lease_type '{doc.get('lease_type')}' is not one of fixed_term, month_to_month, other, null")
        for k in ("start_date", "end_date"):
            if doc.get(k) is not None and not _iso(doc[k]):
                p.append(f"document.{k} '{doc[k]}' is not a real YYYY-MM-DD date")
        si = doc.get("scan_issues", [])
        if not isinstance(si, list):
            p.append("document.scan_issues must be a list")
        else:
            for i, s in enumerate(si):
                if not isinstance(s, dict) or not _is_int(s.get("page")):
                    p.append(f"document.scan_issues[{i}] needs a whole-number page")
    for sec in SECTIONS + ("flags", "state_law_topics"):
        if sec in d and not isinstance(d[sec], list):
            p.append(f"{sec} must be a list")
        elif sec not in d:
            p.append(f"{sec}: missing (use an empty list [] if there is nothing)")
    if "reviewer_questions" in d and not isinstance(d["reviewer_questions"], list):
        p.append("reviewer_questions must be a list")
    for sec in SECTIONS:
        seen = set()
        for i, it in enumerate(d.get(sec) or []):
            where = f"{sec}[{i}]"
            if not isinstance(it, dict):
                p.append(f"{where} is not an object")
                continue
            iid = it.get("id")
            if not isinstance(iid, str) or not iid:
                p.append(f"{where}: id missing")
            elif iid in seen:
                p.append(f"{where}: duplicate id '{iid}'")
            else:
                seen.add(iid)
            if it.get("status") not in STATUSES:
                p.append(f"{where} ({iid}): status '{it.get('status')}' is not one of {sorted(STATUSES)}")
            s = it.get("source")
            if s is not None and not isinstance(s, dict):
                p.append(f"{where} ({iid}): source must be an object or null")
            elif isinstance(s, dict) and s.get("page") is not None and not _is_int(s.get("page")):
                p.append(f"{where} ({iid}): source.page must be a whole number")
            if sec == "key_dates":
                if it.get("date") is not None and not _iso(it["date"]):
                    p.append(f"{where} ({iid}): date '{it.get('date')}' is not a real YYYY-MM-DD date")
                cal = it.get("calendar")
                if cal is not None and not isinstance(cal, dict):
                    p.append(f"{where} ({iid}): calendar must be an object")
                elif isinstance(cal, dict):
                    r = cal.get("reminder_days_before")
                    if r is not None and (not _is_int(r) or r < 0):
                        p.append(f"{where} ({iid}): calendar.reminder_days_before must be a whole number or null")
            if sec == "money_terms":
                a = it.get("amount_usd")
                if a is not None and (not _is_num(a) or a < 0):
                    p.append(f"{where} ({iid}): amount_usd must be a non-negative number or null (not text like \"$1,500\")")
    for i, fl in enumerate(d.get("flags") or []):
        if not isinstance(fl, dict):
            p.append(f"flags[{i}] is not an object")
        elif fl.get("type") not in FLAG_TYPES:
            p.append(f"flags[{i}]: type '{fl.get('type')}' is not one of {sorted(FLAG_TYPES)}")
    for i, t in enumerate(d.get("state_law_topics") or []):
        if not isinstance(t, dict) or not t.get("topic"):
            p.append(f"state_law_topics[{i}]: needs a topic")
    return p


# ---------- evidence ----------
def _words(s):
    return len(re.findall(r"\S+", s or ""))


def _norm(s):
    return re.sub(r"\s+", " ", (s or "").replace("’", "'").replace("“", '"').replace("”", '"')).lower()


def money_in_text(amount, text):
    if amount is None:
        return True
    t = text.replace(" ", "")
    forms = set()
    if float(amount).is_integer():
        n = int(amount)
        forms |= {f"{n:,}", str(n), f"{n:,}.00", f"{n}.00"}
    else:
        forms |= {f"{amount:,.2f}", f"{amount:.2f}"}
    return any(re.search(r"(?<![\d,.])" + re.escape(f) + r"(?![\d]|,\d)", t) for f in forms)


def date_in_text(iso, text):
    y, m, dd = (int(x) for x in iso.split("-"))
    t = _norm(text)
    if iso in t:
        return True
    mon = MONTHS[m - 1]
    mon_re = f"(?:{mon}|{mon[:3]}\\.?)"
    day_re = f"0?{dd}(?:st|nd|rd|th)?"
    yr = f"(?:{y}|{y % 100:02d})"
    pats = [
        rf"\b{mon_re}\s+{day_re}\s*,?\s*{y}\b",
        rf"\b{day_re}\s+(?:of\s+)?{mon_re}\s*,?\s*{y}\b",
        rf"\b0?{m}[/.-]0?{dd}[/.-]{yr}\b",
    ]
    return any(re.search(p, t) for p in pats)


def evidence_problems(d):
    p = []
    doc = d.get("document") or {}
    received = doc.get("pages_received")
    scan_pages = {s.get("page") for s in (doc.get("scan_issues") or []) if isinstance(s, dict)}

    def check_source(where, it, need_quote):
        s = it.get("source") or {}
        q, page = s.get("quote"), s.get("page")
        if need_quote and (not q or page is None):
            p.append(f"{where}: needs source.page and source.quote")
            return None
        if q:
            n = _words(q)
            if n < 3:
                p.append(f"{where}: quote is too short ({n} words); copy a full phrase")
            elif n > 25:
                p.append(f"{where}: quote is too long ({n} words); keep it to the key sentence (max 25)")
            if _is_int(page) and _is_int(received) and not 1 <= page <= received:
                p.append(f"{where}: cites page {page} but only {received} page(s) were received")
        return q

    for sec in SECTIONS:
        for it in d.get(sec) or []:
            if not isinstance(it, dict):
                continue
            where = f"{sec} '{it.get('id')}'"
            st = it.get("status")
            q = check_source(where, it, st in ("stated", "calculated", "conflict"))
            if st == "not_found":
                if it.get("date") is not None or it.get("amount_usd") is not None:
                    p.append(f"{where}: status not_found but a value is filled in")
            if sec == "money_terms" and q and st in ("stated", "conflict") and not money_in_text(it.get("amount_usd"), q):
                p.append(f"{where}: amount {it.get('amount_usd')} does not appear in the quote")
            if sec == "key_dates":
                if q and st in ("stated", "conflict") and it.get("date") and not date_in_text(it["date"], q):
                    p.append(f"{where}: date {it['date']} does not appear in the quote")
                if st == "calculated" and not it.get("calculation"):
                    p.append(f"{where}: calculated date needs a 'calculation' explaining how it was worked out")
                cal = it.get("calendar") or {}
                if cal.get("include") and not it.get("date"):
                    p.append(f"{where}: calendar.include is true but there is no date")
            if st == "conflict" and not any(f.get("type") == "conflict" for f in d.get("flags") or [] if isinstance(f, dict)):
                p.append(f"{where}: status conflict but there is no flag of type 'conflict'")
    for i, fl in enumerate(d.get("flags") or []):
        if not isinstance(fl, dict):
            continue
        if fl.get("type") in ("unclear", "unusual", "conflict"):
            s = fl.get("source") or {}
            if not s.get("quote") and s.get("page") not in scan_pages:
                p.append(f"flags[{i}] ({fl.get('type')}): needs a source quote (or cite a page listed in scan_issues)")
            else:
                check_source(f"flags[{i}]", fl, False)
    return p
PB_EOF_1
put_tool 'scripts/check_quotes.py' 755 <<'PB_EOF_2'
#!/usr/bin/env python3
"""Check the model's JSON against the lease text: structure, evidence rules, and every quote.

Usage: python3 scripts/check_quotes.py lease.txt lease.json

The lease text must contain [[PAGE n]] markers (scripts/pdf_to_text.py adds them). Problem types:
  STRUCTURE         the JSON is malformed or incomplete (wrong types, bad dates, bad status ...)
  EVIDENCE          an item lacks a proper quote, or its date/amount is not in its quote
  QUOTE NOT FOUND   the quote appears nowhere in the lease text (invented or reworded)
  WRONG PAGE        the quote exists, but not on the page cited
  PAGE COUNT        pages_received disagrees with the text
Matching ignores case, spacing and curly quotes. It does NOT prove a date or amount is right:
you still check every item by hand. Exit code 1 if any problem is found.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lease_schema as L  # noqa: E402


def norm(s):
    s = s.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"')
    return re.sub(r"\s+", " ", s).strip().lower()


def split_pages(raw):
    parts = re.split(r"\[\[PAGE (\d+)\]\]", raw)
    return {int(parts[i]): norm(parts[i + 1]) for i in range(1, len(parts) - 1, 2)}


def text_problems(data, raw):
    """Quote-vs-text problems only: list of (category, message)."""
    out = []
    pages = split_pages(raw)
    whole = norm(re.sub(r"\[\[PAGE \d+\]\]", " ", raw))
    if not pages:
        out.append(("WARNING", "no [[PAGE n]] markers in the text; page numbers cannot be checked"))
    received = (data.get("document") or {}).get("pages_received")
    if pages and isinstance(received, int) and received != len(pages):
        out.append(("PAGE COUNT", f"JSON says pages_received={received} but the text has {len(pages)} page marker(s)"))

    def walk(node, path=""):
        if isinstance(node, dict):
            q = node.get("quote")
            if isinstance(q, str) and q:
                nq, page = norm(q), node.get("page")
                if nq not in whole:
                    out.append(("QUOTE NOT FOUND", f"{path} -> {q}"))
                elif pages and isinstance(page, int) and nq not in pages.get(page, ""):
                    out.append(("WRONG PAGE", f"{path} cites page {page}, but the quote is elsewhere -> {q}"))
            for k, v in node.items():
                walk(v, f"{path}/{k}")
        elif isinstance(node, list):
            for i, v in enumerate(node):
                walk(v, f"{path}[{i}]")

    walk(data)
    return out


def all_problems(data, raw):
    out = [("STRUCTURE", m) for m in L.validate(data)]
    if not out:  # evidence rules assume a sane structure
        out += [("EVIDENCE", m) for m in L.evidence_problems(data)]
    out += text_problems(data, raw)
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit("Usage: check_quotes.py lease.txt lease.json")
    try:
        with open(sys.argv[1], encoding="utf-8") as f:
            raw = f.read()
    except OSError as e:
        sys.exit(f"ERROR: cannot read {sys.argv[1]}: {e.strerror}")
    data = L.load_json(sys.argv[2])
    probs = all_problems(data, raw)
    bad = [p for p in probs if p[0] != "WARNING"]
    for cat, msg in probs:
        print(f"{cat}: {msg}")
    print(f"Done. {len(bad)} problem(s).")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
PB_EOF_2
put_tool 'scripts/redact.py' 755 <<'PB_EOF_3'
#!/usr/bin/env python3
"""Replace personal details with tokens before text goes to an AI, restore them afterwards,
and record that a human checked the redacted text.

Usage:
  redact.py apply   lease.txt rules.txt -o lease.redacted.txt [--allow-unmatched] [--accept-residual] [--no-rules]
  redact.py confirm lease.redacted.txt [--by NAME] [--yes]     writes lease.redacted.txt.confirmed
  redact.py status  lease.redacted.txt                          exit 0 only if the confirmation matches the file
  redact.py restore text.txt rules.txt -o restored.txt

Rules file: one `find => TOKEN` per line (# comments allowed). Matching ignores case.

`apply` FAILS CLOSED and writes nothing when:
  - there are no rules (use --no-rules only if the lease truly has nothing personal),
  - a rule matched nothing (typo? use --allow-unmatched after checking),
  - emails, phone numbers, SSN-like numbers, long digit strings or street addresses remain
    (use --accept-residual only after reading them and deciding they are fine, e.g. the landlord's
    business line you are allowed to share).
`confirm` is the human step: you read the redacted file, then confirm. The sidecar stores the file's
sha256, so ANY later edit invalidates it. build_report.py --final requires a valid confirmation.
No tool finds every personal detail: read the redacted text yourself.
"""
import argparse
import getpass
import hashlib
import json
import re
import sys
from datetime import datetime, timezone

RESIDUAL = [
    ("email address", r"[\w.+-]+@[\w-]+\.[\w.-]+"),
    ("phone number", r"\(?\b\d{3}\)?[-.\s]\d{3}[-.\s]\d{4}\b"),
    ("SSN-like number", r"\b\d{3}-\d{2}-\d{4}\b"),
    ("long digit string", r"\b\d{8,}\b"),
    ("street address", r"\b\d{1,6}\s+(?:[A-Z][\w.]*\s+){0,3}(?:Street|St|Avenue|Ave|Road|Rd|Drive|Dr|Lane|Ln|Boulevard|Blvd|Court|Ct|Way|Place|Pl|Terrace|Circle)\b\.?"),
]


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


def sidecar(path):
    return path + ".confirmed"


def confirmation_ok(path):
    """(ok, message). Used by build_report.py."""
    try:
        with open(sidecar(path), encoding="utf-8") as f:
            c = json.load(f)
    except (OSError, ValueError):
        return False, f"no redaction confirmation for {path} (run: redact.py confirm {path})"
    if c.get("sha256") != sha256_of(path):
        return False, f"{path} changed after it was confirmed; read it again and re-confirm"
    if not c.get("confirmed_by"):
        return False, "confirmation has no name"
    return True, f"confirmed by {c['confirmed_by']} at {c.get('confirmed_at')}"


def load_rules(path):
    rules = []
    try:
        f = open(path, encoding="utf-8")
    except OSError as e:
        sys.exit(f"ERROR: cannot read rules {path}: {e.strerror}")
    with f:
        for n, line in enumerate(f, start=1):
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            if "=>" not in line:
                sys.exit(f"{path}:{n}: expected 'find => TOKEN'")
            find, token = (s.strip() for s in line.split("=>", 1))
            if not find or not token:
                sys.exit(f"{path}:{n}: empty find or token")
            rules.append((find, token))
    return rules


def residual_hits(text):
    out = []
    for label, pat in RESIDUAL:
        hits = re.findall(pat, text)
        if hits:
            out.append((label, hits))
    return out


def do_apply(text, rules, allow_unmatched, accept_residual, no_rules):
    problems = []
    if not rules and not no_rules:
        problems.append("the rules file has no rules (use --no-rules only if there is nothing personal to remove)")
    for find, token in sorted(rules, key=lambda r: -len(r[0])):
        pattern = r"(?<!\w)" + re.escape(find) + r"(?!\w)"
        text, n = re.subn(pattern, token, text, flags=re.IGNORECASE)
        print(f"  {find!r} -> {token}: {n} replacement(s)")
        if n == 0 and not allow_unmatched:
            problems.append(f"rule {find!r} matched nothing (typo? --allow-unmatched to accept)")
    res = residual_hits(text)
    for label, hits in res:
        print(f"RESIDUAL {label} ({len(hits)}): {hits[:3]}")
    if res and not accept_residual:
        problems.append("possible personal details remain (add rules, or --accept-residual after reading them)")
    return text, problems


def do_restore(text, rules):
    first = {}
    for find, token in rules:
        first.setdefault(token, find)
    for token, find in first.items():
        pattern = r"(?<![A-Za-z0-9_])" + re.escape(token) + r"(?![A-Za-z0-9_])"
        text = re.sub(pattern, lambda m, f=find: f, text)
    return text


def main(argv=None):
    ap = argparse.ArgumentParser(description="redaction tool")
    sub = ap.add_subparsers(dest="mode", required=True)
    for m in ("apply", "restore"):
        s = sub.add_parser(m)
        s.add_argument("input")
        s.add_argument("rules")
        s.add_argument("-o", "--output", required=True)
        if m == "apply":
            s.add_argument("--allow-unmatched", action="store_true")
            s.add_argument("--accept-residual", action="store_true")
            s.add_argument("--no-rules", action="store_true")
    c = sub.add_parser("confirm")
    c.add_argument("file")
    c.add_argument("--by")
    c.add_argument("--yes", action="store_true")
    st = sub.add_parser("status")
    st.add_argument("file")
    a = ap.parse_args(argv)

    if a.mode == "status":
        ok, msg = confirmation_ok(a.file)
        print(("CONFIRMED: " if ok else "NOT CONFIRMED: ") + msg)
        sys.exit(0 if ok else 1)
    if a.mode == "confirm":
        try:
            sha = sha256_of(a.file)
        except OSError as e:
            sys.exit(f"ERROR: cannot read {a.file}: {e.strerror}")
        if not a.yes:
            if not sys.stdin.isatty():
                sys.exit("ERROR: confirm needs a person at the keyboard (or --yes after you have read the file)")
            print(f"Open and read {a.file} in full.")
            if input("Does it contain NO names, contacts, addresses or ID numbers you did not mean to send? [type yes] ").strip().lower() != "yes":
                sys.exit("Not confirmed.")
        who = a.by or (input("Your name: ").strip() if sys.stdin.isatty() else "") or getpass.getuser()
        with open(sidecar(a.file), "w", encoding="utf-8") as f:
            json.dump({"file": a.file, "sha256": sha, "confirmed_by": who,
                       "confirmed_at": datetime.now(timezone.utc).isoformat(timespec="seconds")}, f, indent=2)
        print(f"Confirmed {a.file} ({sha[:12]}...) by {who}")
        return

    try:
        with open(a.input, encoding="utf-8") as f:
            text = f.read()
    except OSError as e:
        sys.exit(f"ERROR: cannot read {a.input}: {e.strerror}")
    rules = load_rules(a.rules)
    if a.mode == "apply":
        text, problems = do_apply(text, rules, a.allow_unmatched, a.accept_residual, a.no_rules)
        if problems:
            print("REDACTION FAILED, nothing written:")
            for p in problems:
                print("  -", p)
            sys.exit(1)
    else:
        text = do_restore(text, rules)
    with open(a.output, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"Wrote {a.output}" + ("  (next: read it, then: redact.py confirm " + a.output + ")" if a.mode == "apply" else ""))


if __name__ == "__main__":
    main()
PB_EOF_3
put_tool 'scripts/pdf_to_text.py' 755 <<'PB_EOF_4'
#!/usr/bin/env python3
"""Extract text from a PDF with [[PAGE n]] markers.

Usage: python3 scripts/pdf_to_text.py lease.pdf lease.txt [--allow-weak]

Exit code 2 (the text file is still written) when any page has almost no text or looks like bad
OCR/garbled extraction: scanned pages, spaced-out letters, replacement characters. Do not send such
text to the AI as if it were fine: run OCR (for example OCRmyPDF) or follow SOP/manual_fallback.md.
--allow-weak turns the failure into a warning once you have decided how to handle those pages.
"""
import re
import sys

MIN_CHARS = 40


def poor_quality(text):
    """Heuristic: True when the text looks garbled. Returns a reason or None."""
    if len(text) < MIN_CHARS:
        return None  # handled as 'little or no text'
    if "�" in text:
        return "contains unreadable replacement characters"
    toks = text.split()
    if toks and sum(1 for t in toks if len(t) == 1 and t.isalpha()) / len(toks) > 0.35:
        return "many single-letter fragments (spaced-out or broken text)"
    letters = sum(c.isalpha() for c in text)
    if letters / max(1, len(text.replace(" ", "").replace("\n", ""))) < 0.45:
        return "very few letters compared with symbols/digits"
    return None


def main(argv):
    allow = "--allow-weak" in argv
    argv = [a for a in argv if a != "--allow-weak"]
    if len(argv) != 3:
        sys.exit("Usage: pdf_to_text.py input.pdf output.txt [--allow-weak]")
    try:
        from pypdf import PdfReader
        reader = PdfReader(argv[1])
        if reader.is_encrypted:
            sys.exit("ERROR: the PDF is password-protected. Ask the customer for an unlocked copy.")
        chunks, weak, poor = [], [], []
        for i, page in enumerate(reader.pages, start=1):
            text = (page.extract_text() or "").strip()
            if len(text) < MIN_CHARS:
                weak.append(i)
            else:
                why = poor_quality(text)
                if why:
                    poor.append((i, why))
            chunks.append(f"[[PAGE {i}]]\n{text}\n")
    except SystemExit:
        raise
    except Exception as e:  # corrupt or non-PDF input
        sys.exit(f"ERROR: could not read {argv[1]} as a PDF ({type(e).__name__}). Ask the customer to re-export it.")
    with open(argv[2], "w", encoding="utf-8") as f:
        f.write("\n".join(chunks))
    print(f"Wrote {argv[2]}: {len(chunks)} page(s).")
    if weak:
        print(f"WARNING: little or no text on page(s) {', '.join(map(str, weak))}. Likely scanned: run OCR first.")
    for i, why in poor:
        print(f"WARNING: page {i} looks poorly extracted: {why}")
    if (weak or poor) and not allow:
        print("STOP: not safe to use as-is. OCR the file, or see SOP/manual_fallback.md (--allow-weak to override).")
        sys.exit(2)


if __name__ == "__main__":
    main(sys.argv)
PB_EOF_4
put_tool 'scripts/build_report.py' 755 <<'PB_EOF_5'
#!/usr/bin/env python3
"""Build the customer report (DOCX) from the checked lease JSON.

Usage: python3 scripts/build_report.py lease.json report.docx [--final] [--ref ID] [--sample]

Without --final the report carries a DRAFT banner and is for your own checking.
With --final it refuses to build until ALL of these hold:
  - the JSON passes the structure and evidence checks (scripts/lease_schema.py)
  - --lease-text FILE (the redacted text the AI saw) is given, every quote is found on its page,
    and that file has a valid human confirmation (redact.py confirm)
  - document.human_review (completed_by, date, scope) is filled in
  - reviewer_questions is empty (answer each one, then delete it)
  - every scan_issues entry has a "resolution" (what you did about that page)
  - every state_law_topics row has an https source_url, date_checked and human_verified=true (or is deleted)
  - every key date, money term and task with status "check" or "conflict" has a reviewer_note
--sample (fictional lease only) skips the lease-text and placeholder-link requirements.
If there are no state topics the state section is left out and the report says it does not cover state/local law.
Open the DOCX, check every page, then export it to PDF.
"""
import argparse
import os
import sys
from datetime import date
from urllib.parse import urlparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_quotes  # noqa: E402
import lease_schema as L  # noqa: E402
import redact  # noqa: E402

from docx import Document
from docx.shared import Inches, Pt, RGBColor

LABELS = {"stated": "Stated", "calculated": "Calculated", "check": "Check", "not_found": "Not found", "conflict": "Conflict"}
DISCLAIMER = (
    "This report is an administrative summary of the lease you supplied. It is AI-assisted and was checked by a human "
    "as described above, but it may still contain errors. It is not legal advice, does not decide whether any clause is "
    "enforceable, and does not guarantee compliance with federal, state, county or city law. Check dates and amounts "
    "against your original lease and ask a qualified attorney about legal questions."
)


def problems_for_final(d, lease_text=None, sample=False):
    p = []
    p += [f"STRUCTURE: {m}" for m in L.validate(d)]
    if p:
        return p  # later checks assume a sane structure
    p += [f"EVIDENCE: {m}" for m in L.evidence_problems(d)]
    if lease_text:
        try:
            with open(lease_text, encoding="utf-8") as f:
                raw = f.read()
        except OSError as e:
            p.append(f"cannot read --lease-text {lease_text}: {e.strerror}")
        else:
            p += [f"{c}: {m}" for c, m in check_quotes.text_problems(d, raw) if c != "WARNING"]
            ok, msg = redact.confirmation_ok(lease_text)
            if not ok:
                p.append(f"REDACTION: {msg}")
    elif not sample:
        p.append("--lease-text FILE is required for a final report (the redacted text the AI saw), so every quote can be re-checked")
    doc = d.get("document") or {}
    hr = doc.get("human_review") or {}
    for k in ("completed_by", "date", "scope"):
        if not hr.get(k):
            p.append(f"document.human_review.{k} is empty")
    for q in d.get("reviewer_questions") or []:
        p.append(f"open reviewer question: {q}")
    for s in doc.get("scan_issues") or []:
        if not s.get("resolution"):
            p.append(f"scan issue on page {s.get('page')} has no 'resolution' (say what you did: re-scanned, typed by hand, marked check ...)")
    for t in d.get("state_law_topics", []):
        name = t.get("topic")
        if not (t.get("human_verified") and t.get("source_url") and t.get("date_checked")):
            p.append(f"state topic '{name}' is not verified (fill source_url, date_checked, human_verified=true, or delete the row)")
            continue
        u = urlparse(t["source_url"])
        host = (u.hostname or "").lower()
        if u.scheme != "https" or not host:
            p.append(f"state topic '{name}': source_url must be an https link")
        elif host.split(".")[0] == "example" or host.endswith((".example", ".invalid", ".test", "example.com", "example.org")):
            if not sample:
                p.append(f"state topic '{name}': source_url is a placeholder host ({host})")
        elif not (host.endswith(".gov") or host.endswith(".us") or ".state." in host):
            print(f"  note: state topic '{name}' source is not a .gov/.us site ({host}); prefer the official statute or agency page")
    for section in ("key_dates", "money_terms", "landlord_tasks"):
        for it in d.get(section, []):
            if it.get("status") in ("check", "conflict") and not it.get("reviewer_note"):
                p.append(f"{section} '{it.get('id')}' has status '{it.get('status')}' but no reviewer_note")
    return p


def src(s):
    s = s or {}
    parts = []
    if s.get("clause"):
        parts.append(f"Cl. {s['clause']}")
    if s.get("page"):
        parts.append(f"p.{s['page']}")
    return ", ".join(parts) or "-"


def money(v):
    return "Not found" if v is None else f"${v:,.2f}".replace(".00", "")


def set_cell(cell, text, bold=False, note=None, title=None):
    cell.text = ""
    p = cell.paragraphs[0]
    if title:
        t = p.add_run(str(title))
        t.bold = True
        t.font.size = Pt(8.5)
        p = cell.add_paragraph()
    r = p.add_run(str(text))
    r.bold = bold
    r.font.size = Pt(8.5)
    if note:
        n = cell.add_paragraph().add_run(f"Note: {note}")
        n.italic = True
        n.font.size = Pt(8)


def table(doc, headers, rows, widths=None):
    t = doc.add_table(rows=1, cols=len(headers))
    t.style = "Light Grid Accent 1"
    t.autofit = False
    for i, h in enumerate(headers):
        set_cell(t.rows[0].cells[i], h, bold=True)
    for row in rows:
        cells = t.add_row().cells
        for i, v in enumerate(row):
            if isinstance(v, dict):
                set_cell(cells[i], **v)
            elif isinstance(v, tuple):
                set_cell(cells[i], v[0], note=v[1])
            else:
                set_cell(cells[i], v)
    if widths:
        for i, w in enumerate(widths):
            t.columns[i].width = Inches(w)
        for row in t.rows:
            for i, w in enumerate(widths):
                row.cells[i].width = Inches(w)
    return t


ap = argparse.ArgumentParser()
ap.add_argument("json_path")
ap.add_argument("out_path")
ap.add_argument("--final", action="store_true")
ap.add_argument("--ref", default="[REPORT-ID]")
ap.add_argument("--sample", action="store_true")
ap.add_argument("--lease-text", help="redacted lease text (with [[PAGE n]] markers) that the AI saw")
args = ap.parse_args()

d = L.load_json(args.json_path)

if args.final:
    probs = problems_for_final(d, args.lease_text, args.sample)
    if probs:
        print("Cannot build a final report yet:")
        for x in probs:
            print("  -", x)
        sys.exit(1)

doc_info = d.get("document") or {}
hr = doc_info.get("human_review") or {}
reviewed = all(hr.get(k) for k in ("completed_by", "date", "scope"))

doc = Document()
sec = doc.sections[0]
for side in ("top_margin", "bottom_margin"):
    setattr(sec, side, Pt(36))
for side in ("left_margin", "right_margin"):
    setattr(sec, side, Pt(46))
normal = doc.styles["Normal"]
normal.font.name = "Arial"
normal.font.size = Pt(9)
normal.font.color.rgb = RGBColor(45, 55, 65)

title = doc.add_heading("PropBrain Lease Report", 0)
title.runs[0].font.size = Pt(20)
title.runs[0].font.color.rgb = RGBColor(28, 55, 82)
if args.sample:
    r = doc.add_paragraph().add_run("SAMPLE - fictional lease and people. Not a real report.")
    r.bold = True
    r.font.color.rgb = RGBColor(160, 30, 30)
if not args.final and not reviewed:
    r = doc.add_paragraph().add_run("DRAFT - NOT YET REVIEWED BY A HUMAN. DO NOT SEND.")
    r.bold = True
    r.font.color.rgb = RGBColor(160, 30, 30)

term = " to ".join(x for x in (doc_info.get("start_date"), doc_info.get("end_date")) if x) or "Not found"
table(doc, ["Report", "Details"], [
    ["Reference", args.ref],
    ["Prepared on", date.today().isoformat()],
    ["Property", doc_info.get("property_label") or "-"],
    ["State supplied", doc_info.get("state_supplied") or "Not provided"],
    ["Lease term", term],
    ["Pages received", str(doc_info.get("pages_received", "-"))],
], widths=[1.6, 5.6])

doc.add_heading("Deadlines and key dates", 1)
dated = sorted([k for k in d.get("key_dates", []) if k.get("date")], key=lambda k: k["date"])
other = [k for k in d.get("key_dates", []) if not k.get("date")]
rows = []
for k in dated + other:
    when = k.get("date") or k.get("recurrence") or "Not found"
    what = k.get("what_happens") or ""
    if k.get("calculation"):
        what += f" ({k['calculation']})"
    rows.append([when, {"title": k.get("label"), "text": what, "note": k.get("reviewer_note")},
                 (k.get("who_acts") or "-").capitalize(), LABELS.get(k.get("status"), "-"), src(k.get("source"))])
table(doc, ["Date / when", "What happens", "Who acts", "Label", "Source"], rows, widths=[1.0, 3.5, 0.7, 0.9, 1.1])

doc.add_heading("Money terms", 1)
rows = []
for m in d.get("money_terms", []):
    terms = m.get("due_rule") or ""
    if m.get("basis") and m["basis"] != "flat":
        terms = f"{m['basis']}; {terms}".strip("; ")
    rows.append([m.get("item"), money(m.get("amount_usd")), (terms or "-", m.get("reviewer_note")),
                 LABELS.get(m.get("status"), "-"), src(m.get("source"))])
table(doc, ["Item", "Amount", "Terms", "Label", "Source"], rows, widths=[1.6, 0.8, 2.8, 0.9, 1.1])

doc.add_heading("Your to-do list", 1)
for t in d.get("landlord_tasks", []):
    line = f"[ ]  {t.get('task')}"
    if t.get("due_rule_or_date"):
        line += f" ({t['due_rule_or_date']})"
    line += f"  [{LABELS.get(t.get('status'), '-')}; {src(t.get('source'))}]"
    doc.add_paragraph(line)
    if t.get("reviewer_note"):
        n = doc.add_paragraph().add_run(f"      Note: {t['reviewer_note']}")
        n.italic = True
        n.font.size = Pt(8)

doc.add_heading("Flags", 1)
for fl in d.get("flags", []):
    p = doc.add_paragraph(style="List Bullet")
    p.add_run(f"{(fl.get('type') or '').capitalize()}: ").bold = True
    where = src(fl.get("source"))
    p.add_run((fl.get("description") or "") + ("" if where == "-" else f" ({where})"))

if d.get("state_law_topics"):
    doc.add_heading("State rules to check (not from your lease)", 1)
    doc.add_paragraph("These topics may be governed by your state's law rather than by the lease. Each lists the official source checked and the date. Confirm the current rule yourself.")
    rows = []
    for t in d.get("state_law_topics", []):
        if t.get("human_verified") and t.get("source_url"):
            where = f"{t['source_url']} (checked {t.get('date_checked')})"
        else:
            where = "[NOT YET CHECKED - add before sending]"
        rows.append([t.get("topic"), (t.get("reason_from_lease") or "-", t.get("reviewer_note")), where])
    table(doc, ["Topic", "Why it matters here", "Official source and date checked"], rows, widths=[1.5, 3.2, 2.5])
else:
    doc.add_heading("State and local law", 1)
    doc.add_paragraph("This report covers only what your lease says. It does not cover state or local landlord-tenant law.")

doc.add_heading("Method and limitations", 1)
issues = doc_info.get("scan_issues") or []
doc.add_paragraph(f"Pages received: {doc_info.get('pages_received', '-')}. Unreadable or low-quality pages: "
                  + ("; ".join(f"p.{i.get('page')} ({i.get('problem')})" for i in issues) if issues else "none reported") + ".")
doc.add_paragraph("Extraction was AI-assisted. Human review: "
                  + (f"{hr.get('scope')}, by {hr.get('completed_by')} on {hr.get('date')}." if reviewed else "[NOT COMPLETED]"))
doc.add_paragraph("Labels: Stated = found in the lease. Calculated = worked out from a stated term (never a statutory deadline). "
                  "Check = unclear or incomplete. Conflict = parts of the lease disagree. Not found = the lease is silent.")
note = doc.add_paragraph().add_run(DISCLAIMER)
note.italic = True
note.font.size = Pt(8)

doc.save(args.out_path)
print(f"Wrote {args.out_path}")
PB_EOF_5
put_tool 'scripts/make_ics.py' 755 <<'PB_EOF_6'
#!/usr/bin/env python3
"""Turn key_dates marked calendar.include into an .ics calendar file with reminders.

Usage: python3 scripts/make_ics.py lease.json calendar.ics

Recurring items (such as monthly rent) have no date and are skipped; add them by hand as
repeating events if the customer wants them. Items that are not "stated" or "calculated"
produce a warning, because the date they carry still needs the reviewer's note.
Import the file into a test calendar before sending it.
"""
import os
import re
import sys
import uuid
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lease_schema as L  # noqa: E402

if len(sys.argv) != 3:
    sys.exit("Usage: make_ics.py lease.json calendar.ics")

data = L.load_json(sys.argv[1])
_probs = L.validate(data)
if _probs:
    sys.exit("ERROR: the JSON has structure problems (run check_quotes.py): " + "; ".join(_probs[:3]))
label = (data.get("document") or {}).get("property_label") or "Rental"


def esc(s):
    return re.sub(r"([\\;,])", r"\\\1", str(s)).replace("\n", "\\n")


stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//PropBrain//Lease Report//EN", "CALSCALE:GREGORIAN"]
count = 0

for kd in data.get("key_dates", []):
    cal = kd.get("calendar") or {}
    if not cal.get("include") or not kd.get("date"):
        continue
    if kd.get("status") not in ("stated", "calculated"):
        print(f"WARNING: '{kd.get('label')}' has status '{kd.get('status')}'. Make sure its reviewer_note explains the date.")
    d = date.fromisoformat(kd["date"])
    src = kd.get("source") or {}
    desc = f'{kd.get("what_happens", "")} (Source: clause {src.get("clause")}, page {src.get("page")}. Status: {kd.get("status")}.)'
    if kd.get("reviewer_note"):
        desc += f' Note: {kd["reviewer_note"]}'
    lines += [
        "BEGIN:VEVENT",
        f"UID:{uuid.uuid4()}@propbrain",
        f"DTSTAMP:{stamp}",
        f"DTSTART;VALUE=DATE:{d:%Y%m%d}",
        f"DTEND;VALUE=DATE:{d + timedelta(days=1):%Y%m%d}",
        f"SUMMARY:{esc(label + ': ' + kd['label'])}",
        f"DESCRIPTION:{esc(desc)}",
    ]
    days = cal.get("reminder_days_before")
    if days:
        lines += ["BEGIN:VALARM", "ACTION:DISPLAY", f"DESCRIPTION:{esc(kd['label'])}", f"TRIGGER:-P{int(days)}D", "END:VALARM"]
    lines.append("END:VEVENT")
    count += 1

lines.append("END:VCALENDAR")
with open(sys.argv[2], "w", newline="", encoding="utf-8") as f:
    f.write("\r\n".join(lines) + "\r\n")
print(f"Wrote {sys.argv[2]} with {count} event(s).")
PB_EOF_6
put_tool 'scripts/score_extraction.py' 755 <<'PB_EOF_7'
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
PB_EOF_7
put_tool 'scripts/selftest.sh' 755 <<'PB_EOF_8'
#!/usr/bin/env bash
# Runs the whole toolchain on the fictional lease. Safe: writes only to a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
PY="${PYTHON:-python3}"
[[ -x .venv/bin/python && -z "${PYTHON:-}" ]] && PY=.venv/bin/python
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "1/9 git hooks are switched on in this clone"
if git rev-parse --git-dir >/dev/null 2>&1; then
  if [[ "$(git config --get core.hooksPath || true)" != ".githooks" ]]; then
    echo "  FAIL: hooks are not enabled here (git does not copy them on clone). Run: bash scripts/enable_hooks.sh"; exit 1
  fi
else
  echo "  skipped (not a git repository)"
fi

echo "2/9 quote and evidence check: gold output against the fictional lease"
"$PY" scripts/check_quotes.py Sample_Leases/fictional_lease.txt Sample_Leases/gold_output.json

echo "3/9 score: gold output against the answer key"
"$PY" scripts/score_extraction.py Sample_Leases/expected.json Sample_Leases/gold_output.json | tail -n 3

echo "4/9 calendar file"
"$PY" scripts/make_ics.py Sample_Leases/gold_output.json "$tmp/sample.ics"
grep -q "BEGIN:VEVENT" "$tmp/sample.ics"

echo "5/9 final report build (sample mode)"
"$PY" scripts/build_report.py Sample_Leases/gold_output.json "$tmp/sample_report.docx" --final --sample --ref SAMPLE-001
test -s "$tmp/sample_report.docx"
if "$PY" scripts/build_report.py Sample_Leases/gold_output.json "$tmp/refused.docx" --final >/dev/null 2>&1; then
  echo "  FAIL: a final report was built without --lease-text"; exit 1
fi
test ! -e "$tmp/refused.docx"

echo "6/9 redaction: apply, confirm, status, restore"
printf 'TENANT B => TENANT_1\n100 Example Street, Sample City, Example State 00000 => PROPERTY_1\n' > "$tmp/rules.txt"
"$PY" scripts/redact.py apply Sample_Leases/fictional_lease.txt "$tmp/rules.txt" -o "$tmp/lease.redacted.txt" >/dev/null
! grep -q "TENANT B" "$tmp/lease.redacted.txt"
grep -q "TENANT_1" "$tmp/lease.redacted.txt"
if "$PY" scripts/redact.py status "$tmp/lease.redacted.txt" >/dev/null; then echo "  FAIL: unconfirmed file reported as confirmed"; exit 1; fi
"$PY" scripts/redact.py confirm "$tmp/lease.redacted.txt" --by selftest --yes >/dev/null
"$PY" scripts/redact.py status "$tmp/lease.redacted.txt" >/dev/null
"$PY" scripts/redact.py restore "$tmp/lease.redacted.txt" "$tmp/rules.txt" -o "$tmp/restored.txt" >/dev/null
cmp -s "$tmp/restored.txt" Sample_Leases/fictional_lease.txt
printf 'NOBODY HERE => X\n' > "$tmp/bad_rules.txt"
if "$PY" scripts/redact.py apply Sample_Leases/fictional_lease.txt "$tmp/bad_rules.txt" -o "$tmp/should_not_exist.txt" >/dev/null; then
  echo "  FAIL: redaction accepted a rule that matched nothing"; exit 1
fi
test ! -e "$tmp/should_not_exist.txt"

echo "7/9 PDF text extraction (needs the generated PDF and pypdf)"
if [[ -f Sample_Leases/fictional_lease.pdf ]] && "$PY" -c "import pypdf" 2>/dev/null; then
  "$PY" scripts/pdf_to_text.py Sample_Leases/fictional_lease.pdf "$tmp/from_pdf.txt"
  "$PY" scripts/check_quotes.py "$tmp/from_pdf.txt" Sample_Leases/gold_output.json
else
  echo "  skipped (generate the PDF first: python3 scripts/generate_assets.py)"
fi

echo "8/9 blank skeleton is valid"
"$PY" -c "import sys; sys.path.insert(0,'scripts'); import lease_schema as L; d=L.load_json('Extraction/blank_output.json'); assert not L.validate(d), L.validate(d)"

echo "9/9 unit tests (malformed JSON, evidence rules, redaction, PDFs, hooks)"
"$PY" -W ignore -m unittest discover -s tests

echo "SELFTEST PASSED"
PB_EOF_8
put_tool 'scripts/enable_hooks.sh' 755 <<'PB_EOF_9'
#!/usr/bin/env bash
# Git hooks are NOT copied by git clone. Run this once in every clone.
set -euo pipefail
cd "$(dirname "$0")/.."
git rev-parse --git-dir >/dev/null 2>&1 || { echo "Not a git repository."; exit 1; }
chmod +x .githooks/pre-commit .githooks/pre-push scripts/*.sh
git config core.hooksPath .githooks
echo "Hooks enabled: core.hooksPath=$(git config core.hooksPath)"
PB_EOF_9
put_tool 'scripts/verify_private.sh' 755 <<'PB_EOF_10'
#!/usr/bin/env bash
# Verify that a remote is private (fail-closed). Usage: scripts/verify_private.sh [remote-name]
set -euo pipefail
cd "$(dirname "$0")/.."
. .githooks/lib.sh
remote="${1:-origin}"
url="$(git remote get-url "$remote" 2>/dev/null || true)"
if [[ -z "$url" ]]; then echo "No remote named '$remote' yet. Nothing to verify; the pre-push hook checks again before every push."; exit 0; fi
if pb_check_private "$url"; then echo "OK: $url is verified private."; else exit 1; fi
PB_EOF_10
put_tool '.githooks/lib.sh' 644 <<'PB_EOF_11'
# Shared checks for the pre-commit and pre-push hooks (bash 3.2 compatible).
# Test switches: PROPBRAIN_NO_GH=1 (ignore the gh CLI), PROPBRAIN_API_BASE (GitHub API URL).

PB_ALLOW_FILES="Sample_Leases/fictional_lease.pdf
Report_Template/sample_report.docx
Sample_Leases/expected.json
Sample_Leases/gold_output.json
Extraction/blank_output.json
Extraction/verification_checklist.csv"

# pb_path_reason PATH -> prints why the path must not be committed; returns 0 if blocked.
pb_path_reason() {
  local f="$1" lower
  lower="$(printf '%s' "$f" | tr '[:upper:]' '[:lower:]')"
  case "$f" in
    Customer_Reports/.gitkeep) return 1 ;;
  esac
  if grep -Fxq -- "$f" <<< "$PB_ALLOW_FILES"; then return 1; fi
  case "$lower" in
    customer_reports/*|*.customer.*|*.lease.txt|*.redactions.txt|*.redacted.txt|private_data/*|customer_uploads/*|uploads/*|orders/*)
      echo "customer-data location"; return 0 ;;
    *.confirmed|*.upgrade_backup/*|.upgrade_backup/*)
      echo "redaction confirmation / backup file"; return 0 ;;
    *.ics)
      echo "calendar files can contain property details"; return 0 ;;
    *.pdf|*.doc|*.docx|*.rtf|*.odt|*.xls|*.xlsx|*.csv|*.json|*.png|*.jpg|*.jpeg|*.heic|*.gif|*.tif|*.tiff|*.zip)
      echo "document/image/data file outside the allow-list (edit PB_ALLOW_FILES in .githooks/lib.sh only for synthetic files)"; return 0 ;;
  esac
  return 1
}

# pb_check_paths: reads paths on stdin, prints BLOCKED lines, returns 1 if any.
pb_check_paths() {
  local bad=0 f why
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    if why="$(pb_path_reason "$f")"; then echo "BLOCKED: $f ($why)"; bad=1; fi
  done
  return $bad
}

# pb_check_diff: reads a unified diff (-U0) on stdin, prints BLOCKED/WARNING lines, returns 1 if blocked.
pb_check_diff() {
  local diff added emails bad=0 f
  diff="$(cat)"
  added="$(grep '^+' <<< "$diff" | grep -v '^+++' || true)"
  if grep -Eq '(sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{30,}|ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----)' <<< "$added"; then
    echo "BLOCKED: added lines look like an API key or private key"; bad=1
  fi
  if grep -Eq '(^|[^0-9])[0-9]{3}-[0-9]{2}-[0-9]{4}([^0-9]|$)' <<< "$added"; then
    echo "BLOCKED: added lines contain an SSN-like number"; bad=1
  fi
  # a whole line that is only a page marker means pasted lease text (the fictional lease is the one exception)
  f="$(awk '/^\+\+\+ /{file=$0; sub(/^\+\+\+ (b\/)?/,"",file)} /^\+\[\[PAGE [0-9]+\]\]$/{ if (file != "Sample_Leases/fictional_lease.txt") print file }' <<< "$diff" | sort -u)"
  if [[ -n "$f" ]]; then
    while IFS= read -r x; do echo "BLOCKED: $x contains lease page markers (looks like extracted lease text)"; done <<< "$f"
    bad=1
  fi
  emails="$(sed 's/^+//' <<< "$added" | grep -Eo '[A-Za-z][A-Za-z0-9._%+-]*@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' || true)"
  if [[ -n "$emails" ]] && grep -Evi '@(example\.(com|org|net)|users\.noreply\.github\.com|github\.com)$|^noreply@' <<< "$emails" >/dev/null; then
    echo "WARNING: added lines contain an email address; make sure it is not a customer's"
  fi
  return $bad
}

# pb_parse_github URL -> prints "owner repo" or returns 1
pb_parse_github() {
  local u="$1" rest
  case "$u" in
    https://github.com/*|http://github.com/*) rest="${u#*://github.com/}" ;;
    git@github.com:*) rest="${u#git@github.com:}" ;;
    ssh://git@github.com/*) rest="${u#ssh://git@github.com/}" ;;
    *) return 1 ;;
  esac
  rest="${rest%/}"; rest="${rest%.git}"
  case "$rest" in */*/*|""|/*|*/) return 1 ;; esac
  case "$rest" in */*) ;; *) return 1 ;; esac
  echo "${rest%%/*} ${rest#*/}"
}

# pb_check_private URL: fail-closed. Returns 0 only when the remote is verified private
# (or you confirmed it yourself for a non-GitHub host). Reason goes to stderr.
pb_check_private() {
  local url="$1" ownerrepo owner repo vis code api
  if [[ "$(git config --get propbrain.allowPublic || true)" == "true" ]]; then
    echo "NOTE: propbrain.allowPublic=true, skipping the private-repository check" >&2; return 0
  fi
  if ! ownerrepo="$(pb_parse_github "$url")"; then
    if [[ "$(git config --get propbrain.privateConfirmed || true)" == "$url" ]]; then return 0; fi
    echo "BLOCKED: cannot verify that '$url' is private (not a recognised GitHub URL)." >&2
    echo "  If you are certain it is private: git config propbrain.privateConfirmed '$url'" >&2
    return 1
  fi
  owner="${ownerrepo%% *}"; repo="${ownerrepo#* }"
  if [[ -z "${PROPBRAIN_NO_GH:-}" ]] && command -v gh >/dev/null 2>&1; then
    if vis="$(gh repo view "$owner/$repo" --json visibility -q .visibility 2>/dev/null)" && [[ -n "$vis" ]]; then
      case "$vis" in
        PRIVATE) return 0 ;;
        *) echo "BLOCKED: $owner/$repo is $vis on GitHub. Make it private first (Settings > Danger Zone)." >&2; return 1 ;;
      esac
    fi
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "BLOCKED: cannot verify privacy (no gh login and no curl)." >&2; return 1
  fi
  api="${PROPBRAIN_API_BASE:-https://api.github.com}"
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 -H 'Accept: application/vnd.github+json' "$api/repos/$owner/$repo" 2>/dev/null || true)"
  case "$code" in
    200) echo "BLOCKED: $owner/$repo is PUBLIC (anyone can read it without logging in). Make it private first." >&2; return 1 ;;
    404) return 0 ;;   # an anonymous 404 for a repo you can push to means it is private
    *) echo "BLOCKED: could not verify that $owner/$repo is private (HTTP '${code:-none}'). Run 'gh auth login' or check your network, then retry." >&2; return 1 ;;
  esac
}
PB_EOF_11
put_tool '.githooks/pre-commit' 755 <<'PB_EOF_12'
#!/usr/bin/env bash
# Blocks commits containing customer data, document/image/data files outside the allow-list,
# lease text, or secret-looking strings. Bypassing with --no-verify is caught again by pre-push.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

bad=0
git diff --cached --name-only --diff-filter=ACMR | pb_check_paths || bad=1
git diff --cached -U0 --no-color --diff-filter=ACMR | pb_check_diff || bad=1
if [[ $bad -ne 0 ]]; then
  echo "Commit refused. Unstage with: git restore --staged <file>"
  exit 1
fi
PB_EOF_12
put_tool '.githooks/pre-push' 755 <<'PB_EOF_13'
#!/usr/bin/env bash
# Before anything leaves this computer: (1) the remote must be verified private, (2) every commit
# being pushed is re-checked, which also catches commits made with --no-verify.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
remote="${1:-origin}"; url="${2:-}"
ZERO="0000000000000000000000000000000000000000"
bad=0
checked_private=0
while read -r lref lsha rref rsha; do
  [[ -z "${lsha:-}" || "$lsha" == "$ZERO" ]] && continue      # deleting a ref
  if [[ $checked_private -eq 0 ]]; then
    pb_check_private "$url" || exit 1
    checked_private=1
  fi
  if [[ "$rsha" == "$ZERO" ]]; then
    commits="$(git rev-list "$lsha" --not --remotes="$remote" || true)"
  else
    commits="$(git rev-list "$rsha..$lsha" 2>/dev/null || git rev-list "$lsha")"
  fi
  for c in $commits; do
    git diff-tree --no-commit-id --name-only -r --root --diff-filter=ACMR "$c" | pb_check_paths || { echo "  (in commit ${c:0:8})"; bad=1; }
    git show --format= -U0 --no-color --diff-filter=ACMR "$c" | pb_check_diff || { echo "  (in commit ${c:0:8})"; bad=1; }
  done
done
if [[ $bad -ne 0 ]]; then
  echo "Push refused. Remove the data from history (git reset / git commit --amend, or ask for help) before pushing."
  exit 1
fi
PB_EOF_13
put_tool 'tests/helpers.py' 644 <<'PB_EOF_14'
import copy
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(ROOT, "scripts")
sys.path.insert(0, SCRIPTS)
LEASE = os.path.join(ROOT, "Sample_Leases", "fictional_lease.txt")
GOLD = os.path.join(ROOT, "Sample_Leases", "gold_output.json")


def gold():
    with open(GOLD, encoding="utf-8") as f:
        return copy.deepcopy(json.load(f))


def lease_text():
    with open(LEASE, encoding="utf-8") as f:
        return f.read()


def run(args, cwd=ROOT, env=None, input_text=None):
    e = dict(os.environ)
    e.update(env or {})
    return subprocess.run(args, cwd=cwd, env=e, input=input_text, capture_output=True, text=True)


def py(script, *args, **kw):
    return run([sys.executable, os.path.join(SCRIPTS, script), *args], **kw)
PB_EOF_14
put_tool 'tests/test_schema.py' 644 <<'PB_EOF_15'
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
PB_EOF_15
put_tool 'tests/test_evidence.py' 644 <<'PB_EOF_16'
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
PB_EOF_16
put_tool 'tests/test_check_quotes.py' 644 <<'PB_EOF_17'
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
PB_EOF_17
put_tool 'tests/test_build_report.py' 644 <<'PB_EOF_18'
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
PB_EOF_18
put_tool 'tests/test_redact.py' 644 <<'PB_EOF_19'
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
PB_EOF_19
put_tool 'tests/test_pdf_to_text.py' 644 <<'PB_EOF_20'
import os
import shutil
import tempfile
import unittest

import helpers as H

try:
    from reportlab.lib.pagesizes import letter
    from reportlab.pdfgen import canvas
    from pypdf import PdfReader  # noqa: F401
    HAVE = True
except ImportError:  # pragma: no cover
    HAVE = False

NORMAL = "The tenant shall pay monthly rent of $1,500 on the first day of every month. Late fees apply after five days."
SPACED = "T h e  t e n a n t  s h a l l  p a y  r e n t  o n  t i m e  e v e r y  m o n t h  a n d  l a t e  f e e s  a p p l y"


def make_pdf(path, pages):
    c = canvas.Canvas(path, pagesize=letter)
    for text in pages:
        if text:
            c.setFont("Helvetica", 10)
            c.drawString(40, 700, text[:110])
        c.showPage()
    c.save()


@unittest.skipUnless(HAVE, "reportlab/pypdf not installed (pip install -r requirements.txt)")
class PdfTests(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.t)
        self.pdf = os.path.join(self.t, "a.pdf")
        self.txt = os.path.join(self.t, "a.txt")

    def run_pdf(self, pages, *extra):
        make_pdf(self.pdf, pages)
        return H.py("pdf_to_text.py", self.pdf, self.txt, *extra)

    def test_normal_pdf_ok(self):
        r = self.run_pdf([NORMAL, NORMAL])
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("[[PAGE 2]]", open(self.txt).read())

    def test_blank_page_stops(self):
        r = self.run_pdf([NORMAL, None])
        self.assertEqual(r.returncode, 2)
        self.assertIn("page(s) 2", r.stdout)
        self.assertTrue(os.path.exists(self.txt))

    def test_all_blank_scanned_like(self):
        self.assertEqual(self.run_pdf([None, None]).returncode, 2)

    def test_spaced_letters_flagged(self):
        r = self.run_pdf([NORMAL, SPACED])
        self.assertEqual(r.returncode, 2)
        self.assertIn("page 2 looks poorly extracted", r.stdout)

    def test_allow_weak(self):
        self.assertEqual(self.run_pdf([NORMAL, None], "--allow-weak").returncode, 0)

    def test_corrupt_pdf_clean_error(self):
        with open(self.pdf, "wb") as f:
            f.write(b"not a pdf at all")
        r = H.py("pdf_to_text.py", self.pdf, self.txt)
        self.assertNotEqual(r.returncode, 0)
        self.assertNotIn("Traceback", r.stderr)

    def test_poor_quality_heuristic(self):
        import pdf_to_text as P
        self.assertIsNone(P.poor_quality(NORMAL))
        self.assertTrue(P.poor_quality(SPACED))
        self.assertTrue(P.poor_quality("rent �� is due on the first day of each month for the term"))
        self.assertTrue(P.poor_quality("#### ///// 1234 ;;;; 5678 ---- ==== 9012 @@@@ ~~~~ 3456 ^^^^ &&&&"))


if __name__ == "__main__":
    unittest.main()
PB_EOF_20
put_tool 'tests/test_hooks.py' 644 <<'PB_EOF_21'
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
PB_EOF_21
echo "New documents (only if missing):"
put_new 'SOP/manual_fallback.md' <<'PB_EOF_22'
# Manual fallback: when the automated workflow cannot handle a document

The tools stop (non-zero exit) on purpose. This page says what to do when they do.
Never "force" a result through to meet a delivery promise: a late, correct report beats a fast, wrong one.

| Situation | What the tool said | What to do |
|---|---|---|
| Scanned or photographed pages | `pdf_to_text.py` exit 2: "little or no text" | Run OCR (e.g. OCRmyPDF), re-run, then compare every amount, date and "not/no" against the page image. If OCR is still poor, go to the manual route below. |
| Garbled text (spaced letters, odd symbols) | "looks poorly extracted" | Treat like a scan. Do not send the text to the AI. |
| Password-protected or corrupt PDF | "password-protected" / "could not read" | Ask the customer for an unlocked copy or a fresh export. |
| Handwritten or heavily annotated lease | Poor OCR | Decline or price separately; say so before taking payment. |
| Missing pages or addenda | pages_received mismatch / low page count | Ask the customer for the missing pages. Do not guess. |
| AI JSON is cut off or invalid | `check_quotes.py`: not valid JSON / STRUCTURE | Re-run the AI with the same input (long leases: split by sections and merge by hand). Never repair JSON from memory. |
| Many QUOTE NOT FOUND / EVIDENCE lines | check_quotes | Fix the item from the page, or downgrade it to `check` / `not_found`. If more than a handful fail, discard the output and re-run. |
| Redaction fails | redact.py "REDACTION FAILED" | Fix the rules (typo, missing detail). Use `--accept-residual` only after reading each flagged item. |
| AI provider unavailable / not allowed for this customer | - | Use the manual route below. |
| Anything you cannot verify before the deadline | - | Tell the customer the new delivery time, or refund. Never deliver an unchecked report. |

## Manual route (no AI)

1. Work from the original PDF (or OCR text checked against page images).
2. Copy `Extraction/blank_output.json` to the order folder as `lease.json`. Set `pages_received`.
3. Read the lease once straight through, then fill each section: every item needs `source.page` and a 3-25 word `source.quote` copied exactly.
4. For each topic on the completeness list in `Extraction/system_prompt.txt` (rule 10), add a `missing` flag if the lease is silent.
5. Run `check_quotes.py` against the text (it needs a text file with `[[PAGE n]]` markers; type or OCR it).
6. Continue at step 8 of `SOP/processing_workflow.md` (human verification).

Log each fallback in `docs/validation_log.md` (no customer details) so you can see how often it happens. If it is more than about 1 in 5 leases, narrow the service scope in `docs/service_scope.md`.
PB_EOF_22
put_new 'docs/service_scope.md' <<'PB_EOF_23'
# Service scope

Decided scope for the paid test. Copy the same limits onto the landing page. Items still marked [FILL] need a decision before you take money.

## We accept
- English-language US residential leases of up to 20 pages (including addenda)
- Properties in: any US state. Summaries are based only on the document supplied. State-specific legal analysis is not included.
- Digital PDFs with selectable text: [FILL: yes / scans only if OCR is clean]

## We decline (and say so before payment)
- Commercial leases, subleases, room-rental agreements: [FILL: confirm]
- Handwritten, photographed, or badly scanned leases: [FILL: confirm]
- Leases in another language
- Anything the customer is not authorised to share
- Requests for legal advice, enforceability opinions or compliance certification

## Delivery promise
- Receive your human-checked lease report and calendar file within 48 hours after we receive your complete, readable lease.
- The clock starts when the lease is complete and readable. Missing pages or an unreadable scan stop the clock until the customer sends a usable copy; tell them right away.
- Capacity per day: [FILL: number of leases]. Stop selling when the queue is full.
- If a lease cannot be done in time: tell the customer, give a new time or refund. Never skip verification.

## State and local law
- The report covers only what the lease says. The state section is left out automatically when `state_law_topics` is empty (keep it empty for v1).
- If you add it later: a human reads the official source, fills source_url, date_checked and human_verified. The AI only names topics to look up; it never states a rule.

## Price and refunds
- Price: $19 per lease (introductory price). Treat it as a test: record who pays and who asks for a discount in docs/validation_log.md.
- Refund policy: You may request a full refund before document processing begins. If PropBrain cannot deliver the agreed report, you will receive a full refund.

## Privacy statement for customers
Before submitting a document, customers will be informed of the AI service used to assist with document processing, the personal information removed before processing, who can access their documents, how long documents are retained, and how deletion requests are handled. The actual answers go in `docs/data_handling.md` and next to the upload step.
PB_EOF_23
put_new 'docs/data_handling.md' <<'PB_EOF_24'
# Customer data handling (fill in and keep true)

Never promise more than you actually do. Tenant names, addresses and lease terms are personal data.

## Where files live
- Order folders are OUTSIDE this repository (e.g. `~/propbrain-orders/001/`), named by random reference.
- Disk encryption on the computer holding them (FileVault / BitLocker / LUKS): [FILL: confirmed yes/no]
- No cloud-synced folders (iCloud/Dropbox/Drive) for order folders unless encrypted: [FILL]

## How customers send files
- Channel: [FILL: e.g. an upload form with access control, or email attachment]. Do not ask for files over social media DMs.
- Tell customers to redact SSNs, bank numbers and signatures first.

## Who processes the text (disclose these to customers)
- AI provider: [FILL: name, plan, whether the plan trains on inputs, retention] (re-check its terms before each launch)
- Payment provider: [FILL]
- Email provider: [FILL]
- Only redacted text goes to the AI provider. `redact.py confirm` records that a human read it.

## Retention and deletion
- Keep source files, text and JSON for [FILL: e.g. 14 days] after delivery, then delete. Provider-side copies follow their own rules; say so.
- Deletion log (no customer details): date, order ref, what was deleted. Keep it in `docs/validation_log.md`.

## If something goes wrong
- Follow section 11 of `SOP/processing_workflow.md`. Wrong recipient or public exposure: notify the customer promptly.
- Legal requirements depend on where you and your customers are. Get advice before launching beyond friends and early testers.
PB_EOF_24
put_new 'Extraction/blank_output.json' <<'PB_EOF_25'
{
  "document": {
    "property_label": null,
    "state_supplied": null,
    "lease_type": null,
    "start_date": null,
    "end_date": null,
    "pages_received": 1,
    "scan_issues": [],
    "human_review": {"completed_by": null, "date": null, "scope": null}
  },
  "key_dates": [],
  "money_terms": [],
  "landlord_tasks": [],
  "flags": [],
  "state_law_topics": [],
  "reviewer_questions": []
}
PB_EOF_25
echo "Landing page copy (replaced only if you have not edited it):"
put_doc_if_unchanged 'Landing_Page/landing_page_copy.md' de0a5d5e282b42ec5f59db3f9a0dd966dad9c39b6e069a13917eb683aaf0f582 <<'PB_EOF_26'
# PropBrain AI - Landing Page Copy

Text in [brackets] is still yours to fill. Publish only claims that are true on the day you publish.

## Hero

### Every deadline and dollar in your lease, on one page.

For landlords who manage their own rentals. Send your lease. You get a short report and a calendar file for your phone: renewal and notice dates, rent, deposit and fees, and your to-do list. Every item points to the page and clause it came from.

**$19 per lease** (introductory price)

[Get my lease report - $19]  (link this to a payment page)

## The problem

Renewal windows, notice periods, fees and your own obligations are spread across many pages of a lease. Missing one can cost you a vacancy, a rent increase you can no longer make, or a dispute.

## What you get

- **Key dates:** start, end, renewal and notice windows, as a calendar file you can add to your phone in one tap
- **Money terms:** rent, deposit, late fee, other fees, with conditions
- **Your to-do list:** what the lease requires you to do
- **Page and clause for every item**, so you can check it in seconds
- **Flags:** anything unclear, missing or contradictory, marked instead of guessed

## How it works

1. **Pay and upload:** send a readable lease PDF (remove names and account numbers if you can).
2. **Checked:** the details are extracted with AI, then each date and amount is checked against your lease by a person.
3. **Receive:** a report PDF and a calendar file by email within 48 hours after we receive your complete, readable lease.

## See a sample

[Screenshot of Report_Template/sample_report.docx, shown with its SAMPLE label]

## Why not just paste it into ChatGPT?

You can. This is the checked version: one clean report, every item tied to its page and clause, uncertain items marked, and dates already in calendar format. If you prefer to do it yourself, that is fine.

## Price, delivery and refunds

**Price:** $19 per lease (introductory price).

**Delivery:** Receive your human-checked lease report and calendar file within 48 hours after we receive your complete, readable lease.

**Accepted documents:** English-language US residential leases of up to 20 pages. All contractual summaries are based on the document supplied. State-specific legal analysis is not included.

**Refund policy:** You may request a full refund before document processing begins. If PropBrain cannot deliver the agreed report, you will receive a full refund.

## Important limitations

PropBrain AI is an administrative document-summary service, not a law firm. Reports do not give legal advice, decide whether a clause is enforceable, or certify compliance with federal, state or local law. Reports are AI-assisted and human-checked, and may still contain errors. Check dates and amounts against your original lease. Ask a qualified attorney about legal questions.

## Privacy

Before submitting a document, customers will be informed of the AI service used to assist with document processing, the personal information removed before processing, who can access their documents, how long documents are retained, and how deletion requests are handled.

[Before you publish: write the actual answers to those five points (provider name, what is removed, who has access, retention period, how to request deletion) and show them next to the upload step. Check the AI provider's current data-use terms.]
PB_EOF_26
echo "Workflow documents (appended, never overwritten):"
append_once 'SOP/processing_workflow.md' <<'PB_EOF_27'

<!-- propbrain-v2.1 -->
## v2.1 changes (these override the steps above where they differ)

- **Step 4:** `pdf_to_text.py` now exits with code 2 when a page is blank, scanned or garbled. Do not continue: OCR the file or follow `SOP/manual_fallback.md`.
- **Step 5:** `redact.py apply` fails closed (no rules, unmatched rule, or leftover emails/phones/IDs/addresses stop it and nothing is written). Read the whole redacted file, then run `python3 scripts/redact.py confirm lease.redacted.txt`. Editing the file afterwards cancels the confirmation.
- **Step 7:** `check_quotes.py` now also checks structure and evidence: every stated/calculated/conflict item needs a 3-25 word quote on a real page, and its date/amount must appear in that quote.
- **Step 8:** answer every entry in `reviewer_questions`, then delete it; give every `scan_issues` entry a `resolution`; state-topic links must be https (placeholder links are rejected).
- **Step 9:** the final build is `python3 scripts/build_report.py lease.json report.docx --final --lease-text lease.redacted.txt --ref 001`. It re-checks quotes against that file and requires its redaction confirmation.
- If the state-topics list is empty, the report says it does not cover state/local law (recommended for v1).
- Scope and promises: `docs/service_scope.md`. Data handling: `docs/data_handling.md`.
PB_EOF_27
append_once 'Extraction/verification_checklist.csv' <<'PB_EOF_28'
Redaction,Read the full redacted text and ran redact.py confirm,Confirmation file matches the text sent to the AI,NOT STARTED,
Evidence,Every date and amount matches its quote AND the page image,check_quotes.py clean plus page images,NOT STARTED,
Scans,Every scan_issues entry has a resolution,Resolution text in the JSON,NOT STARTED,
Review,All reviewer_questions answered and removed,Empty reviewer_questions list,NOT STARTED,
Delivery,Delivered within the promised time (or customer told the new time),Timestamps,NOT STARTED,
PB_EOF_28
append_once 'docs/github_setup.md' <<'PB_EOF_29'

<!-- propbrain-v2.1 -->
## v2.1: hooks and privacy checks

- Git does **not** copy hooks when you clone. In every clone run: `bash scripts/enable_hooks.sh` (the selftest fails if you forget).
- `pre-commit` blocks customer paths, document/image/data files outside an allow-list, lease page markers, API keys and SSN-like numbers.
- `pre-push` verifies the remote is **private** (fail-closed: if it cannot tell, it blocks) and re-checks every commit being pushed, which also catches `git commit --no-verify`.
- Check by hand any time: `bash scripts/verify_private.sh`.
- Non-GitHub remote you are sure is private: `git config propbrain.privateConfirmed <remote-url>`.
- Knowingly pushing a public repo (no customer data, ever): `git config propbrain.allowPublic true`.
PB_EOF_29
append_once 'Extraction/README.md' <<'PB_EOF_30'

<!-- propbrain-v2.1 -->
## v2.1 notes

- `Extraction/blank_output.json` is an empty, valid skeleton for the manual route (`SOP/manual_fallback.md`).
- Rules enforced by `scripts/lease_schema.py`: stated/calculated/conflict items need `source.page` and a 3-25 word `source.quote`; money amounts and dates must appear in the quote; `not_found` items stay empty; calculated dates need a `calculation`; any `conflict` item needs a `conflict` flag.
PB_EOF_30

echo "Ignore rules:"
add_ignore() { grep -Fxq -- "$1" .gitignore || { [[ -n "$(tail -c1 .gitignore)" ]] && echo >> .gitignore; echo "$1" >> .gitignore; echo "  .gitignore += $1"; changed=$((changed+1)); }; }
add_ignore '*.confirmed'
add_ignore '.upgrade_backup/'
add_ignore '!Extraction/blank_output.json'

chmod +x .githooks/pre-commit .githooks/pre-push scripts/*.sh 2>/dev/null || true
rmdir "$BK" 2>/dev/null || true; rmdir .upgrade_backup 2>/dev/null || true
echo "Files changed: $changed, kept as they were: $kept"

if [[ $NO_HOOKS -eq 0 ]] && git rev-parse --git-dir >/dev/null 2>&1; then
  git config core.hooksPath .githooks
  echo "Hooks enabled (core.hooksPath=.githooks) in this clone."
fi

status=0
if git rev-parse --git-dir >/dev/null 2>&1; then
  echo; echo "Privacy check of your remote:"
  bash scripts/verify_private.sh || { echo "  ACTION NEEDED: fix the problem above before you push anything."; status=1; }
fi

if [[ $SKIP_TEST -eq 0 ]]; then
  echo; echo "Selftest:"
  if bash scripts/selftest.sh; then :; else echo "SELFTEST FAILED: see the message above (your old files are in .upgrade_backup/)."; exit 1; fi
fi

cat <<'MSG'

Upgrade complete. Next:
  1. git status               (review what changed)
  2. git add -A && git commit -m "Upgrade to v2.1: fail-closed hooks, evidence checks, redaction confirmation, tests"
  3. Fill the [FILL] items in docs/service_scope.md and docs/data_handling.md
  4. Final report command is now:  build_report.py lease.json report.docx --final --lease-text lease.redacted.txt
MSG
exit $status
