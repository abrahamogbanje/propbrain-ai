"""Shared structure and evidence rules for the lease JSON. No third-party packages.

validate(d)          -> list of structure problems (types, enums, dates, ids)
evidence_problems(d) -> list of evidence problems (quotes missing, amounts/dates not in the quote ...)
load_json(path)      -> parsed JSON, or exits with a plain-English message (never a traceback)

These checks catch sloppy or invented output. They do NOT prove that a date or amount is
right: a human still checks every item against the lease.
"""
import json
import re
import sys
from datetime import date

STATUSES = {"stated", "calculated", "check", "not_found", "conflict"}
LEASE_TYPES = {"fixed_term", "month_to_month", "other", None}
FLAG_TYPES = {"unclear", "unusual", "missing", "conflict"}
SECTIONS = ("key_dates", "money_terms", "landlord_tasks")
MONTHS = ["january", "february", "march", "april", "may", "june", "july", "august",
          "september", "october", "november", "december"]


def load_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        sys.exit(f"ERROR: file not found: {path}")
    except json.JSONDecodeError as e:
        sys.exit(f"ERROR: {path} is not valid JSON ({e.msg} at line {e.lineno}, column {e.colno}). "
                 "If the AI reply was cut off, ask it to continue or run it again.")
    except UnicodeDecodeError:
        sys.exit(f"ERROR: {path} is not UTF-8 text")
    if not isinstance(data, dict):
        sys.exit(f"ERROR: {path}: the top level must be a JSON object")
    return data


def _iso(v):
    if not isinstance(v, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
        return False
    try:
        date.fromisoformat(v)
        return True
    except ValueError:
        return False


def _is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def _is_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def validate(d):
    p = []
    if not isinstance(d, dict):
        return ["top level is not an object"]
    doc = d.get("document")
    if not isinstance(doc, dict):
        p.append("document: missing or not an object")
        doc = {}
    else:
        pr = doc.get("pages_received")
        if not _is_int(pr) or pr < 1:
            p.append("document.pages_received must be a whole number of at least 1")
        if doc.get("lease_type") not in LEASE_TYPES:
            p.append(f"document.lease_type '{doc.get('lease_type')}' is not one of fixed_term, month_to_month, other, null")
        for k in ("start_date", "end_date"):
            if doc.get(k) is not None and not _iso(doc[k]):
                p.append(f"document.{k} '{doc[k]}' is not a real YYYY-MM-DD date")
        si = doc.get("scan_issues", [])
        if not isinstance(si, list):
            p.append("document.scan_issues must be a list")
        else:
            for i, s in enumerate(si):
                if not isinstance(s, dict) or not _is_int(s.get("page")):
                    p.append(f"document.scan_issues[{i}] needs a whole-number page")
    for sec in SECTIONS + ("flags", "state_law_topics"):
        if sec in d and not isinstance(d[sec], list):
            p.append(f"{sec} must be a list")
        elif sec not in d:
            p.append(f"{sec}: missing (use an empty list [] if there is nothing)")
    if "reviewer_questions" in d and not isinstance(d["reviewer_questions"], list):
        p.append("reviewer_questions must be a list")
    for sec in SECTIONS:
        seen = set()
        for i, it in enumerate(d.get(sec) or []):
            where = f"{sec}[{i}]"
            if not isinstance(it, dict):
                p.append(f"{where} is not an object")
                continue
            iid = it.get("id")
            if not isinstance(iid, str) or not iid:
                p.append(f"{where}: id missing")
            elif iid in seen:
                p.append(f"{where}: duplicate id '{iid}'")
            else:
                seen.add(iid)
            if it.get("status") not in STATUSES:
                p.append(f"{where} ({iid}): status '{it.get('status')}' is not one of {sorted(STATUSES)}")
            s = it.get("source")
            if s is not None and not isinstance(s, dict):
                p.append(f"{where} ({iid}): source must be an object or null")
            elif isinstance(s, dict) and s.get("page") is not None and not _is_int(s.get("page")):
                p.append(f"{where} ({iid}): source.page must be a whole number")
            if sec == "key_dates":
                if it.get("date") is not None and not _iso(it["date"]):
                    p.append(f"{where} ({iid}): date '{it.get('date')}' is not a real YYYY-MM-DD date")
                cal = it.get("calendar")
                if cal is not None and not isinstance(cal, dict):
                    p.append(f"{where} ({iid}): calendar must be an object")
                elif isinstance(cal, dict):
                    r = cal.get("reminder_days_before")
                    if r is not None and (not _is_int(r) or r < 0):
                        p.append(f"{where} ({iid}): calendar.reminder_days_before must be a whole number or null")
            if sec == "money_terms":
                a = it.get("amount_usd")
                if a is not None and (not _is_num(a) or a < 0):
                    p.append(f"{where} ({iid}): amount_usd must be a non-negative number or null (not text like \"$1,500\")")
    for i, fl in enumerate(d.get("flags") or []):
        if not isinstance(fl, dict):
            p.append(f"flags[{i}] is not an object")
        elif fl.get("type") not in FLAG_TYPES:
            p.append(f"flags[{i}]: type '{fl.get('type')}' is not one of {sorted(FLAG_TYPES)}")
    for i, t in enumerate(d.get("state_law_topics") or []):
        if not isinstance(t, dict) or not t.get("topic"):
            p.append(f"state_law_topics[{i}]: needs a topic")
    return p


# ---------- evidence ----------
def _words(s):
    return len(re.findall(r"\S+", s or ""))


def _norm(s):
    return re.sub(r"\s+", " ", (s or "").replace("’", "'").replace("“", '"').replace("”", '"')).lower()


def money_in_text(amount, text):
    if amount is None:
        return True
    t = text.replace(" ", "")
    forms = set()
    if float(amount).is_integer():
        n = int(amount)
        forms |= {f"{n:,}", str(n), f"{n:,}.00", f"{n}.00"}
    else:
        forms |= {f"{amount:,.2f}", f"{amount:.2f}"}
    return any(re.search(r"(?<![\d,.])" + re.escape(f) + r"(?![\d]|,\d)", t) for f in forms)


def date_in_text(iso, text):
    y, m, dd = (int(x) for x in iso.split("-"))
    t = _norm(text)
    if iso in t:
        return True
    mon = MONTHS[m - 1]
    mon_re = f"(?:{mon}|{mon[:3]}\\.?)"
    day_re = f"0?{dd}(?:st|nd|rd|th)?"
    yr = f"(?:{y}|{y % 100:02d})"
    pats = [
        rf"\b{mon_re}\s+{day_re}\s*,?\s*{y}\b",
        rf"\b{day_re}\s+(?:of\s+)?{mon_re}\s*,?\s*{y}\b",
        rf"\b0?{m}[/.-]0?{dd}[/.-]{yr}\b",
    ]
    return any(re.search(p, t) for p in pats)


def evidence_problems(d):
    p = []
    doc = d.get("document") or {}
    received = doc.get("pages_received")
    scan_pages = {s.get("page") for s in (doc.get("scan_issues") or []) if isinstance(s, dict)}

    def check_source(where, it, need_quote):
        s = it.get("source") or {}
        q, page = s.get("quote"), s.get("page")
        if need_quote and (not q or page is None):
            p.append(f"{where}: needs source.page and source.quote")
            return None
        if q:
            n = _words(q)
            if n < 3:
                p.append(f"{where}: quote is too short ({n} words); copy a full phrase")
            elif n > 25:
                p.append(f"{where}: quote is too long ({n} words); keep it to the key sentence (max 25)")
            if _is_int(page) and _is_int(received) and not 1 <= page <= received:
                p.append(f"{where}: cites page {page} but only {received} page(s) were received")
        return q

    for sec in SECTIONS:
        for it in d.get(sec) or []:
            if not isinstance(it, dict):
                continue
            where = f"{sec} '{it.get('id')}'"
            st = it.get("status")
            q = check_source(where, it, st in ("stated", "calculated", "conflict"))
            if st == "not_found":
                if it.get("date") is not None or it.get("amount_usd") is not None:
                    p.append(f"{where}: status not_found but a value is filled in")
            if sec == "money_terms" and q and st in ("stated", "conflict") and not money_in_text(it.get("amount_usd"), q):
                p.append(f"{where}: amount {it.get('amount_usd')} does not appear in the quote")
            if sec == "key_dates":
                if q and st in ("stated", "conflict") and it.get("date") and not date_in_text(it["date"], q):
                    p.append(f"{where}: date {it['date']} does not appear in the quote")
                if st == "calculated" and not it.get("calculation"):
                    p.append(f"{where}: calculated date needs a 'calculation' explaining how it was worked out")
                cal = it.get("calendar") or {}
                if cal.get("include") and not it.get("date"):
                    p.append(f"{where}: calendar.include is true but there is no date")
            if st == "conflict" and not any(f.get("type") == "conflict" for f in d.get("flags") or [] if isinstance(f, dict)):
                p.append(f"{where}: status conflict but there is no flag of type 'conflict'")
    for i, fl in enumerate(d.get("flags") or []):
        if not isinstance(fl, dict):
            continue
        if fl.get("type") in ("unclear", "unusual", "conflict"):
            s = fl.get("source") or {}
            if not s.get("quote") and s.get("page") not in scan_pages:
                p.append(f"flags[{i}] ({fl.get('type')}): needs a source quote (or cite a page listed in scan_issues)")
            else:
                check_source(f"flags[{i}]", fl, False)
    return p
