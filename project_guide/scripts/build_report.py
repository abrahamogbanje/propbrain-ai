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
