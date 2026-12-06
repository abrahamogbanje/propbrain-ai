# Extraction

| File | Use |
| --- | --- |
| `system_prompt.txt` | Paste into the system or instructions field of your AI tool |
| `message_template.txt` | Your message each time; fill the {{placeholders}} |
| `verification_checklist.csv` | Human checklist; open in Excel or Google Sheets, copy one per order |

## Before text goes to an AI

1. Convert the lease to text with page markers: `python3 scripts/pdf_to_text.py lease.pdf lease.txt`. The script warns about pages with little or no text, which usually means a scan needing OCR (OCRmyPDF is free).
2. Remove personal details. Make a rules file with one `find => TOKEN` per line:

   ```text
   # lease.redactions.txt  (never commit this file)
   Jane Smith => LANDLORD_1
   John Doe => TENANT_1
   12 Oak Lane, Springfield => PROPERTY_1
   ```

   Then run `python3 scripts/redact.py apply lease.txt lease.redactions.txt -o lease.redacted.txt`. It also warns about emails, phone numbers, SSN-like numbers and long digit strings it did not remove. Read the redacted text yourself before sending it.
3. Check the AI provider's current data-use terms for the product you use. Prefer a setting or plan where your content is not used to train models, and write what you actually do on the landing page.

## After the AI answers

Save the JSON, then follow `SOP/processing_workflow.md`. Always run `check_quotes.py` against the same redacted text you sent. It catches invented text and wrong page numbers, but not misread numbers: you still check every date and amount against the original page.

## Running the prompt through an API

`scripts/run_extraction.py` automates the manual steps above for the fictional lease. It sends the system prompt and message template to an OpenAI-compatible chat API, checks the reply with the same rules as `check_quotes.py`, asks once more if the reply is invalid, scores the result with `score_extraction.py --raw`, times each call, and writes `summary.md`.

```bash
cp .env.example .env        # then fill in LLM_API_KEY, LLM_MODEL and LLM_BASE_URL (never commit .env)
python3 scripts/run_extraction.py Sample_Leases/fictional_lease.txt --runs 3
```

It refuses any input that is not inside `Sample_Leases/` or a redacted file confirmed with `redact.py confirm`, so real lease text cannot be sent by accident. Quote the numbers from `summary.md` as measured results for the fictional lease only. They say nothing about real leases.

## Improving the prompt

Score every change against the fictional lease so you can see whether it got better or worse:

```bash
python3 scripts/score_extraction.py Sample_Leases/expected.json your_output.json --raw
```

Run it three times on the same lease. If results differ between runs, treat the prompt as unreliable until they match.

<!-- propbrain-v2.1 -->
## v2.1 notes

- `Extraction/blank_output.json` is an empty, valid skeleton for the manual route (`SOP/manual_fallback.md`).
- Rules enforced by `scripts/lease_schema.py`: stated/calculated/conflict items need `source.page` and a 3-25 word `source.quote`; money amounts and dates must appear in the quote; `not_found` items stay empty; calculated dates need a `calculation`; any `conflict` item needs a `conflict` flag.
