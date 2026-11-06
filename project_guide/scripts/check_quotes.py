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
