# AGENTS.md - rds-backup-compliance

Notes for coding agents (and people) changing this repository. Owner: Manideep Grandhi.

## What this repo is

`rds_backup_compliance_report.sh` (currently v1.15.1) checks whether Aurora clusters and standalone RDS instances keep the backups the policy asks for (daily automated, weekly / monthly / yearly AWS Backup points) and writes a report in HTML, CSV, text or JSON, plus an optional summary e-mail.

- **Read-only.** It only makes read-only AWS CLI calls. It never connects to a database and never changes anything in AWS.
- Bash 4.4+, `jq` and AWS CLI v2. Meant for AWS CloudShell / a Linux jump box; `--merge` also works offline.
- All settings live in one file, `rds_backup_compliance_report.conf`. The script and `lib/` hold no setting values.

## Repository layout

| Path | What it owns |
|---|---|
| `rds_backup_compliance_report.sh` | Entry point: CLI, conf and exceptions loading, AWS calls, output files, e-mail, `--merge`, `--check-config`. Version in `SCRIPT_VERSION`. |
| `rds_backup_compliance_report.conf` | The one settings file (key=value). |
| `compliance_exceptions.conf` | Approved exceptions: `account_id \| identifier \| scope \| expires \| reason`. Ships comments-only. |
| `lib/collect.jq` | Raw AWS output of one account + region -> resources, orphans. |
| `lib/merge.jq` | `--merge`: combines `--save-data` files. |
| `lib/backup.jq` | Compliance evaluation (schedule / counts, DUE / NOT YET DUE, exceptions) and text, CSV, JSON, HTML rendering. |
| `lib/backup_page.js` | Interactive HTML report: tabs, filters, cards, Export CSV, row batches. |
| `lib/alert_email.jq` | Alert e-mail body: What to do box, DUE SERVERS table, NON-COMPLIANT table, exceptions box. |
| `README.md` | Overview, quick start, statuses, most-used settings; "What's new" table at the bottom. |
| `EXAMPLES.md` | Usage examples with sample output, all settings, policy, permissions, exceptions. |
| `FAQ.md` | Common questions and answers (linked from README). |
| `AGENTS.md` | This file. |
| `docs/` | Simulator, code walkthrough and the README screenshot. |
| `samples/` | Sample output (fake account `111111111111`). |
| `tests/` | `run_tests.sh` (full Linux suite), mock AWS CLI (`tests/mock/aws`), browser and other checks. |
| `.github/workflows/release.yml` | On a `v*` tag: builds `rds-backup-compliance.zip` + `.sha256` and publishes the release. |

The release zip holds only runtime files: the script, `lib/`, `README.md`, `EXAMPLES.md` and the two `.conf` files.

## Data flow

1. Read the conf (or `--config FILE`) and the exceptions file; CLI options override the conf for one run.
2. Collect: read-only AWS calls per profile and region; `lib/collect.jq` builds one data document per account.
3. Evaluate: `lib/backup.jq` applies the rules and exceptions and works out each status.
4. Render: the same rows feed the HTML, CSV, text, JSON and alert e-mail outputs.
5. Offline: `--save-data` then `--merge` joins accounts with no AWS calls.

## Standing rules for changes

- **Plan first.** Give a plan of 5 lines or fewer in plain DBA terms and wait for "go" before editing any file.
- **Show before building.** For report, e-mail or UI changes, show a sample output from mock data first.
- **PRs only.** Every change, docs included, goes through a PR. Related features go in one PR. Never push to `main`; never merge or release without explicit approval. Tag only when told "release".
- **No deletions** of files, branches or folders without explicit approval of the exact list.
- **Commit as Manideep Grandhi**, never as a bot.
- **Report rules:** no hardcoded values (all settings in the conf); current conditions only; print full output paths; Excel-safe CSV (`7/7` must not become a date, account IDs keep leading zeros); no region noise at the top.
- **Docs: keep Markdown minimal.** Only `README.md` (with the "What's new" table at the bottom, one row per release), `EXAMPLES.md` (sample output under each example) and this short `AGENTS.md`. Do not add `SKILLS.md`, `CHANGELOG.md`, `REFERENCE.md` or a `whats-new/` Pages site.
- **Output parity:** a status or label change looks the same in HTML, CSV, text and the alert e-mail.
- **Read-only stays read-only.**

## Testing

Test on **Linux only**.

```bash
bash tests/run_tests.sh            # add -k to keep the temp dir
python3 tests/validate_cli.py      # AWS fields exist in the AWS CLI service models
```

- The suite uses the mock AWS CLI, fake credentials and a frozen clock, so it never calls real AWS.
- Browser checks need node, `puppeteer-core` (on `NODE_PATH`) and Chrome; otherwise they are skipped.
- The last line prints `passed N, failed M`. One known failure: `browser: row batches` (Export CSV check). Report any other failure.
- Run `./rds_backup_compliance_report.sh --check-config` after changing a conf file.
