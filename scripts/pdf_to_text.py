#!/usr/bin/env python3
"""Extract text from a PDF with [[PAGE n]] markers.

Usage: python3 scripts/pdf_to_text.py lease.pdf lease.txt

Pages with little or no extractable text are reported: they are probably scans and need OCR
(for example OCRmyPDF) before this script is run again.
"""
import sys

from pypdf import PdfReader

if len(sys.argv) != 3:
    sys.exit("Usage: pdf_to_text.py input.pdf output.txt")

reader = PdfReader(sys.argv[1])
chunks, weak = [], []
for i, page in enumerate(reader.pages, start=1):
    text = (page.extract_text() or "").strip()
    if len(text) < 40:
        weak.append(i)
    chunks.append(f"[[PAGE {i}]]\n{text}\n")

with open(sys.argv[2], "w", encoding="utf-8") as f:
    f.write("\n".join(chunks))

print(f"Wrote {sys.argv[2]}: {len(reader.pages)} page(s).")
if weak:
    print(f"WARNING: little or no text on page(s) {', '.join(map(str, weak))}. Likely scanned: run OCR first.")
