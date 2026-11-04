#!/usr/bin/env bash
# Runs the whole toolchain on the fictional lease. Safe: writes only to a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
PY="${PYTHON:-python3}"
[[ -x .venv/bin/python && -z "${PYTHON:-}" ]] && PY=.venv/bin/python
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "1/6 quote check: gold output against the fictional lease"
"$PY" scripts/check_quotes.py Sample_Leases/fictional_lease.txt Sample_Leases/gold_output.json

echo "2/6 score: gold output against the answer key"
"$PY" scripts/score_extraction.py Sample_Leases/expected.json Sample_Leases/gold_output.json | tail -n 3

echo "3/6 calendar file"
"$PY" scripts/make_ics.py Sample_Leases/gold_output.json "$tmp/sample.ics"
grep -q "BEGIN:VEVENT" "$tmp/sample.ics"

echo "4/6 final report build"
"$PY" scripts/build_report.py Sample_Leases/gold_output.json "$tmp/sample_report.docx" --final --sample --ref SAMPLE-001
test -s "$tmp/sample_report.docx"

echo "5/6 redaction round trip"
printf 'TENANT B => TENANT_1\n100 Example Street, Sample City, Example State 00000 => PROPERTY_1\n' > "$tmp/rules.txt"
"$PY" scripts/redact.py apply Sample_Leases/fictional_lease.txt "$tmp/rules.txt" -o "$tmp/redacted.txt" >/dev/null
! grep -q "TENANT B" "$tmp/redacted.txt"
grep -q "TENANT_1" "$tmp/redacted.txt"
"$PY" scripts/redact.py restore "$tmp/redacted.txt" "$tmp/rules.txt" -o "$tmp/restored.txt" >/dev/null
cmp -s "$tmp/restored.txt" Sample_Leases/fictional_lease.txt

echo "6/6 PDF text extraction (needs the generated PDF and pypdf)"
if [[ -f Sample_Leases/fictional_lease.pdf ]] && "$PY" -c "import pypdf" 2>/dev/null; then
  "$PY" scripts/pdf_to_text.py Sample_Leases/fictional_lease.pdf "$tmp/from_pdf.txt"
  "$PY" scripts/check_quotes.py "$tmp/from_pdf.txt" Sample_Leases/gold_output.json
else
  echo "  skipped (generate the PDF first: python3 scripts/generate_assets.py)"
fi

echo "SELFTEST PASSED"
