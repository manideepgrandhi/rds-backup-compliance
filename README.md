# rds-backup-compliance

`rds_backup_compliance_report.sh` (v1.16.0) checks whether your Aurora clusters and standalone RDS instances keep the backups your policy asks for, and writes a report (HTML, CSV, text or JSON). It only makes **read-only** AWS calls. It is built for AWS CloudShell, one account at a time, and the saved results can be merged offline.

**What it checks**
- **Daily:** RDS automated backups (7 days kept, one on each of the last 7 days, newest one not older than 26 hours).
- **Weekly:** an AWS Backup recovery point for every Saturday in the last 30 days.
- **Monthly:** an AWS Backup recovery point for the first Sunday of each of the last 12 months.
- **Yearly:** AWS Backup yearly points. Off by default.

![Compliance tab of the HTML report (sample data)](https://raw.githubusercontent.com/manideepgrandhi/rds-backup-compliance/main/docs/compliance_tab.png)

Sample outputs (fake account `111111111111`) are in [samples/](https://github.com/manideepgrandhi/rds-backup-compliance/tree/main/samples/). The sample HTML report must be downloaded and opened in a browser.

## Requirements

- Bash, `jq` and AWS CLI v2 (all there in CloudShell; Git Bash with `jq.exe` also works for merging offline).
- Read-only IAM permissions: `sts:GetCallerIdentity`, `ec2:DescribeRegions`, `rds:DescribeDBClusters`, `rds:DescribeDBInstances`, `rds:DescribeGlobalClusters`, `rds:DescribeDBClusterSnapshots`, `rds:DescribeDBSnapshots`, `backup:ListBackupVaults`, `backup:ListRecoveryPointsByBackupVault`, and optionally `iam:ListAccountAliases` (account name). See [Permissions](EXAMPLES.md#permissions-read-only).

## Quick start (CloudShell)

```bash
curl -fsSLO https://github.com/manideepgrandhi/rds-backup-compliance/releases/latest/download/rds-backup-compliance.zip && curl -fsSLO https://github.com/manideepgrandhi/rds-backup-compliance/releases/latest/download/rds-backup-compliance.zip.sha256
sha256sum -c rds-backup-compliance.zip.sha256 && unzip -oq rds-backup-compliance.zip && cd rds-backup-compliance   # must print "OK"
vi rds_backup_compliance_report.conf          # profile, region / all-regions, alert-email ...
./rds_backup_compliance_report.sh --check-config   # checks the settings, no AWS calls
./rds_backup_compliance_report.sh                  # HTML + CSV into ./reports
```

A quick look on the screen: `./rds_backup_compliance_report.sh -F text -o '' --non-compliant-only`. More commands with sample output: [EXAMPLES.md](EXAMPLES.md#usage-examples).

## What the statuses mean

| Status | Meaning |
|---|---|
| **COMPLIANT** | Every backup owed so far is there. A new server counts from day 1: once it owes a backup and nothing owed is missing, it is COMPLIANT. |
| **NOT YET DUE** | No backup is owed yet: nothing was expected so far, which is about the first day after the server was created. These servers are left out of the compliance percentage. A new server that already owes backups and has them all is **COMPLIANT** and counted in the percentage, even while its daily, weekly or monthly history is still building up (shown as `4/4 so far (target 7)`). The `not_yet_due` column still says when each check will be full. |
| **NON-COMPLIANT** | At least one check fails. The **Gaps** column lists what is missing, for example `weekly 4/5 missing Sat 24 Oct`. |
| **UNKNOWN** | A needed AWS call was denied or failed, for example `backup:ListRecoveryPointsByBackupVault`. |

A server created on or before a scheduled day is not expected to have a backup for that day. A backup counts for a scheduled day if it was taken that UTC day, or up to 1 day before or after (weekly and monthly). Details: [Policy](EXAMPLES.md#policy).

Prefer counting to dates? Set `check-mode=counts` (or run with `--check-mode counts`). A server is then compliant when it has enough backups in a window, on any weekday: 7 of the last 7 days (daily), 4 weekly points in the last 30 days and 12 monthly points in the last 12 months. A missed Saturday that you re-run on Monday brings the weekly check back to 4/4. Gaps read `weekly 3/4 in last 30d`. Details: [Check mode](EXAMPLES.md#check-mode-counts).

## Most-used settings

Every setting is in [rds_backup_compliance_report.conf](rds_backup_compliance_report.conf) (next to the script). Any of them can be overridden for one run with a command-line option, for example `--daily 14` or `-r us-east-1`.

| Setting | Shipped | Meaning |
|---|---|---|
| `profile` | empty | AWS CLI profile(s), one per account. Empty = the current login |
| `all-regions` / `region` | `no` / empty | Scan every enabled region (`yes` or `-A`), or only `region` / the profile's default region |
| `check-mode` | `schedule` | `schedule` = a backup on each scheduled day. `counts` = enough backups in a window, any weekday |
| `daily` / `daily-max-age` | `7` / `26` | Daily backups expected, and the newest one's maximum age in hours |
| `weekly-weekday` / `weekly-retention-days` | `sat` / `30` | Weekly backup day, and how long it is kept |
| `monthly-rule` / `monthly` / `monthly-retention-days` | `first-sun` / `12` / `365` | Monthly backup day, months checked, how long it is kept |
| `tolerance-days` | `1` | Days a backup may be early or late and still count (0-3). Not used when `check-mode=counts` |
| `format` / `output-dir` | `html,csv` / `./reports` | Report formats and where they go |
| `html-row-batch` | `500` | HTML page: servers shown at a time; more appear as you scroll (counts and Export CSV cover all). See [example 14](EXAMPLES.md#14-many-accounts-a-fast-html-page-with-html-row-batch-v190) |
| `alert-email` | empty | Who gets an e-mail summary. Empty = no e-mail |
| `attach-html` / `attach-csv` | `yes` / `yes` | Attach the HTML report and the compliance CSV (sendmail) |
| `attach-prefix` | `backup_compliance` | Short attachment names: `NAME_YYYY-MM-DD.html` / `.csv` |
| `keep-reports` | `30` | Delete this tool's reports older than N days. 0 = keep all |

**CSV size (v1.12.0):** the compliance CSV (and the e-mail attachment) now has 25 columns: account_id, account_name, region, identifier, engine, type, global_role, status, not_yet_due, daily / weekly / monthly status, then daily_found, daily_expected, weekly_found, weekly_expected, monthly_found, monthly_expected (plain numbers), then yearly_status, yearly_found and yearly_expected when yearly is on, then latest_weekly, latest_monthly, last automated backup, retention_days, backup_plans, gaps and warnings. With an exceptions file, the exception columns are added at the end. Run with `--full-csv` to get every column (about 54); there is no conf setting for it. The HTML report's Download CSV picker still offers every column.

All 45 settings, with allowed values: [All settings](EXAMPLES.md#all-settings) in the examples, or the **Settings reference** tab of the [simulator](https://github.com/manideepgrandhi/rds-backup-compliance/blob/main/docs/rds_compliance_simulator.html).

## Monday check for missing weekly and monthly backups

One cron job on Monday at 6:00 AM IST, with `--tolerance-days 2` and the HTML and CSV reports attached to the e-mail, is enough. On Monday the team filters **Latest weekly** and **Latest monthly** for `DUE` or `MISSED` (in the HTML report, **Issue** dropdown option **Due**) and takes the missing backups by **Tuesday 5:30 AM IST**. With `tolerance-days=2` those backups still count for Saturday's weekly and, in the first week of the month, for the first Sunday's monthly. The cron line, the alert e-mail layout and sample output: [EXAMPLES.md, example 13](EXAMPLES.md#13-monday-check-for-missing-weekly-and-monthly-backups).

## Exit codes

| Code | Meaning |
|---|---|
| 0 | OK |
| 1 | Usage or settings error |
| 2 | Pre-check failed (aws, jq, credentials or region) |
| 3 | Bad merge input |
| 4 | Output error |
| 5 | NON-COMPLIANT found, with `--fail-on-noncompliant` |
| 130 | Interrupted |

## More docs

- [EXAMPLES.md](EXAMPLES.md): usage examples with sample output.
- [FAQ.md](FAQ.md): answers to common questions about statuses, schedules, exceptions and filters.
- [compliance_exceptions.conf](compliance_exceptions.conf): approved exceptions (see [Exceptions](EXAMPLES.md#exceptions-v160)). The shipped file has one commented example, so no exception is active. The 3rd field can name the backup types an exception covers (`monthly`, `weekly,monthly`, or `all`); only failures of those backups are excused, and any other failure keeps the server NON-COMPLIANT. Lines that name backup types also give a `start_date` before `expires` (`account_id | identifier | scope | start_date | expires | reason`): only misses before `start_date` are excused, and backups on or after it are checked normally (see [Exception start_date](EXAMPLES.md#exception-start_date)).
- In [docs/](https://github.com/manideepgrandhi/rds-backup-compliance/tree/main/docs/):
  - [rds_compliance_simulator.html](https://github.com/manideepgrandhi/rds-backup-compliance/blob/main/docs/rds_compliance_simulator.html): enter a creation date and backups and see how a server is marked, in `schedule` or `counts` check mode. It also has a **Settings reference** tab and a **Run examples** tab.
  - [rds_code_walkthrough.html](https://github.com/manideepgrandhi/rds-backup-compliance/blob/main/docs/rds_code_walkthrough.html): step-by-step walk through the code that runs and the files it uses.

The two HTML pages are not hosted. GitHub shows their source, so download them and open them in a browser. They work offline.

## What's new

| Version | Date | What's new |
|---|---|---|
| v1.9.0 | 11 Dec 2026 | `email-latest-due`: the alert e-mail can list servers whose latest weekly / monthly backup is DUE, so the team knows what to rerun on a weekend. Faster, smaller HTML for many accounts: rows load as you scroll (`html-row-batch`), row details build when opened, the search waits for a typing pause, and the page data is packed |
| v1.10.0 | 12 Dec 2026 | `email-latest-due` removed (an old conf line or `--email-latest-due` flag is ignored); recommended single Monday 6 AM IST full report with `--tolerance-days 2`, filter **Latest weekly** / **Latest monthly** for DUE or MISSED; shellcheck SC2015 fix |
| v1.11.0 | 12 Dec 2026 | Alert e-mail starts with a "What to do" box of four fixed instruction lines; alert e-mail Due count tile (weekly / monthly breakdown); HTML Issue filter has one **Due** option for servers whose latest weekly or monthly slot is DUE, and the Latest weekly / monthly missed options are removed |
| v1.12.0 | 15 Dec 2026 | Short default CSV (25 columns: account, server, status, schedule statuses with found / expected numbers, latest weekly / monthly, retention, backup plans, gaps, warnings); every column with `--full-csv`; "Global secondaries: daily only" shown only when a secondary or replica is not exempt; shipped `all-regions=no`; new Due wording and light purple Exception servers box in the alert e-mail; author line in the shell scripts |
| v1.13.0 | 16 Dec 2026 | DUE only when the team can act (a latest weekly / monthly slot is DUE only if its scheduled day is after the server was created, its window is still open and no backup has landed; otherwise `NOT YET DUE (first due ...)`); new servers count from day 1 (NOT YET DUE only while no backup is owed yet, then COMPLIANT and counted in the %); amber DUE SERVERS table in the alert e-mail above the NON-COMPLIANT servers table (Account, Server, Region, Engine, Due backup, Deadline (IST)); `alert-on-due` (optional, default yes) sends the e-mail when only due servers exist |
| v1.14.0 | 16 Dec 2026 | Exceptions can cover only some backup types (daily / weekly / monthly / yearly, or all); a failure the exception does not cover stays NON-COMPLIANT; UNKNOWN is never excused by a typed exception; old `backup` lines unchanged |
| v1.15.0 | 18 Dec 2026 | HTML report: **Role** filter (was Global role) lists Primary, Secondary and Replica, always shows, and matches every engine, so Engine = Oracle + Role = Replica shows Oracle read replicas and Role = Primary shows primaries; **Resource** filter (was Type) shows instance / cluster; CSV and JSON column names (`type`, `global_role`) unchanged |
| v1.15.1 | 19 Dec 2026 | Fix: a server with an active exception no longer shows as DUE for a backup type the exception covers. A weekly DUE slot is left out of the Due lists when the exception covers `weekly` or `all`, and a monthly DUE slot when it covers `monthly` or `all` (e-mail Due tile, DUE SERVERS table, `alert-on-due` e-mail and the HTML Issue filter Due). Expired exceptions and exceptions for other backup types still count as DUE; the Latest weekly / Latest monthly cells still show `DUE` |
| v1.15.2 | 20 Dec 2026 | Release zip trimmed to runtime files plus README.md and FAQ.md (EXAMPLES.md no longer shipped); new FAQ.md (18 FAQs, linked from README) and short AGENTS.md; repo docs cleaned up (removed CHANGELOG.md, REFERENCE.md and the old What's new Pages site; simpler README and EXAMPLES) |
| v1.16.0 | 21 Dec 2026 | Due: only exceptions covering all backups leave a server out of the Due lists; servers with a typed exception (`daily`, `weekly`, `monthly`, `yearly`) still appear in DUE SERVERS with a purple `exception` tag, and `incl. N exception` shows under the e-mail Due tile; HTML e-mail body sent as base64 (fixes a broken `< /tr>` on long rows); shipped `rds_backup_compliance_report.conf` defaults now `alert-on=always` and `weekly=4` (`all-regions=no` unchanged), with matching docs and simulator defaults |
