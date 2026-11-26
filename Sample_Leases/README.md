# Sample_Leases

Only fictional, synthetic test material belongs here.

| File | What it is |
| --- | --- |
| `fictional_lease.txt` | The master text, with `[[PAGE n]]` markers. Edit this, not the PDF. |
| `fictional_lease.pdf` | Generated from the text by `scripts/generate_assets.py`. For practice with PDF extraction and OCR. |
| `expected.json` | Answer key: facts the model must get right and traps it must flag. Read by `scripts/score_extraction.py`. |
| `gold_output.json` | A correct, human-reviewed example of the JSON output. Used by `scripts/selftest.sh` and to build the sample report. |

The lease contains deliberate traps: a rent conflict with an addendum, an entry-notice clause with no time period, a renewal-notice clause that doesn't say whether notice is sent or received, an early-termination clause with no procedure, and a notices clause with no delivery method. It also has no returned-payment fee, which a model must not invent.

Never put real customer leases, screenshots or reports in this folder. The fictional lease is not a valid lease form and must never be used in a real tenancy.
