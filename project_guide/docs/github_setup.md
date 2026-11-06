# GitHub setup guide

## 1. Before you start

- Turn on two-factor authentication on your GitHub account (Settings > Password and authentication).
- This project touches tenant details. The repository should be **private**.

## 2. Create the repository

On github.com choose New repository, then:

- **Name:** `propbrain-ai` (or similar, lowercase with hyphens)
- **Description:** "Validation experiment: human-checked lease reports for small landlords"
- **Visibility:** Private
- **README, .gitignore, license:** leave all three off; `setup_propbrain_v2.sh` writes them

Command-line alternative: `gh repo create propbrain-ai --private --clone`

## 3. Clone it

```bash
git clone git@github.com:YOUR-USERNAME/propbrain-ai.git
cd propbrain-ai
```

SSH needs a key added under Settings > SSH and GPG keys. For HTTPS, sign in with `gh auth login`.

## 4. Run the setup script

```bash
bash ../setup_propbrain_v2.sh --install
```

Adjust the path to where you saved the script. `--install` creates `.venv`, installs the packages, builds the sample assets and runs the self-test. Without it, the script builds the assets only if the packages are already installed. On a recent macOS or Linux, a plain `pip install` often fails outside a virtual environment, which is why `--install` uses one.

## 5. Check that private data cannot be committed

```bash
touch Customer_Reports/test.pdf lease.json calendar.ics
git check-ignore -v Customer_Reports/test.pdf lease.json calendar.ics   # each should print a rule
git status                                                              # none of them may be listed
rm Customer_Reports/test.pdf lease.json calendar.ics
```

## 6. First commit and push

```bash
git add .
git status          # read the whole list before committing
git commit -m "Add PropBrain validation kit"
git branch -M main
git push -u origin main
```

The pre-commit hook will refuse the commit if a customer-data path, calendar file, API-key-like string or SSN-like number is staged.

## 7. Repository settings worth five minutes

- Settings > General: confirm Visibility says Private.
- Settings > Code security: turn on any secret scanning and push protection your plan offers.
- Settings > Collaborators: add nobody who does not need access.

## 8. Working habits

- Small commits with plain messages.
- Never commit real leases, outputs, reports, calendar files or API keys. Use environment variables for keys.
- Deleting a file in a later commit does not remove it from history. If private data is committed, stop, rotate any exposed keys, and remove it from history (for example with `git filter-repo`) before anyone else clones. If unsure, delete the repository and recreate it.
- Tag prompt versions that scored well: `git tag prompt-v0.1 && git push --tags`.

<!-- propbrain-v2.1 -->
## v2.1: hooks and privacy checks

- Git does **not** copy hooks when you clone. In every clone run: `bash scripts/enable_hooks.sh` (the selftest fails if you forget).
- `pre-commit` blocks customer paths, document/image/data files outside an allow-list, lease page markers, API keys and SSN-like numbers.
- `pre-push` verifies the remote is **private** (fail-closed: if it cannot tell, it blocks) and re-checks every commit being pushed, which also catches `git commit --no-verify`.
- Check by hand any time: `bash scripts/verify_private.sh`.
- Non-GitHub remote you are sure is private: `git config propbrain.privateConfirmed <remote-url>`.
- Knowingly pushing a public repo (no customer data, ever): `git config propbrain.allowPublic true`.
