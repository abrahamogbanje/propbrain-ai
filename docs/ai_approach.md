# AI approach (proposal; verify before launch)

## Proposed stack

Use open-weight models served on Modal serverless, on one NVIDIA L4 with 24 GB of memory. The proposed Modal plan is Starter, with $30/month of included compute. No third-party model API is planned. Use Docling for PDF parsing, OCR, page markers and page images. The extractor is Qwen 2.5 14B Instruct in 4-bit or FP8 format. No training or fine-tuning is planned.

The verifier model has not been selected. Choose it by testing candidate models against about 20 pages, including pages with seeded errors. It must be from a different model family than Qwen, have a licence that permits a paid service, read page images well enough to catch misread digits, and fit one L4 within the cost and time budget. Pick the candidate that catches the most seeded errors with the fewest false alarms.

## Proposed processing flow

1. **Consent.** Show the customer the SVC-5 consent notice and record acceptance.
2. **Upload.** Let the customer upload a lease through the landing page to private storage. The upload starts only after consent.
3. **Automatic pre-check.** Check file type, size, page count (up to 30), password protection and readable text. Scope checks from SVC-2 and SVC-3 happen at upload, before payment. At launch, decline scanned and photographed leases, including image-only PDFs, as well as blurred, unreadable or password-protected files; tell the customer at once and explain how to provide a text PDF for image-only files.
4. **Payment.** Create a random order reference and send the customer to Paddle checkout with that reference attached. An unpaid upload is deleted after 24 hours. A payment notification starts processing.
5. **Redaction.** Apply rule-based redaction. An operator reads and confirms the redacted text. Bind confirmation to the file hash. Unmatched rules or remaining personal details stop the order.
6. **Extraction.** Qwen extracts JSON with each item’s status, page, clause and verbatim quote.
7. **Automatic checks.** Validate the JSON and evidence, including quote presence and page, and recompute every calculated date in code. Any failure or date mismatch is a flag.
8. **Cross-model verification.** The verifier, from a different model family, checks every extracted date and amount against the original page image and returns agree, disagree or unreadable for each item.
9. **Routing.** If all automatic checks pass and the verifier agrees on every item, the report may be built and delivered automatically after shadow mode passes. If anything is flagged, hold the order for operator review and notify the customer.
10. **Flagged-item review.** The operator reviews flagged items only and records a note for each item marked Check or Conflict. Any item the verifier flags, disagrees on or cannot read requires human review.
11. **Final delivery.** Build the PDF report and .ics calendar file and deliver them to the customer. The public delivery promise remains within 48 hours after receipt of a complete, readable lease.

## Shadow mode and rollout

The pipeline must first run in shadow mode on real leases: the operator checks every item and nothing is auto-delivered. Before the first lease, copy the Phase 1 pass rule into `docs/validation_log.md`: process at least 30 leases; accept zero wrong dates or amounts; have the verifier flag at least 95% of extractor errors; and flag no more than about 40% of orders. Include seeded-error test pages with deliberately changed dates or amounts.

After Phase 1 passes, Phase 2 may auto-deliver clean orders. Audit a random 1 in 5 orders until 100 orders have been delivered. Until Phase 1 passes, customer-facing “Human-checked” wording remains accurate and must not change.

Phone camera capture to PDF is a later scan lane, not part of launch. Consider it only after the Docling scan test. Every scan-lane order stays in human review until its accuracy is measured.

## Why this approach and what it costs

Open-weight models on a single L4 avoid a third-party model API and keep the proposed serving setup in one place. Modal’s Starter plan includes $30/month of compute. Actual per-lease cost and cold-start latency for running both models are not measured yet. Removing the full human check moves the main risk to the verifier: a wrong item that both models and all automatic checks accept could reach the customer unseen.

## Must be verified before approval

- False-pass rate during shadow mode: wrong items that automation accepts.
- Verifier independence from the Qwen extractor.
- Per-lease cost and cold-start latency for both models on one L4.
- Modal’s data-handling and logging terms for the plan in use.
- Paddle seller-country support for Nigeria, Nigerian payouts, policy fit for this service (including classification when a person reviews flagged items), fees, refund handling, data handling and review timing (PAY-2).
- Licences for Qwen 2.5 14B, the verifier model and Docling for a paid service.
- Storage provider terms; a provider has not been chosen.
- Whether two models on one L4 meet the two-hour internal target.
- Reliable page and clause references on long leases and addenda.

## Decisions still open

- Select the verifier only after the required seeded-error evaluation; no model is chosen here.
- Revisit scan support after testing Docling on about 10 scanned samples. Launch accepts text-based PDFs only.
- Confirm Paddle seller eligibility, payout support, policy fit, fees, refund handling, data practices and review timing in writing before launch.
- Choose a private storage provider and verify its terms.
- Confirm disk encryption in `docs/data_handling.md`.
- Decide whether to reduce the public delivery promise only after the required 50 delivered orders meet the stated median and 90th-percentile thresholds.
