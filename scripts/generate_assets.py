#!/usr/bin/env python3
"""Build the fictional lease PDF (from Sample_Leases/fictional_lease.txt) and the sample report.

Usage: python3 scripts/generate_assets.py
Needs the packages in requirements.txt.
"""
import re
import subprocess
import sys
from pathlib import Path
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import inch
from reportlab.platypus import PageBreak, Paragraph, SimpleDocTemplate, Spacer

ROOT = Path(__file__).resolve().parents[1]
txt = (ROOT / "Sample_Leases" / "fictional_lease.txt").read_text(encoding="utf-8")
parts = re.split(r"^\[\[PAGE (\d+)\]\]\s*$", txt, flags=re.MULTILINE)
pages = [(int(parts[i]), parts[i + 1].strip().splitlines()) for i in range(1, len(parts) - 1, 2)]

styles = getSampleStyleSheet()
styles.add(ParagraphStyle(name="Warn", parent=styles["Title"], textColor=colors.darkred, fontSize=15, leading=19))
story = []
for idx, (n, lines) in enumerate(pages):
    for line in lines:
        line = line.strip()
        if not line:
            continue
        if line.isupper():
            story.append(Paragraph(escape(line), styles["Warn"] if ("FICTIONAL TRAINING" in line) else styles["Title"]))
        elif re.match(r"^\d+\. ", line):
            story.append(Paragraph(escape(line), styles["Heading2"]))
        else:
            story.append(Paragraph(escape(line), styles["BodyText"]))
            story.append(Spacer(1, 6))
    if idx < len(pages) - 1:
        story.append(PageBreak())

pdf_path = ROOT / "Sample_Leases" / "fictional_lease.pdf"
SimpleDocTemplate(str(pdf_path), pagesize=letter, leftMargin=0.8 * inch, rightMargin=0.8 * inch,
                  topMargin=0.7 * inch, bottomMargin=0.7 * inch).build(story)
print(f"Generated {pdf_path.relative_to(ROOT)} ({len(pages)} pages)")

out = ROOT / "Report_Template" / "sample_report.docx"
subprocess.run([sys.executable, str(ROOT / "scripts" / "build_report.py"), str(ROOT / "Sample_Leases" / "gold_output.json"),
                str(out), "--final", "--sample", "--ref", "SAMPLE-001"], check=True)
