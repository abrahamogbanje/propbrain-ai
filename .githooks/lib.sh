# Shared checks for the pre-commit and pre-push hooks (bash 3.2 compatible).
# Test switches: PROPBRAIN_NO_GH=1 (ignore the gh CLI), PROPBRAIN_API_BASE (GitHub API URL).

PB_ALLOW_FILES="Sample_Leases/fictional_lease.pdf
Report_Template/sample_report.docx
Sample_Leases/expected.json
Sample_Leases/gold_output.json
Extraction/blank_output.json
Extraction/verification_checklist.csv"

# pb_path_reason PATH -> prints why the path must not be committed; returns 0 if blocked.
pb_path_reason() {
  local f="$1" lower
  lower="$(printf '%s' "$f" | tr '[:upper:]' '[:lower:]')"
  case "$f" in
    Customer_Reports/.gitkeep) return 1 ;;
  esac
  if grep -Fxq -- "$f" <<< "$PB_ALLOW_FILES"; then return 1; fi
  case "$lower" in
    customer_reports/*|*.customer.*|*.lease.txt|*.redactions.txt|*.redacted.txt|private_data/*|customer_uploads/*|uploads/*|orders/*)
      echo "customer-data location"; return 0 ;;
    *.confirmed|*.upgrade_backup/*|.upgrade_backup/*)
      echo "redaction confirmation / backup file"; return 0 ;;
    *.ics)
      echo "calendar files can contain property details"; return 0 ;;
    *.pdf|*.doc|*.docx|*.rtf|*.odt|*.xls|*.xlsx|*.csv|*.json|*.png|*.jpg|*.jpeg|*.heic|*.gif|*.tif|*.tiff|*.zip)
      echo "document/image/data file outside the allow-list (edit PB_ALLOW_FILES in .githooks/lib.sh only for synthetic files)"; return 0 ;;
  esac
  return 1
}

# pb_check_paths: reads paths on stdin, prints BLOCKED lines, returns 1 if any.
pb_check_paths() {
  local bad=0 f why
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    if why="$(pb_path_reason "$f")"; then echo "BLOCKED: $f ($why)"; bad=1; fi
  done
  return $bad
}

# pb_check_diff: reads a unified diff (-U0) on stdin, prints BLOCKED/WARNING lines, returns 1 if blocked.
pb_check_diff() {
  local diff added emails bad=0 f
  diff="$(cat)"
  added="$(grep '^+' <<< "$diff" | grep -v '^+++' || true)"
  if grep -Eq '(sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{30,}|ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----)' <<< "$added"; then
    echo "BLOCKED: added lines look like an API key or private key"; bad=1
  fi
  if grep -Eq '(^|[^0-9])[0-9]{3}-[0-9]{2}-[0-9]{4}([^0-9]|$)' <<< "$added"; then
    echo "BLOCKED: added lines contain an SSN-like number"; bad=1
  fi
  # a whole line that is only a page marker means pasted lease text (the fictional lease is the one exception)
  f="$(awk '/^\+\+\+ /{file=$0; sub(/^\+\+\+ (b\/)?/,"",file)} /^\+\[\[PAGE [0-9]+\]\]$/{ if (file != "Sample_Leases/fictional_lease.txt") print file }' <<< "$diff" | sort -u)"
  if [[ -n "$f" ]]; then
    while IFS= read -r x; do echo "BLOCKED: $x contains lease page markers (looks like extracted lease text)"; done <<< "$f"
    bad=1
  fi
  emails="$(sed 's/^+//' <<< "$added" | grep -Eo '[A-Za-z][A-Za-z0-9._%+-]*@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' || true)"
  if [[ -n "$emails" ]] && grep -Evi '@(example\.(com|org|net)|users\.noreply\.github\.com|github\.com)$|^noreply@' <<< "$emails" >/dev/null; then
    echo "WARNING: added lines contain an email address; make sure it is not a customer's"
  fi
  return $bad
}

# pb_parse_github URL -> prints "owner repo" or returns 1
pb_parse_github() {
  local u="$1" rest
  case "$u" in
    https://github.com/*|http://github.com/*) rest="${u#*://github.com/}" ;;
    git@github.com:*) rest="${u#git@github.com:}" ;;
    ssh://git@github.com/*) rest="${u#ssh://git@github.com/}" ;;
    *) return 1 ;;
  esac
  rest="${rest%/}"; rest="${rest%.git}"
  case "$rest" in */*/*|""|/*|*/) return 1 ;; esac
  case "$rest" in */*) ;; *) return 1 ;; esac
  echo "${rest%%/*} ${rest#*/}"
}

# pb_check_private URL: fail-closed. Returns 0 only when the remote is verified private
# (or you confirmed it yourself for a non-GitHub host). Reason goes to stderr.
pb_check_private() {
  local url="$1" ownerrepo owner repo vis code api
  if [[ "$(git config --get propbrain.allowPublic || true)" == "true" ]]; then
    echo "NOTE: propbrain.allowPublic=true, skipping the private-repository check" >&2; return 0
  fi
  if ! ownerrepo="$(pb_parse_github "$url")"; then
    if [[ "$(git config --get propbrain.privateConfirmed || true)" == "$url" ]]; then return 0; fi
    echo "BLOCKED: cannot verify that '$url' is private (not a recognised GitHub URL)." >&2
    echo "  If you are certain it is private: git config propbrain.privateConfirmed '$url'" >&2
    return 1
  fi
  owner="${ownerrepo%% *}"; repo="${ownerrepo#* }"
  if [[ -z "${PROPBRAIN_NO_GH:-}" ]] && command -v gh >/dev/null 2>&1; then
    if vis="$(gh repo view "$owner/$repo" --json visibility -q .visibility 2>/dev/null)" && [[ -n "$vis" ]]; then
      case "$vis" in
        PRIVATE) return 0 ;;
        *) echo "BLOCKED: $owner/$repo is $vis on GitHub. Make it private first (Settings > Danger Zone)." >&2; return 1 ;;
      esac
    fi
  fi
  if ! command -v curl >/dev/null 2>&1; then
    echo "BLOCKED: cannot verify privacy (no gh login and no curl)." >&2; return 1
  fi
  api="${PROPBRAIN_API_BASE:-https://api.github.com}"
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 -H 'Accept: application/vnd.github+json' "$api/repos/$owner/$repo" 2>/dev/null || true)"
  case "$code" in
    200) echo "BLOCKED: $owner/$repo is PUBLIC (anyone can read it without logging in). Make it private first." >&2; return 1 ;;
    404) return 0 ;;   # an anonymous 404 for a repo you can push to means it is private
    *) echo "BLOCKED: could not verify that $owner/$repo is private (HTTP '${code:-none}'). Run 'gh auth login' or check your network, then retry." >&2; return 1 ;;
  esac
}
