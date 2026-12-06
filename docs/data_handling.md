# Customer data handling (fill in and keep true)

Never promise more than you actually do. Tenant names, addresses and lease terms are personal data.

## Where files live
- Order folders are OUTSIDE this repository (`~/propbrain-orders/001/`), named by random reference.
- Disk encryption on the computer holding them (FileVault / BitLocker / LUKS): confirmed yes
- No cloud-synced folders (iCloud/Dropbox/Drive) for order folders unless encrypted: confirmed yes

## How customers send files
- Target channel (PAY-3): upload on the website to private storage. It is not built yet.
- Interim channel until then: the customer emails the lease PDF to the business Gmail address, with the order number. This is temporary and applies only while the upload backend does not exist. Do not ask for files over social media DMs.
- Interim safeguards: tell the customer, before they send anything, which providers process the document, the retention period and how to request deletion; ask them to redact SSNs, bank numbers and signatures first; keep the mailbox private to the operator; download the PDF into the order folder outside this repository and delete the email and attachment on the retention schedule below, including from trash; never forward the lease.
- Tell customers to redact SSNs, bank numbers and signatures first.

## Who processes the text (disclose these to customers)
- AI provider: [FILL: name, plan, whether the plan trains on inputs, retention] (re-check its terms before each launch)
- Payment provider: Paddle
- Email provider: Gmail
- Only redacted text goes to the AI provider. `redact.py confirm` records that a human read it.

## Retention and deletion
- Keep source files, text and JSON for 14 days after delivery, then delete. Provider-side copies follow their own rules; say so.
- Deletion log (no customer details): date, order ref, what was deleted. Keep it in `docs/validation_log.md`.

## If something goes wrong
- Follow section 11 of `SOP/processing_workflow.md`. Wrong recipient or public exposure: notify the customer promptly.
- Legal requirements depend on where you and your customers are. Get advice before launching beyond friends and early testers.
