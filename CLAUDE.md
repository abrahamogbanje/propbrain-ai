# Rules for working in this repository

This repo holds tools for a lease-report service. It contains synthetic data only. Real customer files live outside it and must never be read, copied or committed.

## Always
- Work on a branch and open a pull request. Never push to main.
- Run `bash scripts/selftest.sh` before proposing any change. If it fails, fix the cause or report it. Do not weaken a test to make it pass.
- Keep changes small and say what changed and why.

## Never, without asking me first
- Edit `.githooks/`, `PB_ALLOW_FILES`, `.gitignore`, or any privacy or redaction check.
- Change legal wording, price, delivery time, refund or privacy text in Landing_Page/ or docs/.
- Add real names, addresses, lease text, API keys or customer data anywhere.
- Use `--no-verify`, `--accept-residual`, `--allow-unmatched`, or `git config propbrain.allowPublic`.
- Read or write outside this repository folder.

## Facts to keep consistent
- Price $19 per lease (introductory), delivery within 48 hours after a complete, readable lease, English-language US residential leases up to 30 pages, no state-specific legal analysis.
- The service summarizes what the lease says. It does not give legal advice.
