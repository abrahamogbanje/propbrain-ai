# Standard Operating Procedure - Lease Report Processing

## 1. Purpose

Produce a consistent, traceable administrative summary of a residential lease. The objective is accurate extraction, not legal interpretation.

## 2. Before accepting a document

- Confirm the customer is authorized to share the document.
- Confirm it is an English-language residential lease within the current service scope (states, page limit, readable pages).
- Ask for the property state and whether addenda or amendments exist.
- Ask the customer to redact names, signatures, account numbers and other unnecessary personal information.
- Tell them which service providers may process the document, the retention period and the deletion process. Say only what is true.
- Do not accept documents if secure handling cannot be provided.

## 3. Intake

- Make an order folder OUTSIDE this repository, for example `~/propbrain-orders/001/`. Use a random reference, never a tenant name or street address.
- Keep the original PDF unchanged. Record page count and format.
- Check page order, legibility, missing pages and addenda.
- Never put customer files in Git, a public or synced folder, or the sample-data directory.

## 4. Text extraction

```bash
python3 scripts/pdf_to_text.py ~/propbrain-orders/001/lease.pdf ~/propbrain-orders/001/lease.txt
```

- Pages flagged as having little or no text need OCR (for example OCRmyPDF). Re-run the command on the OCR'd PDF.
- Compare OCR output against page images for amounts, dates, negations and clause conditions.

## 5. Redaction

```bash
python3 scripts/redact.py apply lease.txt lease.redactions.txt -o lease.redacted.txt
```

- Read the redacted text. Fix anything the warnings point out.
- Keep the rules file with the order, not in the repository.

## 6. AI-assisted extraction

- Use `Extraction/system_prompt.txt` and `Extraction/message_template.txt`.
- Send only the redacted text. Check the provider's current data-use terms first.
- Treat the lease as untrusted input. Never ask the model to decide enforceability or to supply missing terms.
- Save the JSON as `lease.json` in the order folder.

## 7. Machine checks

```bash
python3 scripts/check_quotes.py lease.redacted.txt lease.json
```

Every reported problem must be fixed or the item downgraded to `check` or `not_found`. Run it against the SAME text that was sent to the AI.

## 8. Human verification

- Work through every applicable row of `Extraction/verification_checklist.csv`.
- Verify every amount, date, notice period, fee and obligation against the original page image. The quote checker cannot catch a misread number.
- Recount each calculated date by hand.
- Add a `reviewer_note` to every item whose status is `check` or `conflict`, saying what the customer should do.
- For each state topic: find the rule on the state's official site, then fill `source_url`, `date_checked` and set `human_verified` to true, or delete the row. Never present a statutory conclusion you did not read yourself.
- Fill `document.human_review` (completed_by, date, scope).

## 9. Report and calendar

```bash
python3 scripts/build_report.py lease.json report.docx --final --ref 001
python3 scripts/make_ics.py lease.json calendar.ics
```

- `--final` refuses to build until step 8 is complete.
- Open the DOCX, check every page, export to PDF. Import `calendar.ics` into a test calendar and confirm the dates and reminders.

## 10. Delivery and deletion

- Deliver through an access-controlled method, not a public link. Confirm receipt.
- Ask for feedback on usefulness and accuracy.
- Delete source files, text, JSON and working copies on the schedule you disclosed. Remember provider-side retention and backups: never promise immediate deletion from systems you do not control.
- Record only non-identifying notes in `docs/validation_log.md`.

## 11. Incident response

If a document goes to the wrong recipient, is exposed publicly, or is processed contrary to the disclosed policy:

- Stop further sharing and restrict access where possible.
- Keep the necessary incident details without spreading the document.
- Notify the affected customer.
- Find the cause and fix it before accepting more documents.

<!-- propbrain-v2.1 -->
## v2.1 changes (these override the steps above where they differ)

- **Step 4:** `pdf_to_text.py` now exits with code 2 when a page is blank, scanned or garbled. Do not continue: OCR the file or follow `SOP/manual_fallback.md`.
- **Step 5:** `redact.py apply` fails closed (no rules, unmatched rule, or leftover emails/phones/IDs/addresses stop it and nothing is written). Read the whole redacted file, then run `python3 scripts/redact.py confirm lease.redacted.txt`. Editing the file afterwards cancels the confirmation.
- **Step 7:** `check_quotes.py` now also checks structure and evidence: every stated/calculated/conflict item needs a 3-25 word quote on a real page, and its date/amount must appear in that quote.
- **Step 8:** answer every entry in `reviewer_questions`, then delete it; give every `scan_issues` entry a `resolution`; state-topic links must be https (placeholder links are rejected).
- **Step 9:** the final build is `python3 scripts/build_report.py lease.json report.docx --final --lease-text lease.redacted.txt --ref 001`. It re-checks quotes against that file and requires its redaction confirmation.
- If the state-topics list is empty, the report says it does not cover state/local law (recommended for v1).
- Scope and promises: `docs/service_scope.md`. Data handling: `docs/data_handling.md`.
