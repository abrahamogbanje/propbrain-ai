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
