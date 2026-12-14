# Changelog

Plain-English features for each published release. The What's new page is built from this file.

## Unreleased

- The compliance CSV is now short by default, 25 columns: account_id, account_name, region, identifier, engine, type, global_role, status, not_yet_due, daily_status, weekly_status, monthly_status, then daily_found, daily_expected, weekly_found, weekly_expected, monthly_found, monthly_expected (plain numbers), then yearly_status, yearly_found and yearly_expected when yearly is on, latest_weekly, latest_monthly, last automated backup (in the second time zone), retention_days, backup_plans, gaps and warnings. With an exceptions file the exception columns are added at the end. The e-mail attachment is the same short CSV. New option `--full-csv` writes every column (about 54) as before. The HTML report's Download CSV picker still offers every column. There is no new conf setting
- Every shell script now starts with an `# Author: Manideep Grandhi` comment line
- The HTML report header and the text Rule line now say `Global secondaries: daily only` only when at least one secondary or replica is not covered by `replica-exempt-engines`. When all of them are exempt (always COMPLIANT), only the `always COMPLIANT` line is shown
- The shipped `rds_backup_compliance_report.conf` now has `all-regions=no`, so a run scans only `region` (or the profile's default region) unless you set `all-regions=yes` or use `-A`. If you rely on scanning every region, set `all-regions=yes` in your conf
- The first line of the alert e-mail's "What to do" box (HTML body and plain-text fallback) now reads: "Due: The latest weekly or monthly backup failed or hasn't run yet, and its backup window is still open. Fix the issue and take an on-demand AWS Backup by Tuesday 5:30 AM IST so it is counted. To see these servers, open the HTML report and choose Due in the Issue filter." The other three lines are unchanged
- The "Exception servers (N)" section of the HTML alert e-mail is now a light purple box with a purple left edge, so it stands apart from the rest of the e-mail. Each line shows the account and server in bold purple; "expiring soon" and "no longer needed" flags are amber badges, and an expired exception is a solid red badge. The plain-text e-mail's exception list is unchanged, and there is no new conf setting

## 1.11.0

Released 12 Dec 2026 (IST).

- The alert e-mail has a "Due" count next to the other count tiles in the HTML body, and a matching `Due: N (weekly X, monthly Y)` line after "Not yet due" in the plain-text counts. It counts the servers whose latest weekly or latest monthly slot is DUE, once each; the breakdown counts weekly and monthly separately. Count only, no server list and no dates. `alert-on` and the `--alert-test` e-mail are unchanged, and there is no new conf setting
- The HTML report's Issue filter has a new option, "Due", which shows the servers whose latest weekly or latest monthly slot is still open with no backup yet (DUE), the same servers you get by filtering `latest_weekly` / `latest_monthly` for DUE in the CSV. The Latest weekly and Latest monthly columns show which slot is DUE. The "Latest weekly missed" and "Latest monthly missed" options are removed; missed servers are covered by Status = NON-COMPLIANT and the Gaps column. Status, the CSV and the e-mail are unchanged, and there is no new conf setting
- The alert e-mail (HTML body and plain-text fallback) now starts with a "What to do" box of four fixed instruction lines: take an on-demand AWS Backup by Tuesday 5:30 AM IST for DUE servers, fix the cause shown in Gaps for NON-COMPLIANT servers, fix the cause of a missed daily backup before tonight's backup window, and use on-demand AWS Backup because manual RDS snapshots don't count. The box is always shown, whatever the server statuses, has no server counts, and adds no conf setting. Report files, the subject and `alert-on` are unchanged

## 1.10.0

Released 12 Dec 2026 (IST).

- Removed `email-latest-due` (added in 1.9.0). The alert e-mail no longer has the "Weekly backup not found yet (DUE)" and "Monthly backup not found yet (DUE)" sections; it is the same as with the option off. The key is gone from the shipped settings file and is no longer required, so the file has 45 settings again. An `email-latest-due=` line left in your own conf, and `--email-latest-due` on the command line (old cron lines), are accepted and ignored, whatever the value. Use the Monday 6:00 AM IST run with `--tolerance-days 2` and filter **Latest weekly** / **Latest monthly** for DUE or MISSED instead (README, EXAMPLES.md example 13)
- shellcheck is clean again: the `html-row-batch` check is written as an if-statement (same validation)

## 1.9.0

Released 11 Dec 2026 (IST).

- New setting `email-latest-due` (default `no`, option `--email-latest-due YES|NO`). When `yes`, the alert e-mail (HTML and text) lists the servers whose latest weekly or monthly backup is `DUE`, in two sections after the NON-COMPLIANT list: "Weekly backup not found yet (DUE)" and "Monthly backup not found yet (DUE)". Each row shows account, server, region, engine and the expected day, so a Saturday or first-Sunday run tells the team what to rerun. A section shows only when it has rows and its check is on (`--weekly 0` / `--monthly 0` hide it). Servers too new for the slot, replicas, `UNKNOWN` servers and servers with an exception are left out. Status, totals, the subject, `alert-on` and the report files do not change, and with the option off the e-mail is the same as before. It works with `--merge` too
- The settings file now has 45 settings. A conf file of your own must contain the new `email-latest-due` line (copy it from the shipped conf), as for any required setting
- The HTML report opens much faster for many accounts. The Compliance table shows the first 500 servers and adds 500 more each time you scroll near its end (new setting `html-row-batch`, default `500`, option `--html-row-batch N`). The cards, Per region table, counts, filters and Export CSV still cover every server. A row's detail is built the first time you open it, the Search box filters once you pause typing, and the Backups tab's account filter no longer slows down with the number of servers. At 3000 servers the table is on screen in 2.4 s instead of 12.4 s on a CPU slowed 4 times (0.56 s instead of 2.44 s at full speed), and typing in Search takes 0.65 s instead of 13 s.
- The HTML file is smaller (about a third of the size: 30.7 MB → 9.8 MB at 3000 servers, 10.2 MB → 3.3 MB at 1000): the page data is packed (each text value once, field names once, each AWS Backup recovery point once) and the page unpacks it into exactly the data it held before. The text, CSV and JSON reports and the e-mail body are unchanged byte for byte
- The settings file now has 46 settings. A conf file of your own must contain the new `html-row-batch` line (copy it from the shipped conf), as for any required setting

## 1.8.6

Released 2 Dec 2026 (IST).

- Account IDs that start with 0 (and any other all-digit cell with a leading zero) are written in the CSV as an Excel text formula (`="011111111111"`) so Excel keeps the leading zeros. This applies to the script CSV and to the HTML page Export CSV, which stay identical. The formula-injection guard and the date-safe date cells are unchanged.

## 1.8.5

Released 30 Nov 2026 (IST).

- In the HTML report, `COMPLIANT (EXCEPTION)` and the actual status now wrap inside the Status cell, so they no longer run into the Gaps column on a narrow window. Ordinary statuses stay on one line. The Status column is a little wider when an exceptions file is in use.
- The alert e-mail lists exception servers at the top (account, server, expiry, actual status, flag if any, and reason), then any unmatched lines, before the NON-COMPLIANT table. This appears whenever an exceptions file is in use, in both the HTML and the text body. No new conf setting.
- The exceptions file now ships as `compliance_exceptions.conf` (no `.example` suffix), with one commented example line so no exception is active. A comments-only file loads cleanly and the report is the same as before. To apply an exception, uncomment or add a line. If you already keep a real exceptions file under that name, keep your entries: `git pull` may conflict.

## 1.8.4

Released 30 Nov 2026 (IST).

- **Latest weekly** and **Latest monthly** (renamed from Last weekly / Last monthly) now show only `OK`, `MISSED`, `DUE`, `N/A` or `UNKNOWN`, with no dates
- A miss is an Issues note `latest weekly missed` or `latest monthly missed`, with no date. It still does not change Status
- The Issue filter options are renamed to Latest weekly missed and Latest monthly missed
- CSV headers are `latest_weekly` and `latest_monthly`. Cells are a status word only, so Excel does not convert them

## 1.8.3

Released 30 Nov 2026 (IST).

- New **Last weekly** and **Last monthly** columns (HTML, CSV, text) show whether the latest expected weekly or monthly recovery point landed: `OK 2026-11-27`, `MISSED (last 2026-11-20)`, `DUE`, `N/A` or `UNKNOWN`
- They use the same recovery-point rules as the counts: COMPLETED or AVAILABLE points, classed by retention, on the latest `weekly-weekday` or `monthly-rule` day, within `tolerance-days`, in UTC
- A miss is an Issues note such as `last weekly missed (Sat 28 Nov)`. It does not change Status: the weekly / monthly counts still decide NON-COMPLIANT
- The Issue filter has two new options: Last weekly missed and Last monthly missed
- No new conf settings. In `counts` mode the weekday, rule and tolerance are still ignored for the count, but Last weekly and Last monthly keep using them
- CSV cells are text (`OK 2026-11-27`), not a bare date, so Excel does not convert them

## 1.8.2

Released 29 Nov 2026 (IST).

- The Issues summary and the Issue filter no longer repeat "not yet due" for servers whose status is already NOT YET DUE. Status, the Building up dates in the row detail, and the CSV `not_yet_due` column are unchanged

## 1.8.1

Released 28 Nov 2026 (IST).

- The Issue filter "Not yet due" now shows only servers whose status is NOT YET DUE. A young server that is already missing a backup stays under NON-COMPLIANT (the Building up dates in the row detail are unchanged)
- The HTML report works on a phone: it has a viewport tag, the table scrolls sideways without stretching the filter bar, and the Status and Issue dropdowns stay on screen under 700px
- The Status column is wide enough that NOT YET DUE stays on one line
- The compliance simulator now covers both check modes (`schedule` and `counts`) and the v1.8.0 settings
- The code walkthrough covers the v1.8.0 features (counts mode and the HTML alert e-mail), including the Not yet due filter fix. The team PowerPoint deck has been removed from the repo

## 1.8.0
- New `check-mode` setting (and `--check-mode`): `schedule` (the default, exactly as before) or `counts`
- In `counts` mode a server is compliant when it has enough backups in a window, whatever weekday they ran on: daily = 7 of the last 7 days have an automated backup, weekly = 4 points (auto: the weeks that fit in `weekly-window-days`) in the last 30 days, monthly = 12 points in the last 12 months
- A backup you re-run late counts, so a missed Saturday that you re-run on Monday brings the weekly check back to 4/4. `weekly-weekday`, `monthly-rule` and `tolerance-days` are ignored in `counts` mode (they stay in the conf)
- Counts-mode gaps read `weekly 3/4 in last 30d`, `daily 6/7 in last 7d`, `monthly 11/12 in last 12 months`; retention checks, young servers (NOT YET DUE) and replica rules are unchanged
- With `check-mode=schedule` the reports are identical to 1.7.2 byte for byte, except the tool version is now 1.8.0
- The alert e-mail now has a short HTML body (status banner, counts, a table of NON-COMPLIANT / UNKNOWN / region-error servers only) and a plain-text fallback
- The interactive HTML report is still attached, and the compliance CSV is attached too (`attach-html` and `attach-csv`, both shipped yes)
- Attachment file names are short (`attach-prefix`, shipped `backup_compliance`, e.g. `backup_compliance_2026-11-26.html`); files on disk keep their full names
- The e-mail body does not list report file paths or attachments; full paths are still printed on the screen at the end of the run
- The jump-box hostname and script name moved to a small footer, so the body starts with the result
- `mail` / `mailx` still send the text only, with a log note to install sendmail for the HTML body and attachments
- Report files (HTML, CSV and the rest) are unchanged

## 1.7.2
- `--dry-run` now previews `keep-reports`: it lists each old report it would delete and a count, and deletes nothing
- With `--non-compliant-only`, the text summary (Compliance, Resources) counts every server, as `--help` says; the table and CSV still list only the failing rows
- With `-o ''` (screen only), `manual-older-than` no longer writes a CSV into the current folder; the old manual snapshots are listed on the screen instead
- Reports are otherwise identical to 1.7.1

## 1.7.1
- One settings file: `rds_backup_compliance_report.conf` now ships next to the script with every setting filled in, grouped under headings with `##` notes, and the script has no built-in values
- The settings file is required: a missing file, a missing setting or a setting listed twice stops the run with a clear message
- The weekly window follows `weekly-retention-days` unless you set `weekly-window-days`
- New `keep-reports` setting (shipped 30) deletes this tool's report files older than N days from the output folder
- New e-mail summary (`alert-email`, `alert-from`, `alert-on`, `--alert-test`) using mail, mailx or sendmail; sendmail attaches the HTML report
- `--check-config` shows each setting's source (conf or CLI) and the mail command; `--no-config` was removed
- With the same settings, reports are identical to 1.7.0

## 1.7.0
- A settings file named `rds_backup_compliance_report.conf` next to the script is now loaded automatically, so `--config` is no longer needed (`--config FILE` still overrides it, `--no-config` skips it)
- New `--check-config` checks the settings and exceptions files and shows where every setting comes from, without calling AWS
- Role column shows `primary` instead of `none` for standalone and source servers, including Oracle
- Instances that replicate from a Multi-AZ cluster now show `replica`
- Statuses, counts and filters are unchanged; without a settings file the script behaves exactly as before

## 1.6.0
- Mark chosen servers as always compliant with a simple exceptions file (expiry date required)
- Excepted servers count as compliant, with warnings when an exception is expiring soon, expired, or no longer needed
- Exception column, quick filter, and "incl. N exceptions" on the compliant card pop-up
- CSV and JSON gain exception columns; without an exceptions file the report matches earlier versions

## 1.5.4
- Fixed replica-exempt engines so only the engines you list are treated as exempt
- Aurora global database members (primary, then secondary) are grouped together when sorting

## 1.5.3
- Account filter labels show `name (number)` instead of only the account id
- Per-region and Backups account columns use the same friendly label
- Compliance search also matches the account name

## 1.5.2
- Optional `replica-exempt-engines` setting to treat matching replicas or secondaries as always compliant
- Account names on reports from config or the IAM account alias, shown as `name (number)`
- CSV gains an `account_name` column

## 1.5.1
- All filters sit on one wrapping row (no "More filters" toggle)
- Resource picker type-to-filter box with keyboard support
- CSV column picker keeps Download and Cancel sticky while the list scrolls
- Cleaner header with config-based bullets and tip icons

## 1.5.0
- PITR badge on continuous recovery points and a PITR column on Compliance
- New Backup type and Schedule filters on the Backups tab
- Status cards filter the table when clicked; CSV column picker remembered per tab
- Filters remembered in the browser; deep links still win

## 1.4.1
- Cross-tab links between Compliance and Backups for the same resource
- Browser Back and Forward restore the previous view and filters
- Bookmarkable `#view=` links; keyboard accessible

## 1.4.0
- Strict retention checks for daily, weekly and monthly points, with a one-day tolerance
- Yellow warnings for retention mismatches, excess backups, and points held past retention
- Compliance percentage leaves not-yet-due resources out and follows the filters
- Search box and richer Show options on the Compliance tab

## 1.3.1
- CSV uses separate numeric columns per check so Excel keeps numbers and dates clean
- Expandable detail rows with recovery-point diagnostics
- Continuous (PITR) recovery points are never counted as snapshots
- Output block lists every file by its full absolute path

## 1.3.0
- Schedule-aware daily, weekly and monthly checks with missing-date lists
- Building-up resources show progress toward the full target date
- Regions scanned in parallel with a one-line progress update each
- Backups tab Reset button and a Retention settings section per resource

## 1.2.1
- Security fix: Backups tab HTML-escapes snapshot fields (stored XSS via a tampered merge file)
- Releases publish a `.sha256` checksum verified before unzip
- Release workflow pins Actions to commit SHAs with least-privilege permissions

## 1.2.0
- Orphaned manual snapshots when the source cluster or instance is gone
- Source status filter and cost estimate on the Backups tab
- New orphaned-snapshots CSV and a `source_status` column on backups CSV

## 1.1.0
- Backup type and Age filters on the Backups tab
- "All clusters and instances" combined view with size totals
- One-click audit for old manual snapshots and a `--manual-older-than` CSV

## 1.0.0
- First release: backup compliance HTML, CSV and text for Aurora clusters and RDS instances
