#!/usr/bin/env python3
"""Turn key_dates marked calendar.include into an .ics calendar file with reminders.

Usage: python3 scripts/make_ics.py lease.json calendar.ics

Recurring items (such as monthly rent) have no date and are skipped; add them by hand as
repeating events if the customer wants them. Items that are not "stated" or "calculated"
produce a warning, because the date they carry still needs the reviewer's note.
Import the file into a test calendar before sending it.
"""
import os
import re
import sys
import uuid
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lease_schema as L  # noqa: E402

if len(sys.argv) != 3:
    sys.exit("Usage: make_ics.py lease.json calendar.ics")

data = L.load_json(sys.argv[1])
_probs = L.validate(data)
if _probs:
    sys.exit("ERROR: the JSON has structure problems (run check_quotes.py): " + "; ".join(_probs[:3]))
label = (data.get("document") or {}).get("property_label") or "Rental"


def esc(s):
    return re.sub(r"([\\;,])", r"\\\1", str(s)).replace("\n", "\\n")


stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//PropBrain//Lease Report//EN", "CALSCALE:GREGORIAN"]
count = 0

for kd in data.get("key_dates", []):
    cal = kd.get("calendar") or {}
    if not cal.get("include") or not kd.get("date"):
        continue
    if kd.get("status") not in ("stated", "calculated"):
        print(f"WARNING: '{kd.get('label')}' has status '{kd.get('status')}'. Make sure its reviewer_note explains the date.")
    d = date.fromisoformat(kd["date"])
    src = kd.get("source") or {}
    desc = f'{kd.get("what_happens", "")} (Source: clause {src.get("clause")}, page {src.get("page")}. Status: {kd.get("status")}.)'
    if kd.get("reviewer_note"):
        desc += f' Note: {kd["reviewer_note"]}'
    lines += [
        "BEGIN:VEVENT",
        f"UID:{uuid.uuid4()}@propbrain",
        f"DTSTAMP:{stamp}",
        f"DTSTART;VALUE=DATE:{d:%Y%m%d}",
        f"DTEND;VALUE=DATE:{d + timedelta(days=1):%Y%m%d}",
        f"SUMMARY:{esc(label + ': ' + kd['label'])}",
        f"DESCRIPTION:{esc(desc)}",
    ]
    days = cal.get("reminder_days_before")
    if days:
        lines += ["BEGIN:VALARM", "ACTION:DISPLAY", f"DESCRIPTION:{esc(kd['label'])}", f"TRIGGER:-P{int(days)}D", "END:VALARM"]
    lines.append("END:VEVENT")
    count += 1

lines.append("END:VCALENDAR")
with open(sys.argv[2], "w", newline="", encoding="utf-8") as f:
    f.write("\r\n".join(lines) + "\r\n")
print(f"Wrote {sys.argv[2]} with {count} event(s).")
