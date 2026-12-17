# AGENTS.md - rds-backup-compliance

Notes for coding agents (and people) changing this repository. Owner: Manideep Grandhi.

## What this repo is

`rds_backup_compliance_report.sh` (currently v1.14.0) checks whether Aurora clusters and standalone RDS instances keep the backups the policy asks for (daily automated, weekly / monthly / yearly AWS Backup points) and writes a report in HTML, CSV, text or JSON, plus an optional summary e-mail.

- **Read-only.** It only makes read-only AWS CLI calls (`sts get-caller-identity`, `iam list-account-aliases`, `ec2 describe-regions`, `rds describe-*`, `backup list-*`). It never connects to a database and never changes anything in AWS.
- Bash 4.4+, `jq` and AWS CLI v2. It is meant for AWS CloudShell / a Linux jump box; `--merge` also works offline in Git Bash.
- All settings live in one file, `rds_backup_compliance_report.conf`. The script and `lib/` hold no setting values.

## Repository layout

| Path | What it owns |
|---|---|
| `rds_backup_compliance_report.sh` | Entry point: CLI parsing, conf and exceptions loading (`load_config`, `load_exceptions`), AWS calls (`awsc`, `scan_region`, `scan_profile`), output files, e-mail sending, `--merge`, `--check-config`. Version in `SCRIPT_VERSION` (line 50). |
| `rds_backup_compliance_report.conf` | The one settings file (key=value; every key required unless marked optional). |
| `compliance_exceptions.conf` | Approved exceptions, 5 fields per line: `account_id \| identifier \| scope \| expires \| reason`. Ships comments-only (exceptions off). |
| `lib/collect.jq` | Raw `describe-*` / `list-*` output of one account + region -> resources, orphans, existing IDs. |
| `lib/merge.jq` | `--merge`: combines `--save-data` files; newest collection per account wins. |
| `lib/backup.jq` | Compliance evaluation (schedule / counts modes, DUE / NOT YET DUE, exceptions via `exc_apply`) and rendering of text, CSV, JSON and the HTML shell. |
| `lib/backup_page.js` | Interactive HTML report: Compliance and Backups tabs, filters, cards, Export CSV, row batches. |
| `lib/alert_email.jq` | Alert e-mail body (HTML + plain-text fallback): What to do box, DUE SERVERS table, NON-COMPLIANT table, exceptions box. |
| `docs/rds_compliance_simulator.html` | Offline simulator of how a server is marked (tabs: simulator, Settings reference, Run examples). |
| `docs/rds_code_walkthrough.html` | Step-by-step walk through the code and files that run. |
| `docs/compliance_tab.png` | Screenshot used by the README. |
| `README.md` | Overview, quick start, statuses, most-used settings; "What's new" table at the bottom. |
| `REFERENCE.md` | Full reference: policy, outputs, settings, e-mail, exceptions, permissions, tests. |
| `EXAMPLES.md` | Usage examples with sample output. |
| `samples/` | Sample HTML / CSV / text output (fake account `111111111111`). |
| `tests/run_tests.sh` | Full Linux test suite against the mock AWS CLI. |
| `tests/mock/aws` | Mock `aws` (Python, no network). Scenarios via `MOCK_SCENARIO` (fleet, backupdeny, globaldeny, snapdeny, empty, ...) and extra servers via `MOCK_EXTRA` (shop_rerun, due_rules, today_new, exc_types). |
| `tests/browser_*.js`, `tests/xss_check.js`, `tests/link_check.js` | Headless Chrome checks of the HTML report, exceptions UI, speed and the simulator (need node, `puppeteer-core`, Chrome). |
| `tests/simulator_parity.js` | Checks the simulator gives the same result as the real script. |
| `tests/check_csv_excel.py`, `tests/check_alert_mime.py`, `tests/validate_cli.py`, `tests/page_data.*`, `tests/legacy_norm.py` | CSV Excel-safety, e-mail MIME, AWS CLI field names, page data and older-format checks. |
| `.github/workflows/release.yml` | On a `v*` tag: builds `rds-backup-compliance.zip` + `.sha256` and publishes the GitHub release. |
| `.github/workflows/pages.yml` | Builds the old "What's new" Pages site. Do not extend it. |
| `CHANGELOG.md`, `whats-new/` | Older release notes and Pages source. Leave them unchanged. |

The release zip holds only runtime files: the script, `lib/`, README, REFERENCE, EXAMPLES and the two `.conf` files.

## Architecture and data flow

1. **Settings:** `rds_backup_compliance_report.conf` (or `--config FILE`) is read; CLI options override it for one run. `compliance_exceptions.conf` (or `--exceptions FILE`) is read and checked by `load_exceptions`.
2. **Collect:** for each profile and region, read-only AWS CLI calls list clusters, instances, global clusters, snapshots and AWS Backup recovery points. `lib/collect.jq` turns them into one data document per account.
3. **Evaluate:** `lib/backup.jq` applies the daily / weekly / monthly / yearly rules from the conf, works out the status (COMPLIANT, NON-COMPLIANT, NOT YET DUE, UNKNOWN) and applies exceptions (`exc_apply`).
4. **Render:** the same evaluated rows feed every output:
   - HTML report (`lib/backup.jq` + `lib/backup_page.js`)
   - CSV (short by default, every column with `--full-csv`) and the audit CSVs
   - text and JSON
   - alert e-mail (`lib/alert_email.jq`)
5. **Offline:** `--save-data` writes raw data; `--merge` joins several accounts with `lib/merge.jq` and evaluates again, with no AWS calls.
6. **Simulator:** `docs/rds_compliance_simulator.html` re-implements the rules in JavaScript; `tests/simulator_parity.js` keeps it in step with the script.

## Standing rules for changes

- **Plan first.** Give a plan of 5 lines or fewer in plain DBA terms and wait for "go" before editing any file, even for small changes.
- **Show before building.** For report, e-mail or UI changes, show a sample output made from mock data first.
- **PRs only.** Every change, docs included, goes through a PR. Related features go together in one PR. Never push to `main`, and never merge or release without explicit approval. Tag only when told "release".
- **No deletions** of files, branches or folders without explicit approval of the exact list.
- **Commit as Manideep Grandhi** (the git identity on the machine), never as a bot.
- **Report rules:**
  - No hardcoded values; every setting goes in `rds_backup_compliance_report.conf`.
  - Reports show current conditions only.
  - Print full output paths.
  - Excel-safe CSV: values such as `7/7` must not turn into dates, and AWS account IDs must keep leading zeros.
  - No region noise at the top of the report.
- **Docs rules:** keep `README.md` (with the "What's new" table at the bottom), `EXAMPLES.md` (with sample output under each example) and `REFERENCE.md` accurate and short. Never create or update "What's new" pages, and never update `CHANGELOG.md`.
- **Output parity:** a status or label change must look the same in the HTML report, the CSV, the text output and the alert e-mail.
- **Read-only stays read-only.** Never add an AWS call that creates, changes or deletes anything.

## Testing

Test on **Linux only**. Skip Git Bash on Windows for this compliance report tool.

```bash
bash tests/run_tests.sh            # add -k to keep the temp dir; SHOTS=DIR saves browser screenshots
python3 tests/validate_cli.py      # every AWS field read exists in the AWS CLI service models
```

- The suite puts `tests/mock/aws` first on PATH, uses fake credentials and a dead local endpoint, and freezes the clock at 26 Nov 2026 12:00 UTC, so it never calls real AWS and does not depend on today's date.
- It refuses to run if `compliance_exceptions.conf` has an uncommented entry, or if `rds_backup_compliance_report.conf` is missing.
- Browser checks run only when node, `puppeteer-core` (on `NODE_PATH`) and Chrome are found; otherwise they are skipped.
- The last line prints `passed N, failed M`. One known failure exists: `browser: row batches` (Export CSV check). Report any other failure.
- Also run `./rds_backup_compliance_report.sh --check-config` after changing a conf file.

See [SKILLS.md](SKILLS.md) for step-by-step tasks.
