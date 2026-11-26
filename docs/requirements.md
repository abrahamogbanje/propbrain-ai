# PropBrain service requirements — draft v2

Date: 2026-11-22  
Status: Draft. Decisions marked `[DECIDE]` remain open. Customer-facing proposals in SVC-8, REP-9 and REP-10 need approval before publication.

> The prior v1 file was not present in this checkout. This v2 records the requirements and IDs explicitly supplied for this change; omitted historical rows cannot be reconstructed here. IDs supplied in the task are retained as written.

## Change log

| Date | Change |
|---|---|
| 2026-11-22 | Draft v2: automated cross-model verification, shadow-mode rollout, landing-page upload and Paddle flow, and associated security and validation requirements. |
| 2026-11-22 | Upload on landing page decided. |
| 2026-11-26 | Added PAY-3a: email intake is a documented interim until the upload backend exists. |
| 2026-11-26 | Added architecture gaps to sections 11 and 12: backend host, order-state store, page-image privacy conflict with SEC-4, and processor data terms. No requirement text changed. |

## 1. Service

| ID | Priority | Requirement |
|---|---|---|
| SVC-1 | MUST | Keep the customer promise at delivery within 48 hours after receiving a complete, readable lease. Internal target: clean orders under 2 hours from redaction confirmation; flagged orders reviewed and delivered within 24 hours. The operator confirms redaction within 30 minutes during working hours. Record order-to-delivery and confirmation-to-delivery time for every order. |
| SVC-2 | MUST | Accept English-language US residential leases of up to 30 pages, including addenda. Apply this eligibility check at upload, before payment. |
| SVC-3 | MUST | Accept text-based PDF files only at launch. Decline scans and photographed leases at upload, before payment. |
| SVC-5 | MUST | Show the customer the consent notice before upload. The notice content is referred to by WEB-9 and PAY-3. **[DECIDE: restore the exact SVC-5 notice content from v1 before launch; do not infer it.]** |
| SVC-6 | MUST | Cap intake at 10 orders per day. Raise the cap only after real processing times have been measured. |
| SVC-7 | MUST | Never deliver a report that failed an automatic check or was flagged by verification until a person has reviewed the flagged items. |
| SVC-8 | SHOULD | If a customer finds an error in a delivered report, correct it and refund that report. **Proposed customer-facing policy; needs owner approval before appearing anywhere public.** |

## 2. Report and accuracy

| ID | Priority | Requirement |
|---|---|---|
| ACC-4 | MUST | A verifier model from a different model family than the extractor checks every date and amount against the original page image. A person reviews every item the verifier flags, disagrees on, or cannot read. |
| ACC-5 | MUST | Recompute calculated dates in code. A mismatch is a flag and holds the order for review. |
| ACC-7 | MUST | Measure false-pass rate: wrong items that automation accepts. Report the rate during shadow mode and audits. |
| ACC-8 | MUST | Include seeded-error test pages with deliberately changed dates or amounts. Track whether the verifier catches each seeded error and whether automation falsely passes any wrong item. |
| REP-7 | SHOULD | The calendar file includes reminders 90, 60 and 30 days before each notice date. |
| REP-9 | SHOULD | Add a “Needs your attention” box at the top of the report with the few items the landlord must act on first, including notice dates and conflicts. **Proposed customer-facing wording/layout; needs approval before public use.** |
| REP-10 | SHOULD | Show for each item whether the second model confirmed it or a person reviewed it. **Proposed customer-facing wording/layout; needs approval before public use.** |

## 3. Shadow mode and rollout

| Phase | Requirement |
|---|---|
| Phase 1 — shadow mode | MUST run on real leases before automation delivers anything. The operator checks every item; nothing is auto-delivered. Before the first lease, copy the pass rule into `docs/validation_log.md`: at least 30 leases; zero wrong dates or amounts accepted by the pipeline; verifier flags at least 95% of the extractor’s real errors; no more than about 40% of orders flagged. Include seeded-error pages with deliberately changed dates or amounts to confirm detection. |
| Phase 2 — clean-order automation | After Phase 1 passes, auto-deliver clean orders and audit a random 1 in 5 until 100 orders have been delivered. |
| Phase 2 — scan lane | Phone-camera capture to PDF is not in launch scope. It is conditional on the Docling scan test. All scan-lane items go to human review until accuracy is measured. |

Until Phase 1 passes, the existing customer-facing “Human-checked” wording remains true and MUST NOT change.

## 4. Delivery, price and refunds

| ID | Priority | Requirement |
|---|---|---|
| WEB-1 | MUST | Keep the current public delivery promise until the VAL-6 reduction condition is met. Any later reduction changes WEB-1 and the landing page together. |
The current price and refund wording remain governed by the existing approved customer-facing materials; no such wording is changed by this requirements draft.
The existing refund policy is a full refund requested before document processing starts, and a full refund if PropBrain cannot deliver the agreed report. Paddle’s refund handling must be confirmed to match it (PAY-2).

## 5. Payment and upload flow

| ID | Priority | Status / requirement |
|---|---|---|
| PAY-1 | MUST | Take payments through Paddle as merchant of record. |
| PAY-2 | MUST | Before launch, obtain written confirmation from Paddle that Nigeria is supported for sellers and payouts work to the owner’s account; selling an automated, AI-assisted lease-summary report is allowed under its Acceptable Use Policy (including classification when a person reviews flagged items); fees; refund handling and fit with the refund policy in section 4; customer data stored; and account/website review timing. |
| PAY-3 | MUST | **DECIDED:** customers upload the lease on the landing page, not by email. Flow: consent notice (SVC-5 content) → PDF upload to private storage → automatic pre-check (type, size, no more than 30 pages, not password-protected, readable text; image-only PDFs are declined with a message explaining how to get a text PDF) → Paddle checkout with the order reference attached → payment notification starts processing. Delete unpaid uploads after 24 hours. |
| PAY-3a | MUST | **Interim, DECIDED 2026-11-26:** until the upload backend (TOOL-13) exists, leases arrive by email attachment, under the safeguards in `docs/data_handling.md`. This is temporary; PAY-3 remains the target flow. Remove this row when the upload goes live. |
| PAY-4 | MUST | WEB-4 is satisfied only when `paymentUrl` is set to the Paddle checkout link and the privacy answers are written. |

## 6. Flag triggers

Any of the following holds the order for operator review:

- The verifier disagrees or cannot read an item.
- Any automatic check fails: malformed JSON, missing quote, quote absent from the cited page, or amount/date absent from its quote.
- A calculated-date recomputation does not match.
- An item is Conflict, or a money term or date is Check.
- OCR confidence is low, or page/clause numbers do not match.
- Redaction finds unmatched rules or remaining personal details. This always stops the order.

## 7. Website

| ID | Priority | Status / requirement |
|---|---|---|
| WEB-4 | MUST | Set `paymentUrl` to the Paddle checkout link and write the privacy answers before considering this requirement satisfied. |
| WEB-6 | MUST | CHANGED: the landing page requires a small backend for lease upload, private storage, pre-checks, order references and payment notifications. |
| WEB-9 | MUST | Show the SVC-5 consent notice and record acceptance before enabling the upload control. Store the notice version and acceptance time with the order reference. |

## 8. Tools and model selection

| ID | Status | Requirement |
|---|---|---|
| TOOL-9 | To do | Run extraction and verification against the live models several times, scoring every check each time. |
| TOOL-10 | To do | Replace the current parsing approach with Docling for parsing, OCR and page images. At launch accept text-based PDFs only; decline scanned and photographed leases. Test Docling on about 10 scanned samples during shadow mode. Support scans only if page and clause numbers stay reliable. **[DECIDE: revisit scan support after the test.]** |
| TOOL-11 | To do | Add a verifier step: a different model family reads page images and returns agree/disagree/unreadable per item. |
| TOOL-12 | To do | Add routing: auto-deliver only when every automatic check passes and the verifier agrees; otherwise hold for operator review. |
| TOOL-13 | To do | Add a landing-page upload endpoint. |
| TOOL-14 | To do | Add an automatic upload pre-check step. |
| TOOL-15 | To do | Add a payment-notification handler that starts processing after payment. |

Do not mark a verifier model as selected before testing. Selection criteria: different family from Qwen; licence allows a paid service; reads page images well enough to catch misread digits; fits one L4 within the cost and time budget. Test about 20 pages, including seeded errors, and choose the model that catches the most seeded errors with the fewest false alarms.

## 9. Security and privacy

| ID | Priority | Requirement |
|---|---|---|
| SEC-4 | MUST | Keep human confirmation of the redacted text. Reconsider automating it only after 100 orders with zero redaction misses, and only with a hard stop for unmatched rules and a random audit. Automating confirmation is not part of this change. |
| SEC-5 | MUST | **[DECIDE: owner will confirm disk encryption in `docs/data_handling.md`; do not mark it confirmed.]** |
| SEC-7 | MUST | Delete originals, redacted text, JSON and page images 30 days after delivery, or earlier on request. Log each deletion without customer details. Disclose retention to customers before upload. |
| SEC-9 | MUST | Review Modal data-handling and logging terms for the plan in use; Paddle data handling; licences for Qwen 2.5 14B, the verifier model and Docling for a paid service; and the storage provider’s terms. The storage provider is not yet chosen. |
| SEC-11 | MUST | Use private storage with no public access, encryption at rest and short-lived signed links. |
| SEC-12 | MUST | Accept PDF only; enforce size and page limits and run a malware scan. |
| SEC-13 | MUST | Use random order references. Put no customer data in file names or logs. |
| SEC-14 | MUST | Delete unpaid uploads after 24 hours and all files 30 days after delivery, or earlier on request. Log each deletion without customer details. |
| SEC-15 | MUST | Limit access to the operator and pipeline; keep access logs. |
| SEC-16 | MUST | Test upload and storage endpoints with synthetic leases only. |

## 10. Validation

| ID | Priority | Requirement |
|---|---|---|
| VAL-1 | MUST | Write this rule here before the first order: 10 paid orders from strangers within 30 days of launch = pass; 3–9 = adjust offer or price and rerun; fewer than 3 = stop or change the idea. |
| VAL-4 | MUST | At least 40% of customers say they would use it or pay again. |
| VAL-6 | MUST | Record median and 90th percentile of order-to-delivery time. The public delivery promise may be reduced only after 50 delivered orders show a median under 2 hours and 90% under 6 hours; update WEB-1 and the page together then. |

## 11. Decisions still open

- SEC-5: owner confirmation of disk encryption.
- SVC-5: exact consent notice text from the absent v1 source must be restored before launch.
- TOOL-10: revisit scan support after the Docling test.
- Verifier model: select only after the specified evaluation; no model is chosen in this document.
- PAY-2: written Paddle confirmations and review of its terms before launch.
- Storage provider: select and review its terms.
- Modal/model/data-handling terms and paid-service licences: verify before approval.
- Public proposals SVC-8, REP-9 and REP-10: owner approval before publication.
- Backend host (WEB-6): choose where the upload, pre-check, payment-notification and routing code runs. It handles customer data, so it lives in the private repository, never in the public site repository. [DECIDE]
- Order-state store: choose where each order's status (paid, redacted, confirmed, flagged, delivered) and timing records are kept. [DECIDE]
- Page images versus SEC-4: ACC-4 has the verifier read the original page image, but SEC-4 and the disclosure say only redacted text goes to a model. Page images contain unredacted names and addresses. Either redact the images before the verifier sees them, or decide that the self-hosted verifier may see originals and disclose that to customers before upload. Decide before building the verifier step. [DECIDE]
- Processor terms: self-hosted models still run on a third party's infrastructure (Modal), as do storage and the backend host. SEC-9 covers reviewing each one's data terms; record the outcome here.

## 12. Open risks

- Payment provider is Paddle; seller-country support, Nigerian payouts and policy fit are unverified (PAY-2).
- False-pass risk: a wrong item both models and all checks accept reaches the customer unseen.
- Verifier independence is untested.
- Two models on one L4 may miss the two-hour internal target.
- Per-lease cost and cold-start latency are unmeasured.
- A 30-page lease with addenda may need chunking by page.
- Leases are stored before redaction; tenants’ personal data is involved; legal advice is needed on data-protection duties.
- Storage provider not yet chosen.
- The backend host and the order-state store are not chosen; the paid flow cannot run end to end until they are.
- The verifier design may send unredacted page images to a model, which conflicts with SEC-4 as written.
- Repository split: the public site repository must hold only deployable static files; operational notes (launch notes, payout and fee details) and all pipeline code stay in the private repository.

