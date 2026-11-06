#!/usr/bin/env bash
# Adds the GitHub Actions selftest workflow and the Dependabot config. Run from the repo root.
set -euo pipefail
[[ -f scripts/selftest.sh ]] || { echo "Run this from the root of your propbrain-ai repo."; exit 1; }
mkdir -p .github/workflows
cat > .github/workflows/selftest.yml <<'PB_EOF_1'
name: selftest

on:
  push:
    branches: [main]
  pull_request:
  schedule:
    - cron: "0 6 * * 1"   # every Monday 06:00 UTC
  workflow_dispatch:

permissions:
  contents: read

jobs:
  selftest:
    runs-on: ubuntu-latest
    timeout-minutes: 15
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
          cache: pip
          cache-dependency-path: requirements.txt
      - name: Install dependencies
        run: python -m pip install -r requirements.txt
      - name: Enable the repository hooks (the selftest checks they are on)
        run: bash scripts/enable_hooks.sh
      - name: Run the selftest (tools, redaction, hooks, unit tests)
        run: bash scripts/selftest.sh
PB_EOF_1
cat > .github/dependabot.yml <<'PB_EOF_2'
version: 2
updates:
  - package-ecosystem: "pip"
    directory: "/"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 3
    labels: ["dependencies"]
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 3
    labels: ["dependencies"]
PB_EOF_2
echo "Added .github/workflows/selftest.yml and .github/dependabot.yml"
echo "Next: git add .github && git commit -m \"Add CI selftest and Dependabot\" && git push"
