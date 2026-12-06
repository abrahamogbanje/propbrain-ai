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
