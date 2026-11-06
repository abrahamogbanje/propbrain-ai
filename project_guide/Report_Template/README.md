# Report_Template

The report is built from the checked JSON by `scripts/build_report.py`, so there is one master template: the code. `sample_report.docx` is generated from the fictional lease (run `python3 scripts/generate_assets.py`); open it in Word or Google Docs to see the layout, and use it as your landing-page screenshot.

## Design rules

- **Short.** Aim for two pages. Deadlines come first because they are what the customer pays for.
- **Every row names its source:** clause and PDF page, so the landlord can check it in seconds.
- **Every item carries a label:** Stated, Calculated, Check, Conflict or Not found.
- **"Not found" beats a guess.** A visible gap builds more trust than a confident wrong date.
- **Lease content and state law stay apart.** The state section only lists topics to verify and the official source a human checked.
- **Drafts cannot be sent by accident.** Without `--final` the report carries a DRAFT banner. With `--final` it refuses to build until the human review fields, state topics and reviewer notes are filled in.

## Changing the layout

Edit `scripts/build_report.py`. After any change, run `bash scripts/selftest.sh` and open the generated sample report.
