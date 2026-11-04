#!/usr/bin/env python3
"""Replace personal details with tokens before text goes to an AI, and restore them afterwards.

Usage:
  python3 scripts/redact.py apply   lease.txt lease.redactions.txt -o lease.redacted.txt
  python3 scripts/redact.py restore text.txt  lease.redactions.txt -o restored.txt

Rules file: one `find => TOKEN` per line; blank lines and lines starting with # are ignored.
Matching ignores case and respects word boundaries. Restoring uses the first original listed
for each token and may change letter case compared with the original text.
`apply` also WARNS about emails, phone numbers, SSN-like numbers and long digit strings that are
still present. It cannot find every personal detail: read the redacted text yourself.
"""
import argparse
import re
import sys


def load_rules(path):
    rules = []
    with open(path, encoding="utf-8") as f:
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


WARN_PATTERNS = [
    ("email address", r"[\w.+-]+@[\w-]+\.[\w.-]+"),
    ("phone number", r"\(?\b\d{3}\)?[-.\s]\d{3}[-.\s]\d{4}\b"),
    ("SSN-like number", r"\b\d{3}-\d{2}-\d{4}\b"),
    ("long digit string", r"\b\d{8,}\b"),
]


def apply(text, rules):
    for find, token in sorted(rules, key=lambda r: -len(r[0])):
        pattern = r"(?<!\w)" + re.escape(find) + r"(?!\w)"
        text, n = re.subn(pattern, token, text, flags=re.IGNORECASE)
        print(f"  {find!r} -> {token}: {n} replacement(s)")
        if n == 0:
            print(f"  WARNING: {find!r} was not found in the text")
    for label, pat in WARN_PATTERNS:
        hits = re.findall(pat, text)
        if hits:
            print(f"WARNING: possible {label} still in the text ({len(hits)}): {hits[:3]}")
    return text


def restore(text, rules):
    first = {}
    for find, token in rules:
        first.setdefault(token, find)
    for token, find in first.items():
        pattern = r"(?<![A-Za-z0-9_])" + re.escape(token) + r"(?![A-Za-z0-9_])"
        text = re.sub(pattern, lambda m, f=find: f, text)
    return text


ap = argparse.ArgumentParser()
ap.add_argument("mode", choices=["apply", "restore"])
ap.add_argument("input")
ap.add_argument("rules")
ap.add_argument("-o", "--output", required=True)
args = ap.parse_args()

with open(args.input, encoding="utf-8") as f:
    text = f.read()
rules = load_rules(args.rules)
text = apply(text, rules) if args.mode == "apply" else restore(text, rules)
with open(args.output, "w", encoding="utf-8") as f:
    f.write(text)
print(f"Wrote {args.output}")
