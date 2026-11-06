# Manual fallback: when the automated workflow cannot handle a document

The tools stop (non-zero exit) on purpose. This page says what to do when they do.
Never "force" a result through to meet a delivery promise: a late, correct report beats a fast, wrong one.

| Situation | What the tool said | What to do |
|---|---|---|
| Scanned or photographed pages | `pdf_to_text.py` exit 2: "little or no text" | Run OCR (e.g. OCRmyPDF), re-run, then compare every amount, date and "not/no" against the page image. If OCR is still poor, go to the manual route below. |
| Garbled text (spaced letters, odd symbols) | "looks poorly extracted" | Treat like a scan. Do not send the text to the AI. |
| Password-protected or corrupt PDF | "password-protected" / "could not read" | Ask the customer for an unlocked copy or a fresh export. |
| Handwritten or heavily annotated lease | Poor OCR | Decline or price separately; say so before taking payment. |
| Missing pages or addenda | pages_received mismatch / low page count | Ask the customer for the missing pages. Do not guess. |
| AI JSON is cut off or invalid | `check_quotes.py`: not valid JSON / STRUCTURE | Re-run the AI with the same input (long leases: split by sections and merge by hand). Never repair JSON from memory. |
| Many QUOTE NOT FOUND / EVIDENCE lines | check_quotes | Fix the item from the page, or downgrade it to `check` / `not_found`. If more than a handful fail, discard the output and re-run. |
| Redaction fails | redact.py "REDACTION FAILED" | Fix the rules (typo, missing detail). Use `--accept-residual` only after reading each flagged item. |
| AI provider unavailable / not allowed for this customer | - | Use the manual route below. |
| Anything you cannot verify before the deadline | - | Tell the customer the new delivery time, or refund. Never deliver an unchecked report. |

## Manual route (no AI)

1. Work from the original PDF (or OCR text checked against page images).
2. Copy `Extraction/blank_output.json` to the order folder as `lease.json`. Set `pages_received`.
3. Read the lease once straight through, then fill each section: every item needs `source.page` and a 3-25 word `source.quote` copied exactly.
4. For each topic on the completeness list in `Extraction/system_prompt.txt` (rule 10), add a `missing` flag if the lease is silent.
5. Run `check_quotes.py` against the text (it needs a text file with `[[PAGE n]]` markers; type or OCR it).
6. Continue at step 8 of `SOP/processing_workflow.md` (human verification).

Log each fallback in `docs/validation_log.md` (no customer details) so you can see how often it happens. If it is more than about 1 in 5 leases, narrow the service scope in `docs/service_scope.md`.
