# PropBrain - Residential Lease Intelligence

PropBrain is an early-stage service experiment: will independent US landlords pay for a clear, checked summary of their lease, with every item traced to a page and clause?

## Current stage

**Validation before software.** The offer is a human-checked, AI-assisted lease report plus a calendar file, sold for a one-time price. No app is being built until strangers pay.

## What the report organizes

- Lease dates, renewal and notice language, with a calendar file of the dates to act on
- Rent, deposits, fees and other stated money terms
- Landlord to-dos and responsibilities stated in the lease
- Source page, clause and a verbatim quote for every item
- Ambiguous, missing or conflicting information, flagged instead of guessed
- Topics where state law may matter, listed for a human to look up and verify

PropBrain does not give legal advice, decide whether a lease is enforceable, or certify legal compliance.

## Repository structure

```text
Sample_Leases/     Fictional lease (PDF + text), answer key, example output. Fictional only.
Extraction/        System prompt, message template, verification checklist, redaction notes
Report_Template/   Report design notes and a generated sample report
Customer_Reports/  Local scratch space for customer files. Git-ignored. Prefer a folder outside the repo.
SOP/               Step-by-step processing procedure, privacy rules, incident response
Landing_Page/      Landing page copy and launch notes
scripts/           pdf_to_text, redact, check_quotes, make_ics, build_report, score_extraction, selftest
docs/              Validation log, decision log, GitHub setup guide
.githooks/         Pre-commit hook that blocks customer data and secrets
```

## The pipeline for one order

```text
lease PDF -> pdf_to_text -> redact -> AI prompt -> JSON -> check_quotes -> human review (edit the JSON)
          -> build_report --final -> report.docx -> export PDF   and   make_ics -> calendar file
```

Details are in `SOP/processing_workflow.md`.

## Quick start

1. `bash scripts/selftest.sh` proves the toolchain works on the fictional lease.
2. Read `SOP/processing_workflow.md` and `Extraction/README.md`.
3. Score your prompt against the fictional lease's answer key before any real customer:
   `python3 scripts/score_extraction.py Sample_Leases/expected.json your_output.json --raw`
4. Read `Landing_Page/launch_notes.md` before publishing anything.

## Data protection rule

**Never commit customer leases, reports, calendar files, names, API keys or payment details.** Keep customer files outside this repository in an access-controlled folder (for example `~/propbrain-orders/001/`). `.gitignore` and the pre-commit hook are safeguards, not substitutes for checking `git status` before every commit.

## Status

This is an experiment. Demand, pricing and turnaround are unproven. Do not describe planned features as proven capabilities.

## License

All rights reserved unless a separate license is added.
