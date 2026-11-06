# Service scope

Decided scope for the paid test. Copy the same limits onto the landing page. Items still marked [FILL] need a decision before you take money.

## We accept
- English-language US residential leases of up to 20 pages (including addenda)
- Properties in: any US state. Summaries are based only on the document supplied. State-specific legal analysis is not included.
- Digital PDFs with selectable text: [FILL: yes / scans only if OCR is clean]

## We decline (and say so before payment)
- Commercial leases, subleases, room-rental agreements: [FILL: confirm]
- Handwritten, photographed, or badly scanned leases: [FILL: confirm]
- Leases in another language
- Anything the customer is not authorised to share
- Requests for legal advice, enforceability opinions or compliance certification

## Delivery promise
- Receive your human-checked lease report and calendar file within 48 hours after we receive your complete, readable lease.
- The clock starts when the lease is complete and readable. Missing pages or an unreadable scan stop the clock until the customer sends a usable copy; tell them right away.
- Capacity per day: [FILL: number of leases]. Stop selling when the queue is full.
- If a lease cannot be done in time: tell the customer, give a new time or refund. Never skip verification.

## State and local law
- The report covers only what the lease says. The state section is left out automatically when `state_law_topics` is empty (keep it empty for v1).
- If you add it later: a human reads the official source, fills source_url, date_checked and human_verified. The AI only names topics to look up; it never states a rule.

## Price and refunds
- Price: $19 per lease (introductory price). Treat it as a test: record who pays and who asks for a discount in docs/validation_log.md.
- Refund policy: You may request a full refund before document processing begins. If PropBrain cannot deliver the agreed report, you will receive a full refund.

## Privacy statement for customers
Before submitting a document, customers will be informed of the AI service used to assist with document processing, the personal information removed before processing, who can access their documents, how long documents are retained, and how deletion requests are handled. The actual answers go in `docs/data_handling.md` and next to the upload step.
