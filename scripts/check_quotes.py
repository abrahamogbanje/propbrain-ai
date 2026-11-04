#!/usr/bin/env python3
"""Check every quote in the model's JSON against the lease text, including its page number.

Usage: python3 scripts/check_quotes.py lease.txt lease.json

The lease text must contain [[PAGE n]] markers (scripts/pdf_to_text.py adds them). Problems:
  QUOTE NOT FOUND  the quote appears nowhere in the lease text (invented or reworded)
  WRONG PAGE       the quote exists, but not on the page cited
Matching ignores case, spacing and curly quotes. It catches invented text and wrong pages,
but NOT misread numbers or wrong meaning: you still check every date and amount by hand.
Exit code 1 if any problem is found.
"""
import json
import re
import sys

if len(sys.argv) != 3:
    sys.exit("Usage: check_quotes.py lease.txt lease.json")


def norm(s):
    s = s.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"')
    return re.sub(r"\s+", " ", s).strip().lower()


with open(sys.argv[1], encoding="utf-8") as f:
    raw = f.read()
with open(sys.argv[2], encoding="utf-8") as f:
    data = json.load(f)

parts = re.split(r"\[\[PAGE (\d+)\]\]", raw)
pages = {int(parts[i]): norm(parts[i + 1]) for i in range(1, len(parts) - 1, 2)}
whole = norm(re.sub(r"\[\[PAGE \d+\]\]", " ", raw))
problems = 0

if not pages:
    print("WARNING: no [[PAGE n]] markers found; page numbers cannot be checked.")

received = (data.get("document") or {}).get("pages_received")
if pages and received is not None and received != len(pages):
    problems += 1
    print(f"PAGE COUNT: JSON says pages_received={received} but the text has {len(pages)} page marker(s)")


def walk(node, path=""):
    global problems
    if isinstance(node, dict):
        q = node.get("quote")
        if q:
            nq = norm(q)
            page = node.get("page")
            if nq not in whole:
                problems += 1
                print(f"QUOTE NOT FOUND: {path} -> {q}")
            elif pages and page is not None and nq not in pages.get(page, ""):
                problems += 1
                print(f"WRONG PAGE: {path} cites page {page}, but the quote is elsewhere -> {q}")
        for k, v in node.items():
            walk(v, f"{path}/{k}")
    elif isinstance(node, list):
        for i, v in enumerate(node):
            walk(v, f"{path}[{i}]")


walk(data)
print(f"Done. {problems} problem(s).")
sys.exit(1 if problems else 0)
