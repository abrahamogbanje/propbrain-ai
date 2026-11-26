#!/usr/bin/env bash
# Git hooks are NOT copied by git clone. Run this once in every clone.
set -euo pipefail
cd "$(dirname "$0")/.."
git rev-parse --git-dir >/dev/null 2>&1 || { echo "Not a git repository."; exit 1; }
chmod +x .githooks/pre-commit .githooks/pre-push scripts/*.sh
git config core.hooksPath .githooks
echo "Hooks enabled: core.hooksPath=$(git config core.hooksPath)"
