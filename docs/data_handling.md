# Customer data handling (fill in and keep true)

Never promise more than you actually do. Tenant names, addresses and lease terms are personal data.

## Where files live
- Order folders are OUTSIDE this repository (e.g. `~/propbrain-orders/001/`), named by random reference.
- Disk encryption on the computer holding them (FileVault / BitLocker / LUKS): [FILL: confirmed yes/no]
- No cloud-synced folders (iCloud/Dropbox/Drive) for order folders unless encrypted: [FILL]

## How customers send files
- Channel: [FILL: e.g. an upload form with access control, or email attachment]. Do not ask for files over social media DMs.
- Tell customers to redact SSNs, bank numbers and signatures first.

## Who processes the text (disclose these to customers)
- AI provider: [FILL: name, plan, whether the plan trains on inputs, retention] (re-check its terms before each launch)
- Payment provider: [FILL]
- Email provider: [FILL]
- Only redacted text goes to the AI provider. `redact.py confirm` records that a human read it.

## Retention and deletion
- Keep source files, text and JSON for [FILL: e.g. 14 days] after delivery, then delete. Provider-side copies follow their own rules; say so.
- Deletion log (no customer details): date, order ref, what was deleted. Keep it in `docs/validation_log.md`.

## If something goes wrong
- Follow section 11 of `SOP/processing_workflow.md`. Wrong recipient or public exposure: notify the customer promptly.
- Legal requirements depend on where you and your customers are. Get advice before launching beyond friends and early testers.
