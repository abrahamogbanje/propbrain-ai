#!/usr/bin/env bash
# Verify that a remote is private (fail-closed). Usage: scripts/verify_private.sh [remote-name]
set -euo pipefail
cd "$(dirname "$0")/.."
. .githooks/lib.sh
remote="${1:-origin}"
url="$(git remote get-url "$remote" 2>/dev/null || true)"
if [[ -z "$url" ]]; then echo "No remote named '$remote' yet. Nothing to verify; the pre-push hook checks again before every push."; exit 0; fi
if pb_check_private "$url"; then echo "OK: $url is verified private."; else exit 1; fi
