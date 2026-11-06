#!/usr/bin/env bash
# Runs the whole toolchain on the fictional lease. Safe: writes only to a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
PY="${PYTHON:-python3}"
[[ -x .venv/bin/python && -z "${PYTHON:-}" ]] && PY=.venv/bin/python
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "1/9 git hooks are switched on in this clone"
if git rev-parse --git-dir >/dev/null 2>&1; then
  if [[ "$(git config --get core.hooksPath || true)" != ".githooks" ]]; then
    echo "  FAIL: hooks are not enabled here (git does not copy them on clone). Run: bash scripts/enable_hooks.sh"; exit 1
  fi
else
  echo "  skipped (not a git repository)"
fi

echo "2/9 quote and evidence check: gold output against the fictional lease"
"$PY" scripts/check_quotes.py Sample_Leases/fictional_lease.txt Sample_Leases/gold_output.json

echo "3/9 score: gold output against the answer key"
"$PY" scripts/score_extraction.py Sample_Leases/expected.json Sample_Leases/gold_output.json | tail -n 3

echo "4/9 calendar file"
"$PY" scripts/make_ics.py Sample_Leases/gold_output.json "$tmp/sample.ics"
grep -q "BEGIN:VEVENT" "$tmp/sample.ics"

echo "5/9 final report build (sample mode)"
"$PY" scripts/build_report.py Sample_Leases/gold_output.json "$tmp/sample_report.docx" --final --sample --ref SAMPLE-001
test -s "$tmp/sample_report.docx"
if "$PY" scripts/build_report.py Sample_Leases/gold_output.json "$tmp/refused.docx" --final >/dev/null 2>&1; then
  echo "  FAIL: a final report was built without --lease-text"; exit 1
fi
test ! -e "$tmp/refused.docx"

echo "6/9 redaction: apply, confirm, status, restore"
printf 'TENANT B => TENANT_1\n100 Example Street, Sample City, Example State 00000 => PROPERTY_1\n' > "$tmp/rules.txt"
"$PY" scripts/redact.py apply Sample_Leases/fictional_lease.txt "$tmp/rules.txt" -o "$tmp/lease.redacted.txt" >/dev/null
! grep -q "TENANT B" "$tmp/lease.redacted.txt"
grep -q "TENANT_1" "$tmp/lease.redacted.txt"
if "$PY" scripts/redact.py status "$tmp/lease.redacted.txt" >/dev/null; then echo "  FAIL: unconfirmed file reported as confirmed"; exit 1; fi
"$PY" scripts/redact.py confirm "$tmp/lease.redacted.txt" --by selftest --yes >/dev/null
"$PY" scripts/redact.py status "$tmp/lease.redacted.txt" >/dev/null
"$PY" scripts/redact.py restore "$tmp/lease.redacted.txt" "$tmp/rules.txt" -o "$tmp/restored.txt" >/dev/null
cmp -s "$tmp/restored.txt" Sample_Leases/fictional_lease.txt
printf 'NOBODY HERE => X\n' > "$tmp/bad_rules.txt"
if "$PY" scripts/redact.py apply Sample_Leases/fictional_lease.txt "$tmp/bad_rules.txt" -o "$tmp/should_not_exist.txt" >/dev/null; then
  echo "  FAIL: redaction accepted a rule that matched nothing"; exit 1
fi
test ! -e "$tmp/should_not_exist.txt"

echo "7/9 PDF text extraction (needs the generated PDF and pypdf)"
if [[ -f Sample_Leases/fictional_lease.pdf ]] && "$PY" -c "import pypdf" 2>/dev/null; then
  "$PY" scripts/pdf_to_text.py Sample_Leases/fictional_lease.pdf "$tmp/from_pdf.txt"
  "$PY" scripts/check_quotes.py "$tmp/from_pdf.txt" Sample_Leases/gold_output.json
else
  echo "  skipped (generate the PDF first: python3 scripts/generate_assets.py)"
fi

echo "8/9 blank skeleton is valid"
"$PY" -c "import sys; sys.path.insert(0,'scripts'); import lease_schema as L; d=L.load_json('Extraction/blank_output.json'); assert not L.validate(d), L.validate(d)"

echo "9/9 unit tests (malformed JSON, evidence rules, redaction, PDFs, hooks)"
"$PY" -W ignore -m unittest discover -s tests

echo "SELFTEST PASSED"
