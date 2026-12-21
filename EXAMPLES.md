# Examples

## Usage examples

Ready-to-copy commands for everyday jobs, each with a short sample of real output. Every sample was produced by running v1.16.0 against the test mock in `tests/mock/aws`, so the numbers come from the mock fleet. Accounts are fake: `111111111111` (profile `prod`), `222222222222` (`nonprod`) and `333333333333` (`dev`). The script folder is `/home/dba/rds-backup-compliance` on a jump box named `jumpbox-01`. Timestamps are IST; report file names use UTC. Long outputs are cut where you see `...`.

### 1. First run after unzip: edit the conf, check it, run

```bash
sha256sum -c rds-backup-compliance.zip.sha256 && unzip -oq rds-backup-compliance.zip && cd rds-backup-compliance && ls
# Point the settings at one account and one region (or open the file in an editor)
sed -i 's/^profile=.*/profile=prod/; s/^all-regions=.*/all-regions=no/; s/^region=.*/region=us-east-1/' rds_backup_compliance_report.conf
./rds_backup_compliance_report.sh --check-config      # no AWS calls
./rds_backup_compliance_report.sh                     # the report, with everything from the conf
```
```text
rds-backup-compliance.zip: OK
EXAMPLES.md
README.md
compliance_exceptions.conf
lib
rds_backup_compliance_report.conf
rds_backup_compliance_report.sh

$ ./rds_backup_compliance_report.sh --check-config
Config file:     /home/dba/rds-backup-compliance/rds_backup_compliance_report.conf (next to the script)
Exceptions file: /home/dba/rds-backup-compliance/compliance_exceptions.conf (auto-loaded from the script folder)
Script folder:   /home/dba/rds-backup-compliance

Settings in effect (name, value, source: conf = the config file above, CLI = command line):
  profile                    prod                           conf
  region                     us-east-1                      conf
  all-regions                no                             conf
  ...
  format                     html,csv                       conf
  output-dir                 ./reports                      conf
  log-file                   ./reports/run.log              conf
  manual-older-than          90                             conf
  keep-reports               30 days                        conf
  alert-email                (empty = off)                  conf
  ...
Account names (2):
  111111111111 = prod-payments
  222222222222 = nonprod-shared

Exceptions: none (file has no active entries)

E-mail: off (alert-email is empty)

OK: configuration is valid (no AWS calls made)

$ ./rds_backup_compliance_report.sh
2026-11-18 07:51:01 [INFO] account 111111111111 (profile prod): 1 region(s)
2026-11-18 07:51:01 [INFO] [1/1] us-east-1: 3 clusters, 3 instances, 57 snapshots, 78 recovery points, 4 without source (0s)
2026-11-18 07:51:01 [INFO] 111111111111: 1 region scanned, 0 empty
2026-11-18 07:51:01 [INFO] AWS calls: 9 (0 failed)
2026-11-18 07:51:02 [INFO] manual snapshots older than 90 days: 7
2026-11-18 07:51:02 [INFO] resources: 6, non-compliant: 3
2026-11-18 07:51:02 [INFO] 2 orphaned snapshots, 700 GB, ~$15/month (estimate)
2026-11-18 07:51:02 [INFO] keep-reports: 0 old report file(s) deleted from ./reports (keeping 30 days)
Output (5 files):
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022101.html
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022101.csv
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022101_backups.csv
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022101_orphaned_snapshots.csv
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022101_manual_older_than_90d.csv
```
Open the `.html` file in a browser. The `.csv` files open in Excel.

### 2. Several accounts and every region

Each name in `profile` is an AWS CLI profile, one per account. Use this where all the profiles work from one shell, for example on a jump box. In CloudShell, run once per account and use `--save-data` / `--merge` instead.
```bash
sed -i 's/^profile=.*/profile=prod,nonprod,dev/; s/^all-regions=.*/all-regions=yes/; s/^region=.*/region=/' rds_backup_compliance_report.conf
./rds_backup_compliance_report.sh
```
```text
2026-11-18 07:51:09 [INFO] account 111111111111 (profile prod): 5 region(s)
2026-11-18 07:51:09 [INFO] 111111111111: scanning 5 regions, up to 4 at a time
2026-11-18 07:51:09 [INFO] [2/5] ca-central-1: 0 clusters, 0 instances, 0 snapshots, 0 recovery points, 1 without source (0s)
2026-11-18 07:51:10 [INFO] [4/5] us-east-1: 3 clusters, 3 instances, 57 snapshots, 78 recovery points, 4 without source (1s)
2026-11-18 07:51:10 [INFO] [5/5] us-west-2: 2 clusters, 0 instances, 8 snapshots, 0 recovery points, 3 without source (1s)
2026-11-18 07:51:10 [INFO] 111111111111: 5 regions scanned, 2 empty: ap-south-1, eu-west-1
2026-11-18 07:51:10 [INFO] account 222222222222 (profile nonprod): 5 region(s)
2026-11-18 07:51:10 [INFO] 222222222222: scanning 5 regions, up to 4 at a time
2026-11-18 07:51:10 [INFO] [1/5] ap-south-1: 1 cluster, 1 instance, 25 snapshots, 32 recovery points, 1 without source (0s)
2026-11-18 07:51:10 [INFO] 222222222222: 5 regions scanned, 4 empty: ca-central-1, eu-west-1, us-east-1, us-west-2
2026-11-18 07:51:10 [INFO] account 333333333333 (profile dev): 5 region(s)
2026-11-18 07:51:10 [INFO] 333333333333: scanning 5 regions, up to 4 at a time
2026-11-18 07:51:10 [INFO] [3/5] eu-west-1: 1 cluster, 2 instances, 14 snapshots, 36 recovery points, 1 without source (0s)
2026-11-18 07:51:10 [INFO] 333333333333: 5 regions scanned, 4 empty: ap-south-1, ca-central-1, us-east-1, us-west-2
2026-11-18 07:51:10 [INFO] AWS calls: 83 (0 failed)
2026-11-18 07:51:11 [INFO] manual snapshots older than 90 days: 12
2026-11-18 07:51:11 [INFO] resources: 13, non-compliant: 4
2026-11-18 07:51:11 [INFO] 6 orphaned snapshots, 2.6 TB, ~$55/month (estimate)
2026-11-18 07:51:11 [INFO] keep-reports: 0 old report file(s) deleted from ./reports (keeping 30 days)
Output (5 files):
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_222222222222_333333333333_20261118_022109.html
  ...
```
For one run only, keep the conf as it is and use `-P prod,nonprod,dev -A`.

### 3. Scheduled jobs: `non-compliant-only` and `fail-on-noncompliant`

`--non-compliant-only` lists only the NON-COMPLIANT servers. `--fail-on-noncompliant` makes the script exit with code 5 when it finds one, so a scheduler or CI job can alert on it. Both can also be set in the conf (`non-compliant-only=yes`, `fail-on-noncompliant=yes`).
```bash
# A quick look on the screen: text, no files (-o '')
./rds_backup_compliance_report.sh --non-compliant-only -F text -o '' 2>/dev/null | grep -v -e '^Rule:' -e '^Orphaned' | cut -f3,10,11

# Scheduled: exit code 5 = something is NON-COMPLIANT
./rds_backup_compliance_report.sh --non-compliant-only --fail-on-noncompliant -l ./reports/scheduled.log >/dev/null 2>&1
echo $?
```
```text
RDS backup compliance - account prod-payments (111111111111)
Generated 2026-11-18 02:42 UTC / 2026-11-18 08:12 IST
Compliance: 50% (3 of 6)
Resources 6: compliant 3, non-compliant 3, not yet due 0, unknown 0

IDENTIFIER	STATUS	GAPS
billing-aurora-mysql	NON-COMPLIANT	weekly 3/4 missing Sat 07 Nov
legacy-mysql	NON-COMPLIANT	daily: last automated 74h ago; daily 5/7 missing Mon 16 Nov, Tue 17 Nov
reports-pg	NON-COMPLIANT	daily: retention 3d < 7d; daily 3/7 missing Wed 11 Nov, Thu 12 Nov, Fri 13 Nov, Sat 14 Nov

$ ./rds_backup_compliance_report.sh --non-compliant-only --fail-on-noncompliant -l ./reports/scheduled.log >/dev/null 2>&1
$ echo $?
5
$ grep 'non-compliant' ./reports/scheduled.log
2026-11-18 07:51:47 [INFO] resources: 6, non-compliant: 3

# Everything compliant (one healthy server in nonprod): exit 0
$ ./rds_backup_compliance_report.sh -P nonprod -r ap-south-1 -i 'hr-*' --fail-on-noncompliant >/dev/null 2>&1
$ echo $?
0
```
With `--non-compliant-only`, the table lists only the 3 failing rows, but the summary lines (`Compliance`, `Resources 6`) count every server, as `--help` says. Other exit codes: 1 = settings error, 2 = pre-check failed (aws, jq, credentials, region), 4 = output error (see README, Exit codes).

### 4. One-off override without editing the conf

Any setting can be changed for one run with its `--` option. `--check-config` shows `CLI` as the source, and the conf file stays as it is.
```bash
./rds_backup_compliance_report.sh --check-config --weekly-retention-days 35 | grep -E 'weekly-(retention|window)'
./rds_backup_compliance_report.sh -F text -o '' 2>/dev/null | grep billing-aurora-mysql | cut -f3,8,12
./rds_backup_compliance_report.sh --weekly-retention-days 35 -F text -o '' 2>/dev/null | grep billing-aurora-mysql | cut -f3,8,12
grep -n '^weekly-retention-days=' rds_backup_compliance_report.conf
```
```text
$ ./rds_backup_compliance_report.sh --check-config --weekly-retention-days 35 | grep -E 'weekly-(retention|window)'
  weekly-retention-days      35                             CLI
  weekly-window-days         = weekly-retention-days (35)   conf

# conf value (30): the 35-day weekly points are flagged
billing-aurora-mysql	3/4 · missing Sat 07 Nov	retention mismatch: weekly point has 35d, expected 30d (x3)
# --weekly-retention-days 35: no warning, and the weekly window follows (5 Saturdays in 35 days)
billing-aurora-mysql	4/5 · missing Sat 07 Nov

$ grep -n '^weekly-retention-days=' rds_backup_compliance_report.conf
35:weekly-retention-days=30
```

### 5. A different settings file with `--config`

`--config FILE` replaces the shipped file for that run. FILE must contain every setting, so start from a copy of the shipped file.
```bash
mkdir -p ~/configs && cp rds_backup_compliance_report.conf ~/configs/nonprod.conf
sed -i 's/^profile=.*/profile=nonprod/; s/^region=.*/region=ap-south-1/; s/^prefix=.*/prefix=nonprod_backup/' ~/configs/nonprod.conf
./rds_backup_compliance_report.sh --config ~/configs/nonprod.conf --check-config | grep -E '^Config file|^  (profile|region|prefix) '
./rds_backup_compliance_report.sh --config ~/configs/nonprod.conf
```
```text
Config file:     /home/dba/configs/nonprod.conf (--config)
  profile                    nonprod                        conf
  region                     ap-south-1                     conf
  prefix                     nonprod_backup                 conf

$ ./rds_backup_compliance_report.sh --config ~/configs/nonprod.conf
2026-11-18 07:52:26 [INFO] account 222222222222 (profile nonprod): 1 region(s)
...
2026-11-18 07:52:26 [INFO] resources: 2, non-compliant: 1
Output (5 files):
  /home/dba/rds-backup-compliance/reports/nonprod_backup_222222222222_20261118_022226.html
  ...
```
A file with a setting missing is refused (exit 1):
```text
$ grep -v '^alert-on=' ~/configs/nonprod.conf > ~/configs/broken.conf; ./rds_backup_compliance_report.sh --config ~/configs/broken.conf --check-config; echo "exit $?"
2026-11-18 07:52:27 [ERROR] Config /home/dba/configs/broken.conf is missing 1 required setting(s): alert-on
    Every setting must be in the file (a value may be empty where the shipped rds_backup_compliance_report.conf says so).
    Copy the missing lines from the shipped rds_backup_compliance_report.conf.
exit 1
```

### 6. E-mail: `--alert-test`, `alert-on noncompliant` and `always`

The script needs `mail`, `mailx` or `sendmail` on the machine. `sendmail` is preferred: it sends an HTML body with a text fallback and attaches the HTML report and the compliance CSV (`attach-html=yes`, `attach-csv=yes`) under short names from `attach-prefix` (e.g. `backup_compliance_2026-11-26.html`). Files on disk keep their full names. `mail` / `mailx` send the text only.
```bash
sed -i 's/^alert-email=.*/alert-email=dba-team@example.com,oncall@example.com/; s/^alert-from=.*/alert-from=rds-reports@example.com/' rds_backup_compliance_report.conf
./rds_backup_compliance_report.sh --check-config | grep -E '^  alert-|^  attach-|^E-mail|mail command'
./rds_backup_compliance_report.sh --alert-test                       # test e-mail only, no AWS calls
./rds_backup_compliance_report.sh                                    # alert-on=always (shipped): sent, 3 NON-COMPLIANT
./rds_backup_compliance_report.sh -P nonprod -r ap-south-1 -i 'hr-*'                     # all compliant: sent too (alert-on=always)
./rds_backup_compliance_report.sh -P nonprod -r ap-south-1 -i 'hr-*' --alert-on noncompliant   # all compliant: not sent
```
```text
  alert-email                dba-team@example.com,oncall@example.com conf
  alert-from                 rds-reports@example.com        conf
  alert-on                   always                         conf
E-mail: to dba-team@example.com oncall@example.com when every run
  attach-html                yes                           conf
  attach-csv                 yes                           conf
  mail command: /home/dba/bin/sendmail (HTML body with a text fallback; attaches the HTML report and the compliance CSV)

2026-11-18 08:12:44 [INFO] E-mail sent to dba-team@example.com oncall@example.com: [rds_backup_compliance] TEST e-mail from jumpbox-01
2026-11-18 08:12:45 [INFO] E-mail sent to dba-team@example.com oncall@example.com: [rds_backup_compliance] NON-COMPLIANT: 3 non-compliant of 6, 50% compliant
2026-11-18 08:12:46 [INFO] E-mail sent to dba-team@example.com oncall@example.com: [rds_backup_compliance] COMPLIANT: 0 non-compliant of 1, 100% compliant
2026-11-18 08:12:47 [INFO] E-mail: not sent (alert-on=noncompliant and everything is compliant)
```
The NON-COMPLIANT e-mail (plain-text fallback; the HTML body has the same facts in a table). With sendmail the HTML report and the compliance CSV are attached under short names from `attach-prefix`:
```text
From: rds-reports@example.com
To: dba-team@example.com,oncall@example.com
Subject: [rds_backup_compliance] NON-COMPLIANT: 3 non-compliant of 6, 50% compliant

What to do:
  Due: The latest weekly or monthly backup failed or hasn't run yet, and its backup window is still open. Fix the issue and take an on-demand AWS Backup by Tuesday 5:30 AM IST so it is counted. To see these servers, open the HTML report and choose Due in the Issue filter.
  NON-COMPLIANT: fix the cause shown in Gaps before the next scheduled backup; missed slots can't be filled.
  Daily missed: fix the cause (stopped instance, retention, backup window) before tonight's backup window; automated backups can't be run manually.
  Manual RDS snapshots don't count; use on-demand AWS Backup only.

RDS backup compliance: NON-COMPLIANT
3 non-compliant of 6 servers, 50% compliant

Accounts: prod-payments (111111111111)
Resources: 6
Compliant: 3
Non-compliant: 3
Not yet due: 0
Unknown: 0
Compliance: 50% (3 of 6; not yet due not counted)

NON-COMPLIANT servers (3):

Account                       Server                Region     Engine        What's missing
----------------------------  --------------------  ---------  ------------  ----------------------------------------------------------
prod-payments (111111111111)  billing-aurora-mysql  us-east-1  aurora-mysql  weekly 3/4 missing Sat 07 Nov
prod-payments (111111111111)  legacy-mysql          us-east-1  mysql         daily: last automated 74h ago; daily 5/7 missing Mon 16 Nov, Tue 17 Nov
prod-payments (111111111111)  reports-pg            us-east-1  postgres      daily: retention 3d < 7d; daily 3/7 missing Wed 11 Nov, Thu 12 Nov, Fri 13 Nov, Sat 14 Nov

rds_backup_compliance_report.sh v1.7.2 · jumpbox-01 · 2026-11-18 08:12:44 IST
```
The test e-mail body: `Test e-mail from rds_backup_compliance_report.sh v1.7.2 on jumpbox-01 at 2026-11-18 08:12:44 IST. No AWS calls were made.`

**DUE SERVERS table and `alert-on-due`.** The HTML body of the alert e-mail has an amber **DUE SERVERS** table above the NON-COMPLIANT servers table, listing each server whose latest weekly or latest monthly backup is DUE, with the deadline (when the window closes, IST). It is left out when no server is due. With `alert-on=noncompliant`, `alert-on-due=yes` (shipped; also the value when the line is missing) sends the e-mail when servers are due even if nothing is NON-COMPLIANT and no AWS call failed; `alert-on-due=no` does not. A server is left out of the Due lists (Due tile and breakdown, DUE SERVERS table, the due-only e-mail and its subject) only when it has an active exception covering `all` (or legacy `backup` / `patch,backup`). Exceptions are meant for older gaps, so a server with an active typed exception (`daily`, `weekly`, `monthly`, `yearly`, or a combo, `yes` or `partial`) still appears when its latest weekly or monthly backup is DUE; its DUE SERVERS row shows a small purple `exception` tag under the due backup, and the Due tile shows `incl. N exception` (the text summary adds `(incl. N exception)` to the `Due:` line). Expired exceptions count as DUE normally. NON-COMPLIANT lists and the compliance % are not affected.

Sample from the test mock, Monday 14 Dec 2026, 6:00 AM IST, `--tolerance-days 2`, prod account with the `due_rules` servers (12 servers, 4 NON-COMPLIANT, 2 due). HTML body, the DUE SERVERS table and the heading under it:

```text
DUE SERVERS (2)
Account                       Server             Region     Engine    Due backup           Deadline (IST)
prod-payments (111111111111)  dec11-noweekly-pg  us-east-1  postgres  Weekly (Sat 12 Dec)  Tue 15 Dec 2026 05:30 IST
prod-payments (111111111111)  oldnoweekly-pg     us-east-1  postgres  Weekly (Sat 12 Dec)  Tue 15 Dec 2026 05:30 IST

NON-COMPLIANT servers (4)
```

Due-only case: only `dec11-noweekly-pg` (COMPLIANT, latest weekly DUE), `alert-on=noncompliant`:
```bash
./rds_backup_compliance_report.sh -P prod -A --tolerance-days 2 -i dec11-noweekly-pg --alert-email dba-team@example.com --alert-on noncompliant
./rds_backup_compliance_report.sh -P prod -A --tolerance-days 2 -i dec11-noweekly-pg --alert-email dba-team@example.com --alert-on noncompliant --alert-on-due no
```
```text
2026-12-14 06:00:00 [INFO] E-mail: sending because servers are due (alert-on-due=yes)
2026-12-14 06:00:00 [INFO] E-mail sent to dba-team@example.com: [rds_backup_compliance] DUE: 0 non-compliant of 1, 100% compliant, 1 due
2026-12-14 06:00:00 [INFO] E-mail: not sent (alert-on=noncompliant and everything is compliant)
```
The due-only e-mail (plain-text fallback; the HTML body shows the amber DUE banner and the DUE SERVERS (1) table):
```text
Subject: [rds_backup_compliance] DUE: 0 non-compliant of 1, 100% compliant, 1 due

What to do:
  Due: The latest weekly or monthly backup failed or hasn't run yet, and its backup window is still open. Fix the issue and take an on-demand AWS Backup by Tuesday 5:30 AM IST so it is counted. To see these servers, open the HTML report and choose Due in the Issue filter.
  NON-COMPLIANT: fix the cause shown in Gaps before the next scheduled backup; missed slots can't be filled.
  Daily missed: fix the cause (stopped instance, retention, backup window) before tonight's backup window; automated backups can't be run manually.
  Manual RDS snapshots don't count; use on-demand AWS Backup only.

RDS backup compliance: DUE
0 non-compliant of 1 servers, 100% compliant, 1 due

Accounts: prod-payments (111111111111)
Resources: 1
Compliant: 1
Non-compliant: 0
Not yet due: 0
Due: 1 (weekly 1, monthly 0)
Unknown: 0
Compliance: 100% (1 of 1; not yet due not counted)

No NON-COMPLIANT servers.

rds_backup_compliance_report.sh v1.16.0 · jumpbox-01 · 2026-12-14 06:00:00 IST
```

### 7. `keep-reports=30` and checking what it will delete

After each run, files in `output-dir` (top level only) whose names start with the prefix and end in `.html`, `.csv`, `.json` or `.txt` are deleted when they are older than `keep-reports` days. Other files are never touched. `--dry-run` previews it: it lists each file the next run would delete, with a count, and deletes nothing (the AWS calls are only printed, not made).
```bash
./rds_backup_compliance_report.sh --dry-run 2>&1 | grep keep-reports
ls reports/ | grep -c '_2026100'   # still 6: nothing deleted
./rds_backup_compliance_report.sh 2>&1 | grep keep-reports
```
```text
# before: 6 report files from October, notes.txt (old, not a report), one report from 10 Nov
$ ./rds_backup_compliance_report.sh --dry-run 2>&1 | grep keep-reports
2026-11-18 08:12:37 [INFO] keep-reports: would delete rds_backup_compliance_111111111111_20261001_020000_backups.csv
2026-11-18 08:12:37 [INFO] keep-reports: would delete rds_backup_compliance_111111111111_20261008_020000.html
...
2026-11-18 08:12:37 [INFO] keep-reports: 6 old report file(s) would be deleted from ./reports (keeping 30 days); nothing was deleted
$ ls reports/ | grep -c '_2026100'
6
$ ./rds_backup_compliance_report.sh 2>&1 | grep keep-reports
2026-11-18 08:12:38 [INFO] keep-reports: deleted rds_backup_compliance_111111111111_20261001_020000_backups.csv (older than 30 days)
2026-11-18 08:12:38 [INFO] keep-reports: deleted rds_backup_compliance_111111111111_20261008_020000.html (older than 30 days)
...
2026-11-18 08:12:38 [INFO] keep-reports: 6 old report file(s) deleted from ./reports (keeping 30 days)

# after: notes.txt, the 10 Nov report, today's 5 files and run.log are still there
2026-10-01 notes.txt
2026-11-10 rds_backup_compliance_111111111111_20261110_020000.html
2026-11-18 rds_backup_compliance_111111111111_20261118_024237.csv
...
2026-11-18 run.log
```
`--keep-reports 0` (or `keep-reports=0` in the conf) keeps everything. If you change `prefix`, use the new prefix in the `find` command.

### 8. Manual snapshot audit: `manual-older-than=90`

The shipped conf also writes `<name>_manual_older_than_90d.csv`, listing manual snapshots older than 90 days, oldest first. `source_status` is `ORPHANED` when the source server no longer exists.
```bash
grep -n '^manual-older-than=' rds_backup_compliance_report.conf
./rds_backup_compliance_report.sh -F csv 2>&1 | grep -E 'manual|Output'
f=$(ls -t reports/*_manual_older_than_90d.csv | head -1); wc -l < "$f"; head -4 "$f"
./rds_backup_compliance_report.sh -F csv --manual-older-than 365 2>&1 | grep -E 'manual'     # one run with 365 days
```
```text
61:manual-older-than=90
2026-11-18 07:53:21 [INFO] manual snapshots older than 90 days: 7
Output (4 files):
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022320_manual_older_than_90d.csv
8
"account_id","region","identifier","type","engine","snapshot","created_utc","created_ist","age_days","status","size_gb","source_status"
"111111111111","us-east-1","legacy-mysql","instance","mysql","legacy-mysql-manual-600d","2025-03-28 01:00 UTC","2025-03-28 06:30 IST","600","available","100","EXISTING"
"111111111111","us-east-1","analytics-aurora","cluster","aurora-postgresql","analytics-aurora-final","2025-10-14 01:00 UTC","2025-10-14 06:30 IST","400","available","500","ORPHANED"
"111111111111","us-east-1","orders-aurora-pg15","cluster","aurora-postgresql","orders-aurora-pg15-manual-400d","2025-10-14 01:00 UTC","2025-10-14 06:30 IST","400","available","100","EXISTING"

2026-11-18 07:53:22 [INFO] manual snapshots older than 365 days: 3
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022321_manual_older_than_365d.csv
```
Set `manual-older-than=` (empty) to turn the audit off. With `-o ''` (print to the screen) no CSV is written: the rows are printed on the screen (stderr) and the report on stdout stays clean:
```bash
./rds_backup_compliance_report.sh -F text -o '' --manual-older-than 365 2>&1 >/dev/null | grep -E 'manual|^"' | head -4
```
```text
2026-11-18 08:12:56 [INFO] manual snapshots older than 365 days: 3 (screen only, no file written)
"account_id","region","identifier","type","engine","snapshot","created_utc","created_ist","age_days","status","size_gb","source_status"
"111111111111","us-east-1","legacy-mysql","instance","mysql","legacy-mysql-manual-600d","2025-03-28 02:42 UTC","2025-03-28 08:12 IST","600","available","100","EXISTING"
"111111111111","us-east-1","analytics-aurora","cluster","aurora-postgresql","analytics-aurora-final","2025-10-14 02:42 UTC","2025-10-14 08:12 IST","400","available","500","ORPHANED"
```

### 9. Daily cron job on a Linux jump box

cron starts with an almost empty environment. Set `PATH` so `aws` and `jq` are found, `cd` to the script folder (relative paths in the conf such as `./reports` start there), and append the output to a file. `crontab -e`, then:
```text
PATH=/usr/local/bin:/usr/bin:/bin
# 01:30 every day (the jump box's time zone)
30 1 * * * cd /home/dba/rds-backup-compliance && ./rds_backup_compliance_report.sh --fail-on-noncompliant >> reports/cron.out 2>&1; echo "exit $? at $(date)" >> reports/cron.out
```
The run log is also in `./reports/run.log` (`log-file` in the conf). `cron.out` also catches errors that happen before logging starts, such as a missing settings file. The `aws` profiles must work for the cron user, for example through an instance role or `~/.aws/config`. Do not put `%` in a crontab line: cron treats it as a newline, which is why plain `date` is used above.

`reports/cron.out` after a run, from the same line executed by `/bin/sh` with an empty environment as cron does:
```text
2026-11-18 07:53:46 [INFO] account 111111111111 (profile prod): 1 region(s)
...
2026-11-18 07:53:47 [INFO] resources: 6, non-compliant: 3
2026-11-18 07:53:47 [INFO] keep-reports: 0 old report file(s) deleted from ./reports (keeping 30 days)
Output (5 files):
  /home/dba/rds-backup-compliance/reports/rds_backup_compliance_111111111111_20261118_022346.html
  ...
exit 5 at Wed Nov 18 07:53:47 IST 2026
```
Add `alert-email` (example 6) so someone hears about exit 5 without reading the file.

### 10. Exceptions file: where it goes and how to check it

`compliance_exceptions.conf` next to the script is loaded automatically (the shipped file has one commented example, so no exception is active). Elsewhere, point to it with `--exceptions FILE` (or `exceptions=FILE` in the conf). Each line for `all` (or legacy `backup` / `patch,backup`) has 5 fields: `account_id | identifier | scope | expires | reason`. A line that names backup types (`daily`, `weekly`, `monthly`, `yearly`) has 6 fields, with `start_date` right before `expires`: `account_id | identifier | scope | start_date | expires | reason` (see [Exception start_date](#exception-start_date)).
```bash
# Uncomment the example in compliance_exceptions.conf, or add your own line:
echo '111111111111 | legacy-mysql | backup | 2027-03-31 | Decommission in Q1, CHG-2001 (owner: dba-team)' >> compliance_exceptions.conf
./rds_backup_compliance_report.sh --check-config | grep -E '^Exceptions|^  line |^OK'
./rds_backup_compliance_report.sh -F text -o '' 2>/dev/null | grep -E '^(Compliance|Resources)|^prod-payments.*legacy-mysql' | cut -f1-3,10
```
```text
Exceptions file: /home/dba/rds-backup-compliance/compliance_exceptions.conf (auto-loaded from the script folder)
Exceptions (1); today is 2026-11-18 UTC:
  line 25: 111111111111 legacy-mysql scope=backup expires 2027-03-31 - Decommission in Q1, CHG-2001 (owner: dba-team)
OK: configuration is valid (no AWS calls made)

Compliance: 67% (4 of 6)
Resources 6: compliant 4 (incl. 1 exceptions), non-compliant 2, not yet due 0, unknown 0
prod-payments (111111111111)	us-east-1	legacy-mysql	COMPLIANT (EXCEPTION)
```
A bad line stops the run with `file:line` (exit 1):
```text
$ echo '111111111111 | reports-pg | backup | 31-03-2027 | bad date' >> compliance_exceptions.conf; ./rds_backup_compliance_report.sh --check-config; echo "exit $?"
2026-11-18 07:54:07 [ERROR] Exceptions /home/dba/rds-backup-compliance/compliance_exceptions.conf:26: expires must be a date YYYY-MM-DD (got '31-03-2027'); an expiry date is mandatory
exit 1
```
The file kept somewhere else:
```text
$ ./rds_backup_compliance_report.sh --exceptions ~/configs/compliance_exceptions.conf --check-config | grep -E '^Exceptions|^  line '
Exceptions file: /home/dba/configs/compliance_exceptions.conf (--exceptions)
Exceptions (1); today is 2026-11-18 UTC:
  line 25: 111111111111 legacy-mysql scope=backup expires 2027-03-31 - Decommission in Q1, CHG-2001 (owner: dba-team)
```

### 11. `check-mode=counts`: count backups instead of checking dates (v1.8.0)

`check-mode=schedule` (the default) wants a point for each scheduled day. With `check-mode=counts` a server is compliant when it has enough backups in a window, on any weekday: 7 of the last 7 days, 4 weekly points in the last 30 days, 12 monthly points in the last 12 months. `weekly-weekday`, `monthly-rule` and `tolerance-days` are ignored. The case it is made for: the Saturday 21 Nov weekly job of `shop-aurora-mysql` failed and an on-demand backup (30-day retention) was started on Monday 23 Nov. Both samples are real output of the same data on Thursday 26 Nov 2026; only the check mode differs (rows cut to a few servers and columns, tab separated):
```bash
./rds_backup_compliance_report.sh -P prod -r us-east-1 -F text --check-mode schedule | cut -f3,7-11
```
```text
IDENTIFIER	DAILY	WEEKLY	MONTHLY	STATUS	GAPS
billing-aurora-mysql	7/7	3/4 · missing Sat 14 Nov	12/12	NON-COMPLIANT	weekly 3/4 missing Sat 14 Nov
fresh-pg	5/5 so far (target 7)	0/0 so far (target 4)	0/0 so far (target 12)	COMPLIANT	daily full on 28 Nov 2026; weekly full on 21 Dec 2026; monthly full on 07 Nov 2027
shop-aurora-mysql	7/7	3/4 · missing Sat 21 Nov	12/12	NON-COMPLIANT	weekly 3/4 missing Sat 21 Nov
```
```bash
./rds_backup_compliance_report.sh -P prod -r us-east-1 -F text --check-mode counts | cut -f3,7-11
```
```text
IDENTIFIER	DAILY	WEEKLY	MONTHLY	STATUS	GAPS
billing-aurora-mysql	7/7	3/4	12/12	NON-COMPLIANT	weekly 3/4 in last 30d
fresh-pg	5/5 so far (target 7)	0/0 so far (target 4)	0/0 so far (target 12)	COMPLIANT	daily full on 28 Nov 2026; weekly full on 20 Dec 2026; monthly full on 01 Dec 2027
shop-aurora-mysql	7/7	4/4	12/12	COMPLIANT	
```
In `schedule` mode the Monday backup is 2 days from Saturday, outside the ±1 day tolerance, so `shop-aurora-mysql` stays NON-COMPLIANT (`weekly 3/4 missing Sat 21 Nov`). In `counts` mode it is 4/4 and COMPLIANT. `billing-aurora-mysql` really has only 3 weekly points in the window and fails in both modes; counts mode names the window instead of a date: `weekly 3/4 in last 30d`. Young servers (`fresh-pg`) stay NOT YET DUE in both modes. The text report's `Rule:` line (and the HTML header) says `check-mode counts: daily at least 7 of the last 7 days ...`.

Turn it on for good in the conf (`check-mode=counts`), or for one run with `--check-mode counts`. `--check-config` shows which one is in effect:
```bash
./rds_backup_compliance_report.sh --check-mode counts --check-config | grep check-mode
```
```text
  check-mode                 counts                         CLI
```

### 12. Latest weekly and Latest monthly columns

Two columns sit next to the Weekly and Monthly counts (HTML, CSV and text): **Latest weekly** and **Latest monthly**. They use the same recovery points as those counts (COMPLETED or AVAILABLE, classed by retention) and check only the latest expected `weekly-weekday` or `monthly-rule` day, within `tolerance-days`, in UTC. The cell is only `OK`, `MISSED`, `DUE`, `NOT YET DUE`, `N/A` or `UNKNOWN` (no dates, except `NOT YET DUE`, which adds the first scheduled day the server owes, for example `NOT YET DUE (first due Sun 03 Jan 2027)`). A miss is an Issues note `latest weekly missed` or `latest monthly missed`, with no date; it does not change Status. Replicas show `N/A`, unreadable points show `UNKNOWN`, and an open tolerance window with no backup yet shows `DUE`, but only when the scheduled day is after the server was created. When that day is on or before the creation day, the slot is not owed by this server and the cell is `NOT YET DUE (first due ...)`; it is not counted in the Due filter or the e-mail Due tile. There are no new conf keys. The HTML Issue filter has a "Due" option, which lists the servers whose Latest weekly or Latest monthly is DUE, the same servers you get by filtering those columns for DUE in the CSV. The "Latest weekly missed" and "Latest monthly missed" options were removed; missed servers show under Status = NON-COMPLIANT and in the Gaps column.

CSV headers are `latest_weekly` and `latest_monthly`. Cells are a status word only, so Excel does not convert them.

In `counts` mode the weekday, rule and tolerance stay ignored for the count, but Latest weekly and Latest monthly still use them. That is the case these columns are for: a Monday rerun can make the weekly count 4/4 COMPLIANT while Latest weekly stays MISSED.

Both samples are real output of the same data on Thursday 26 Nov 2026 (the Saturday 21 Nov job of `shop-aurora-mysql` failed; an on-demand 30-day point was taken on Monday 23 Nov). Rows and columns are cut; tab separated:

```bash
./rds_backup_compliance_report.sh -P prod -r us-east-1 -F text --check-mode schedule | cut -f3,7-13
```
```text
IDENTIFIER	DAILY	WEEKLY	LATEST_WEEKLY	MONTHLY	LATEST_MONTHLY	STATUS	GAPS
billing-aurora-mysql	7/7	3/4 · missing Sat 14 Nov	OK	12/12	OK	NON-COMPLIANT	weekly 3/4 missing Sat 14 Nov
fresh-pg	5/5 so far (target 7)	0/0 so far (target 4)	NOT YET DUE (first due Sat 28 Nov 2026)	0/0 so far (target 12)	NOT YET DUE (first due Sun 06 Dec 2026)	COMPLIANT	daily full on 28 Nov 2026; weekly full on 21 Dec 2026; monthly full on 07 Nov 2027
orders-aurora-pg15	7/7	4/4	OK	12/12	OK	COMPLIANT	
shop-aurora-mysql	7/7	3/4 · missing Sat 21 Nov	MISSED	12/12	OK	NON-COMPLIANT	weekly 3/4 missing Sat 21 Nov; latest weekly missed
```
```bash
./rds_backup_compliance_report.sh -P prod -r us-east-1 -F text --check-mode counts | cut -f3,7-13
```
```text
IDENTIFIER	DAILY	WEEKLY	LATEST_WEEKLY	MONTHLY	LATEST_MONTHLY	STATUS	GAPS
billing-aurora-mysql	7/7	3/4	OK	12/12	OK	NON-COMPLIANT	weekly 3/4 in last 30d
fresh-pg	5/5 so far (target 7)	0/0 so far (target 4)	NOT YET DUE (first due Sat 28 Nov 2026)	0/0 so far (target 12)	NOT YET DUE (first due Sun 06 Dec 2026)	COMPLIANT	daily full on 28 Nov 2026; weekly full on 20 Dec 2026; monthly full on 01 Dec 2027
orders-aurora-pg15	7/7	4/4	OK	12/12	OK	COMPLIANT	
shop-aurora-mysql	7/7	4/4	MISSED	12/12	OK	COMPLIANT	latest weekly missed
```

`billing-aurora-mysql` is missing an older Saturday, so the weekly count is 3/4, but Latest weekly is `OK` because the latest Saturday did land. `shop-aurora-mysql` missed that latest Saturday: in `schedule` mode it stays NON-COMPLIANT (`weekly 3/4 missing Sat 21 Nov`, plus `latest weekly missed`). In `counts` mode the Monday point brings the count back to 4/4 and Status is COMPLIANT; Latest weekly stays `MISSED` and Issues is only `latest weekly missed`. `fresh-pg` was created on the latest Saturday (21 Nov) and after the latest first Sunday (1 Nov), so both Latest columns are `NOT YET DUE` with the first day it owes, and there is no latest-missed note. It is still building up, but every backup it owed so far is there, so Status is COMPLIANT.

### 13. Monday check for missing weekly and monthly backups

One cron job on Monday at 6:00 AM IST replaces the weekend runs. With `--tolerance-days 2`, a backup taken on Monday still counts for Saturday's weekly backup and, in the first week of a month, for the first Sunday's monthly backup. The e-mail carries the HTML and CSV reports as attachments (the conf defaults `attach-html=yes` and `attach-csv=yes`). On Monday the team opens the attached CSV (or the HTML), filters the **Latest weekly** and **Latest monthly** columns for `DUE` or `MISSED`, and takes the missing backups by **Tuesday 5:30 AM IST**.

`DUE` means the latest slot's window is still open and no backup is there yet, and the scheduled day is after the server was created. `MISSED` means the window has closed without a backup. A latest miss is only an Issues note; it does not change Status by itself. See example 12.

```text
CRON_TZ=Asia/Kolkata
# Monday 6:00 AM IST: full report, tolerance 2 days, HTML + CSV attached
0 6 * * 1  /home/ec2-user/rds-backup-compliance/rds_backup_compliance_report.sh --tolerance-days 2 --alert-on always >> /home/ec2-user/logs/backup_monday.log 2>&1
```

The sample below is real output of that command against the test mock, 3 accounts, with the clock set to Monday 14 Dec 2026, 6:00 AM IST. In this mock, `orders-aurora-pg15` and `hr-aurora-pg` have no weekly backup for Saturday 12 Dec and no monthly backup for Sunday 6 Dec. The Saturday window (tolerance 2 days) is still open on Monday, so Latest weekly is `DUE`; the first-Sunday window has closed, so Latest monthly is `MISSED`.

```bash
./rds_backup_compliance_report.sh -P prod,nonprod,dev --tolerance-days 2 --alert-on always
```

The e-mail starts with a **What to do** box: four fixed instruction lines, always shown whatever the server statuses (HTML body and text fallback), with no new setting.

The counts include a **Due** count: servers whose Latest weekly or Latest monthly is `DUE`, counted once each, with a weekly / monthly breakdown (a server due for both is in both breakdown numbers). Here `orders-aurora-pg15` and `hr-aurora-pg` are weekly DUE and `fresh-pg` is monthly NOT YET DUE (its December monthly day was before it was created), so Due is 2 (weekly 2, monthly 0). It is a count only, with no server list; use the Issue filter or the CSV to see which servers.

E-mail text part:
```text
Subject: [rds_backup_compliance] NON-COMPLIANT: 6 non-compliant of 14, 50% compliant

What to do:
  Due: The latest weekly or monthly backup failed or hasn't run yet, and its backup window is still open. Fix the issue and take an on-demand AWS Backup by Tuesday 5:30 AM IST so it is counted. To see these servers, open the HTML report and choose Due in the Issue filter.
  NON-COMPLIANT: fix the cause shown in Gaps before the next scheduled backup; missed slots can't be filled.
  Daily missed: fix the cause (stopped instance, retention, backup window) before tonight's backup window; automated backups can't be run manually.
  Manual RDS snapshots don't count; use on-demand AWS Backup only.

RDS backup compliance: NON-COMPLIANT
6 non-compliant of 14 servers, 50% compliant

Accounts: prod-payments (111111111111), nonprod-shared (222222222222), 333333333333
Resources: 14
Compliant: 6
Non-compliant: 6
Not yet due: 2
Due: 2 (weekly 2, monthly 0)
Unknown: 0
Compliance: 50% (6 of 12; not yet due not counted)

NON-COMPLIANT servers (6):

Account                        Server                Region      Engine             What's missing                                                                            
-----------------------------  --------------------  ----------  -----------------  ------------------------------------------------------------------------------------------
prod-payments (111111111111)   billing-aurora-mysql  us-east-1   aurora-mysql       weekly 3/4 missing Sat 05 Dec                                                             
prod-payments (111111111111)   legacy-mysql          us-east-1   mysql              daily: last automated 74h ago; daily 4/7 missing Fri 11 Dec, Sat 12 Dec, Sun 13 Dec       
prod-payments (111111111111)   orders-aurora-pg15    us-east-1   aurora-postgresql  monthly 11/12 missing Dec 2026; latest monthly missed                                     
prod-payments (111111111111)   reports-pg            us-east-1   postgres           daily: retention 3d < 7d; daily 3/7 missing Mon 07 Dec, Tue 08 Dec, Wed 09 Dec, Thu 10 Dec
nonprod-shared (222222222222)  hr-aurora-pg          ap-south-1  aurora-postgresql  monthly 11/12 missing Dec 2026; latest monthly missed                                     
nonprod-shared (222222222222)  payroll-sqlserver     ap-south-1  sqlserver-se       monthly 10/12 missing Jul 2026, Oct 2026                                                  


rds_backup_compliance_report.sh v1.16.0 · jumpbox-01 · 2026-12-14 06:00:00 IST
```
Attachments: `backup_compliance_2026-12-14.html` and `backup_compliance_2026-12-14.csv`.

Attached compliance CSV, columns cut to the ones to filter (account IDs are written as `="..."` so Excel keeps leading zeros):
```text
account_id,region,identifier,weekly_status,latest_weekly,monthly_status,latest_monthly,status
="111111111111",us-east-1,billing-aurora-mysql,FAIL,OK,OK,OK,NON-COMPLIANT
="111111111111",us-east-1,fresh-pg,DUE,OK,DUE,NOT YET DUE (first due Sun 03 Jan 2027),COMPLIANT
="111111111111",us-east-1,legacy-mysql,OK,OK,OK,OK,NON-COMPLIANT
="111111111111",us-east-1,new-aurora-pg16,DUE,OK,DUE,OK,COMPLIANT
="111111111111",us-east-1,orders-aurora-pg15,OK,DUE,FAIL,MISSED,NON-COMPLIANT
="111111111111",us-west-2,orders-dr-pg15,N/A,N/A,N/A,N/A,COMPLIANT
="111111111111",us-east-1,reports-pg,OK,OK,OK,OK,NON-COMPLIANT
="111111111111",us-east-1,shop-aurora-mysql,OK,OK,OK,OK,COMPLIANT
="111111111111",us-west-2,shop-dr-mysql,N/A,N/A,N/A,N/A,COMPLIANT
="222222222222",ap-south-1,hr-aurora-pg,OK,DUE,FAIL,MISSED,NON-COMPLIANT
="222222222222",ap-south-1,payroll-sqlserver,OK,OK,FAIL,OK,NON-COMPLIANT
="333333333333",eu-west-1,dev-aurora-mysql,OK,OK,OK,OK,COMPLIANT
="333333333333",eu-west-1,erp-oracle,OK,OK,OK,OK,COMPLIANT
="333333333333",eu-west-1,erp-oracle-rr,N/A,N/A,N/A,N/A,COMPLIANT
```
Filter `latest_weekly` or `latest_monthly` for `DUE` or `MISSED`: `orders-aurora-pg15` and `hr-aurora-pg` need this Saturday's weekly backup, and both missed the first Sunday monthly backup. `fresh-pg` (created 09 Dec, after the 06 Dec monthly day) shows `NOT YET DUE (first due Sun 03 Jan 2027)` for Latest monthly, so it is not in the Due list.

In the HTML report, the **Issue** dropdown option **Due** does the same: it shows `orders-aurora-pg15` and `hr-aurora-pg` (2 of 13 shown). The Latest weekly and Latest monthly columns show which slot is DUE for each one. The **Due** option leaves out only servers with an active exception covering `all`; servers with an active typed exception (`weekly`, `monthly`, ...) still appear when their latest weekly or monthly backup is DUE. The Latest weekly / Latest monthly cells still show `DUE`.

To rerun a missing backup, start an on-demand AWS Backup job whose retention falls in the weekly or monthly class from the conf (`weekly-days=25-40`, `monthly-days=300-400`):
```bash
# weekly: 30 days is inside the 25-40 day weekly class
aws backup start-backup-job --backup-vault-name <vault> --resource-arn <arn> --iam-role-arn <role> --lifecycle DeleteAfterDays=30
# monthly: 365 days is inside the 300-400 day monthly class
aws backup start-backup-job --backup-vault-name <vault> --resource-arn <arn> --iam-role-arn <role> --lifecycle DeleteAfterDays=365
```

### 14. Many accounts: a fast HTML page with `html-row-batch` (v1.9.0)

A report for many accounts (for example `--merge` of a whole organisation) can hold thousands of servers. The page now shows the first `html-row-batch` servers in the Compliance table (shipped: `500`) and adds the same number again each time you scroll near the end of the table. The cards, the count, the Per region table, Issues, the filters and both Export CSV buttons still use every server. Change the batch in the conf:

```text
html-row-batch=500
```

or for one run:

```bash
./rds_backup_compliance_report.sh --merge ./saved --html-row-batch 200
```
```text
2026-11-26 17:30:00 [INFO] merged 10 file(s): 000000012345, 000000020264, 000000028183, 000000036102, 000000044021, 000000051940, 000000059859, 000000067778, 000000075697, 000000083616
2026-11-26 17:30:00 [INFO] manual snapshots older than 90 days: 657
2026-11-26 17:30:00 [INFO] resources: 1000, non-compliant: 350
2026-11-26 17:30:00 [INFO] 60 orphaned snapshots, 25.6 TB, ~$550/month (estimate)
2026-11-26 17:30:00 [INFO] keep-reports: 0 old report file(s) deleted from ./reports (keeping 30 days)
Output (5 files):
  /home/ec2-user/rds-backup-compliance/reports/rds_backup_compliance_merged_10_accounts_20261126_120000.html
  /home/ec2-user/rds-backup-compliance/reports/rds_backup_compliance_merged_10_accounts_20261126_120000.csv
  /home/ec2-user/rds-backup-compliance/reports/rds_backup_compliance_merged_10_accounts_20261126_120000_backups.csv
  /home/ec2-user/rds-backup-compliance/reports/rds_backup_compliance_merged_10_accounts_20261126_120000_orphaned_snapshots.csv
  /home/ec2-user/rds-backup-compliance/reports/rds_backup_compliance_merged_10_accounts_20261126_120000_manual_older_than_90d.csv
```

What the page does with that run (1000 servers, batch 200), read from the page in headless Chrome:

```text
page opens                     count "1000 of 1000 shown"   rows in the table: 200
scroll to the end of the table count "1000 of 1000 shown"   rows in the table: 400
Status = NON-COMPLIANT         count "350 of 1000 shown"    rows in the table: 200 (starts again from the first batch)
Export CSV                     350 servers (every filtered server, not only the 200 in the table)
```

The count is the number of servers that match the filters. The HTML file is 3.3 MB (10.2 MB before this change). `--check-config` shows the value and where it came from:

```text
  html-row-batch             200                            CLI
```

A value outside 1-999999999 stops the run with exit code 1:

```text
2026-11-26 17:30:00 [ERROR] --html-row-batch must be 1-999999999 (got '0')
```

Tip: the browser's own find (Ctrl+F) only finds servers already in the table; use the page's Search box, which looks at every server.

### 15. A short CSV by default, every column with `--full-csv` (v1.12.0)

The compliance CSV has 25 columns, so it opens in Excel without scrolling. It is also what the e-mail attaches.

```bash
./rds_backup_compliance_report.sh -P prod -r us-east-1 -F csv -o ./out
```

```text
"account_id","account_name","region","identifier","engine","type","global_role","status","not_yet_due","daily_status","weekly_status","monthly_status","daily_found","daily_expected","weekly_found","weekly_expected","monthly_found","monthly_expected","latest_weekly","latest_monthly","last_automated_ist","retention_days","backup_plans","gaps","warnings"
"111111111111","prod-core","us-east-1","billing-aurora-mysql","aurora-mysql","cluster","primary","NON-COMPLIANT","","OK","FAIL","OK","7","7","3","4","12","12","OK","OK","2026-11-26 12:30 IST","7","prod-rds-plan / monthly-first-sun, prod-rds-plan / weekly-sat","weekly 3/4 missing Sat 14 Nov",""
"111111111111","prod-core","us-east-1","fresh-pg","postgres","instance","primary","COMPLIANT","daily full on 28 Nov 2026; weekly full on 21 Dec 2026; monthly full on 07 Nov 2027","DUE","DUE","DUE","5","5","0","0","0","0","NOT YET DUE (first due Sat 28 Nov 2026)","NOT YET DUE (first due Sun 06 Dec 2026)","2026-11-26 14:30 IST","7","prod-rds-plan / weekly-sat","",""
"111111111111","prod-core","us-east-1","legacy-mysql","mysql","instance","primary","NON-COMPLIANT","","FAIL","OK","OK","5","7","4","4","12","12","OK","OK","2026-11-23 15:30 IST","7","prod-rds-plan / monthly-first-sun, prod-rds-plan / weekly-sat","daily: last automated 74h ago; daily 5/7 missing Tue 24 Nov, Wed 25 Nov",""
```

Every column (about 54: the found / expected / target numbers per schedule, retention, excess, PITR and so on) is still available:

```bash
./rds_backup_compliance_report.sh -P prod -r us-east-1 -F csv -o ./out --full-csv
```

With an exceptions file, the six exception columns (`exception`, `exception_reason`, `exception_start_date`, `exception_expires`, `exception_flag`, `actual_status`) come last in both files. The HTML report's Download CSV picker always lists every column, whichever file the script wrote.
## Role column: `primary` instead of `none` (v1.7.0)

The `global_role` column (CSV, JSON, text and HTML) now says `primary` for every instance or cluster that is not a replica or a global-database secondary. Before, standalone instances, plain clusters and Oracle sources showed `none`. The column name is unchanged. Statuses, counts and filters are unchanged.

Before (v1.6.0 and older), compliance CSV, selected columns:

```text
account_id    identifier            type      engine              global_cluster  global_role  status
111111111111  billing-aurora-mysql  cluster   aurora-mysql        -               none         NON-COMPLIANT
111111111111  legacy-mysql          instance  mysql               -               none         NON-COMPLIANT
111111111111  orders-aurora-pg15    cluster   aurora-postgresql   orders-global   primary      COMPLIANT
111111111111  orders-dr-pg15        cluster   aurora-postgresql   orders-global   secondary    COMPLIANT
333333333333  erp-oracle            instance  oracle-ee           -               none         COMPLIANT
333333333333  erp-oracle-rr         instance  oracle-ee           -               replica      NON-COMPLIANT
```

After (v1.7.0), same data:

```text
account_id    identifier            type      engine              global_cluster  global_role  status
111111111111  billing-aurora-mysql  cluster   aurora-mysql        -               primary      NON-COMPLIANT
111111111111  legacy-mysql          instance  mysql               -               primary      NON-COMPLIANT
111111111111  orders-aurora-pg15    cluster   aurora-postgresql   orders-global   primary      COMPLIANT
111111111111  orders-dr-pg15        cluster   aurora-postgresql   orders-global   secondary    COMPLIANT
333333333333  erp-oracle            instance  oracle-ee           -               primary      COMPLIANT
333333333333  erp-oracle-rr         instance  oracle-ee           -               replica      NON-COMPLIANT
```

If a script or spreadsheet filtered on `global_role = none`, change it to `primary`. To find only members of an Aurora global database, filter on a non-empty `global_cluster`. Reports merged from older saved data (`--merge`) also show `primary` where that data says `none`. An instance that replicates from a Multi-AZ cluster now shows `replica`.

## HTML filters: Resource and Role

In the HTML report (Compliance tab), the filter that was called **Type** is now **Resource** (`instance` / `cluster`), and **Global role** is now **Role**. The Role filter lists the roles in the report (Primary, Secondary, Replica) and is shown even when there are no Aurora global databases, so Oracle read replicas can be filtered. It matches every engine. The CSV / JSON column names `type` and `global_role` are unchanged.

```text
Engine = oracle-ee, Role = Replica    -> only the Oracle read replicas
Engine = oracle-ee, Role = Primary    -> only the Oracle primary instances
Role = Secondary                     -> only the Aurora global database secondaries
Resource = cluster                   -> only Aurora / Multi-AZ DB clusters
```

## The settings file (v1.7.1)

One file holds every setting: `rds_backup_compliance_report.conf`, in the **same folder as `rds_backup_compliance_report.sh`**. It comes in the zip with every value filled in, is loaded automatically, and is required.

### All settings

Every setting, as shipped. Only change values; keep every key. `alert-on-due` is optional (missing = `yes`).

| Setting | Shipped | Meaning |
|---|---|---|
| `profile` | empty | AWS CLI profiles, comma-separated, one per account. Empty = the current login |
| `all-regions` / `region` | `no` / empty | `yes` = every enabled region; `no` = only `region` (empty: the profile's default region) |
| `engine` / `identifier` | empty | Filters, comma-separated globs (e.g. `aurora-*`, `postgres`). Empty = all |
| `check-mode` | `schedule` | `schedule` = a backup on each scheduled day; `counts` = at least N backups in a window, any weekday (see [Check mode](#check-mode-counts)) |
| `daily` / `daily-max-age` | `7` / `26` | Daily automated backups expected, and the newest one's maximum age in hours |
| `weekly-weekday` / `weekly-retention-days` | `sat` / `30` | Weekly backup day and how many days it is kept |
| `monthly-rule` / `monthly` / `monthly-retention-days` | `first-sun` / `12` / `365` | Monthly backup day, months checked, and how long it is kept |
| `replica-exempt-engines` | `oracle-*,aurora-*` | Read replicas / global secondaries of these engines are always COMPLIANT. Empty = daily check only |
| `format` | `html,csv` | `text`, `csv`, `json`, `html`, comma-separated. Several formats need `output-dir` |
| `output-dir` | `./reports` | Folder for report files. Empty = print one format to the screen |
| `tz` | `Asia/Kolkata` | Second time zone shown next to UTC |
| `non-compliant-only` | `no` | `yes` = list only NON-COMPLIANT servers (totals still count everything) |
| `html-row-batch` | `500` | HTML page: servers shown first, and added each time you scroll to the end of the table. Filters, counts and Export CSV always cover every server. Lower it if a big page opens slowly |
| `log-file` | `./reports/run.log` | Log of every run (appended). Empty = no log file |
| `manual-older-than` | `90` | Also list manual snapshots older than N days (separate CSV). Empty = off |
| `snapshot-price-per-gb` | `0.021` | USD per GB-month, for the orphaned-snapshot cost estimate |
| `keep-reports` | `30` | Delete this tool's reports older than N days from `output-dir`. 0 = keep all |
| `alert-email` | empty | Who gets the summary e-mail (comma-separated). Empty = no e-mail |
| `alert-from` | empty | From address. Empty = the mail system's default |
| `alert-on` | `always` | `noncompliant` = only when a server is NON-COMPLIANT or an AWS call failed; `always` = after every run |
| `alert-on-due` | `yes` | With `alert-on=noncompliant`, also send the e-mail when servers are due. `no` = do not |
| `attach-html` / `attach-csv` | `yes` / `yes` | Attach the HTML report and the compliance CSV (sendmail only) |
| `attach-prefix` | `backup_compliance` | Short attachment names: `NAME_YYYY-MM-DD.html` / `.csv` |
| `exceptions` | empty | Exceptions file. Empty = `compliance_exceptions.conf` next to the script |
| `weekly` | `4` | `auto` = every weekly-weekday in the weekly window; N = the last N |
| `weekly-window-days` | empty | Weekly window in days. Empty = `weekly-retention-days` |
| `weekly-days` / `monthly-days` | `25-40` / `300-400` | Retention ranges (days) that make a recovery point weekly / monthly |
| `tolerance-days` | `1` | Days a backup may be early or late and still count for a scheduled day (0-3). Ignored when `check-mode=counts` |
| `daily-retention-days` | empty | Expected RDS backup retention. Empty = `daily` |
| `retention-tolerance-days` | `1` | Allowed difference from the expected retention |
| `yearly` | `0` | Yearly points expected. 0 = off |
| `parallel` | `4` | Regions of one account scanned at the same time (1-32) |
| `prefix` | `rds_backup_compliance` | Start of every report file name |
| `aws-timeout` / `max-attempts` | `30` / `5` | AWS CLI timeout (seconds) and retries |
| `mail-timeout` | `60` | Seconds the mail command may take |
| `fail-on-noncompliant` | `no` | `yes` = exit code 5 when a server is NON-COMPLIANT |
| `save-data` | `no` | `yes` = also save the raw data for a later `--merge` |

Account names go at the bottom of the same file, one per line: `111111111111 = prod-payments`. A command-line option overrides a setting for one run (e.g. `--daily 14`), and `--config FILE` uses another complete copy of the file.

### Policy

- **Scheduled days.** A backup counts for a scheduled day if it was taken that UTC day, or up to `tolerance-days` (default 1) before or after. A scheduled day that has not ended yet is not expected yet.
- **Creation date.** Days on or before the day a server was created are never expected.
- **Recovery point class** comes from its retention: 25-40 days = weekly, 300-400 days = monthly, over 400 days = yearly (only when `yearly` > 0). Anything else is not counted and gets a yellow warning.
- **Roles.** Global secondaries and read replicas get the daily check only; engines in `replica-exempt-engines` skip every check and are COMPLIANT.

### Check mode: counts

With `check-mode=counts` a server is compliant when it has enough backups in a window, on any weekday: `daily` of the last `daily` days, `weekly` weekly points in the last `weekly-window-days` days, and `monthly` monthly points in the last `monthly` months. A missed Saturday re-run on Monday brings the weekly check back to 4/4. `weekly-weekday`, `monthly-rule` and `tolerance-days` are ignored. Gaps name the window: `weekly 3/4 in last 30d`. See [example 11](#11-check-modecounts-count-backups-instead-of-checking-dates-v180).

### Permissions (read-only)

`sts:GetCallerIdentity`, `ec2:DescribeRegions`, `rds:DescribeDBClusters`, `rds:DescribeDBInstances`, `rds:DescribeGlobalClusters`, `rds:DescribeDBClusterSnapshots`, `rds:DescribeDBSnapshots`, `backup:ListBackupVaults`, `backup:ListRecoveryPointsByBackupVault`, and optionally `iam:ListAccountAliases` (account name).

### 1. Edit the shipped file

```bash
cd /home/cloudshell-user/rds-backup-compliance
cp rds_backup_compliance_report.conf rds_backup_compliance_report.conf.mine   # keep a copy for upgrades
vi rds_backup_compliance_report.conf
```

Only change values; keep every key. For example, three accounts, a 35-day weekly plan, e-mail to the DBA team (fake account numbers):

```text
## ============================== Accounts and regions ==============================
profile=prod,nonprod,dev
all-regions=yes
...
weekly-retention-days=35
...
## ============================== Email ==============================
alert-email=dba-team@example.com
alert-from=rds-reports@example.com
alert-on=noncompliant
## ============================== Account names (display only) ==============================
111111111111 = prod-payments
222222222222 = nonprod-shared
333333333333 = dev-sandbox
```

`weekly-window-days` is empty in the shipped file, so the weekly check now looks back 35 days too.

### 2. Check it (no AWS calls)

```bash
./rds_backup_compliance_report.sh --check-config
./rds_backup_compliance_report.sh --check-config --weekly 4 -P prod     # CLI values show source CLI
```

Sample (abridged; the full list has every setting):

```text
Config file:     /home/cloudshell-user/rds-backup-compliance/rds_backup_compliance_report.conf (next to the script)
Exceptions file: /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf (auto-loaded from the script folder)
Script folder:   /home/cloudshell-user/rds-backup-compliance

Settings in effect (name, value, source: conf = the config file above, CLI = command line):
  profile                    prod                           CLI
  all-regions                yes                            conf
  daily                      7                              conf
  daily-max-age              26                             conf
  weekly-retention-days      35                             conf
  weekly                     4                              CLI
  weekly-window-days         = weekly-retention-days (35)   conf
  keep-reports               30 days                        conf
  alert-email                dba-team@example.com           conf

Account names (3):
  111111111111 = prod-payments
  222222222222 = nonprod-shared
  333333333333 = dev-sandbox

Exceptions (1); today is 2026-11-18 UTC:
  line 1: 111111111111 legacy-mysql scope=backup expires 2027-03-31 - Decommission in Q1

E-mail: to dba-team@example.com when NON-COMPLIANT or AWS errors
  mail command: /usr/sbin/sendmail (HTML body with a text fallback; attaches the HTML report and the compliance CSV)

OK: configuration is valid (no AWS calls made)
```

Errors stop with exit 1:

```text
[ERROR] Settings file not readable: /home/cloudshell-user/rds-backup-compliance/rds_backup_compliance_report.conf
    Every setting comes from rds_backup_compliance_report.conf. Put the shipped file next to the script (...),
    or point --config at a complete copy. A fresh copy is in the release zip.
[ERROR] Config .../rds_backup_compliance_report.conf is missing 3 required setting(s): daily, weekly-weekday, alert-on
[ERROR] Config .../rds_backup_compliance_report.conf:41: 'daily' is set twice (also on line 27); keep one line
[ERROR] Config .../rds_backup_compliance_report.conf:90: --weekly must be a whole number (got 'x')
```

### 3. Run

```bash
./rds_backup_compliance_report.sh                                   # everything from the file
./rds_backup_compliance_report.sh --daily 14 -P prod                 # CLI wins for this run
./rds_backup_compliance_report.sh -r us-east-1 -F text -o '' -l ''   # one region, text on the screen, no files
./rds_backup_compliance_report.sh --config /home/cloudshell-user/configs/prod.conf   # another complete file
```

A v1.7.0-style partial file (only a few keys) now stops with the list of missing keys: copy them from the shipped file. `--no-config` no longer exists.

### 4. Report retention

With `keep-reports=30`, each run ends by deleting this tool's report files older than 30 days from `output-dir`:

```text
[INFO] keep-reports: deleted rds_backup_compliance_111111111111_20251001_020000.html (older than 30 days)
[INFO] keep-reports: deleted rds_backup_compliance_111111111111_20251001_020000.csv (older than 30 days)
[INFO] keep-reports: 2 old report file(s) deleted from /home/cloudshell-user/rds-backup-compliance/reports (keeping 30 days)
```

Files with another name, sub-folders, `run.log` and `--save-data` files are never deleted. `keep-reports=0` keeps everything.

### 5. E-mail

```bash
./rds_backup_compliance_report.sh --alert-test                       # one test e-mail, no AWS calls
./rds_backup_compliance_report.sh --alert-on always                  # e-mail even when all compliant
```

Sample e-mail (fake accounts; plain-text fallback). The HTML body shows the same facts in a table. With sendmail the interactive HTML report and the compliance CSV are attached under short names from `attach-prefix`.

```text
Subject: [rds_backup_compliance] NON-COMPLIANT: 3 non-compliant of 6, 50% compliant

What to do:
  Due: The latest weekly or monthly backup failed or hasn't run yet, and its backup window is still open. Fix the issue and take an on-demand AWS Backup by Tuesday 5:30 AM IST so it is counted. To see these servers, open the HTML report and choose Due in the Issue filter.
  NON-COMPLIANT: fix the cause shown in Gaps before the next scheduled backup; missed slots can't be filled.
  Daily missed: fix the cause (stopped instance, retention, backup window) before tonight's backup window; automated backups can't be run manually.
  Manual RDS snapshots don't count; use on-demand AWS Backup only.

RDS backup compliance: NON-COMPLIANT
3 non-compliant of 6 servers, 50% compliant

Accounts: prod-payments (111111111111)
Resources: 6
Compliant: 3
Non-compliant: 3
Not yet due: 0
Unknown: 0
Compliance: 50% (3 of 6; not yet due not counted)

NON-COMPLIANT servers (3):

Account                       Server                Region     Engine        What's missing
----------------------------  --------------------  ---------  ------------  ----------------------------------------------------------
prod-payments (111111111111)  billing-aurora-mysql  us-east-1  aurora-mysql  weekly 3/4 missing Sat 07 Nov
prod-payments (111111111111)  legacy-mysql          us-east-1  mysql         daily: last automated 74h ago; daily 4/7 missing Sun 15 Nov, Mon 16 Nov, Tue 17 Nov
prod-payments (111111111111)  reports-pg            us-east-1  postgres      daily: retention 3d < 7d; daily 3/7 missing Wed 11 Nov, Thu 12 Nov, Fri 13 Nov, Sat 14 Nov

rds_backup_compliance_report.sh v1.7.2 · jumpbox-01 · 2026-11-18 01:10:13 UTC
```

## Exceptions (v1.6.0)

Approved exceptions for servers you know are non-compliant. Same shared file as rds-patch-compliance and rds-compliance-report. Matched, unexpired entries (scope `backup` or `patch,backup`) show as **Compliant (exception)** / `COMPLIANT (EXCEPTION)`, count as compliant in every %, and appear in the pop-up as `compliant N (incl. X exceptions)`. The HTML gets an Exception column and an Exceptions quick filter (all / exceptions only / non-exceptions / expiring soon or no longer needed / expired). Flags: **expiring soon** (14 days or less), **no longer needed** (already compliant), **exception expired**. CSV columns at the end: `exception`, `exception_reason`, `exception_start_date`, `exception_expires`, `exception_flag`, `actual_status`. The file ships next to the script with one commented example, so no exception is active; comments only (or no file) means the reports are exactly as before. Applied when the report is built; `--save-data` files never change.

### 1. Edit the file

```bash
vi /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf
```

One entry per line: 5 fields for `all` / legacy `backup` (`account_id | identifier | scope | expires | reason`), or 6 fields with `start_date` right before `expires` (`account_id | identifier | scope | start_date | expires | reason`). `start_date` is required when the scope names backup types (`daily`, `weekly`, `monthly`, `yearly`); see [Exception start_date](#exception-start_date). The shipped file already has the notes and one commented example. Uncomment it, or add your own line:

```text
# account_id | identifier   | scope        | expires    | reason
# 111111111111 | legacy-mysql | backup       | 2027-03-31 | Decommission in Q1, CHG-2001 (owner: dba-team)
111111111111 | reports-pg   | patch,backup | 2027-03-31 | Vendor-pinned version, backups by vendor tool | INC-77
```

`expires` is mandatory `YYYY-MM-DD` (UTC), last day the exception applies. `#` comments and blank lines are ignored.

### Exception start_date

An exception is meant for **past** missed backups. `start_date` sits right before `expires`, so the line reads *from → until*, and `reason` stays last (a reason may still contain `|`):

```text
# account_id   | identifier     | scope          | start_date | expires    | reason
077539374103 | prod-new-pg    | weekly,monthly | 2026-12-21 | 2027-12-31 | Onboarded Dec 21
077539374103 | prod-orders-pg | monthly        | 2026-04-01 | 2027-04-30 | Missed Jan-Mar 2026 monthly backups
077539374103 | legacy-app     | all            |            | 2027-03-31 | Decommission Q1
```

Rules:
- `start_date` is **required** when the scope names backup types (`daily`, `weekly`, `monthly`, `yearly`, or a combo such as `weekly,monthly`). A typed line without it stops the run with `file:line`.
- `start_date` is **optional** for `all` (and legacy `backup` / `patch,backup`). Old 5-field `all` lines keep working: `all` without `start_date` hides every failure, and Due, until `expires`.
- `start_date` must be a real `YYYY-MM-DD` date (UTC) and not after `expires`.

What it does, for the backup types the exception covers:
- Misses on scheduled days **before** `start_date` are excused. The server shows `Compliant (exception)`, and those old misses are not listed as gaps. The covered backups are counted from `start_date` on (`0/0`, then `1/1`, `2/2`, ...).
- Backups scheduled **on or after** `start_date` are checked normally. While the window is open the server is listed in **DUE SERVERS** with the purple `exception` tag. If the backup is missed, the server becomes **NON-COMPLIANT** with `exception` = `partial` and the red badge `NOT EXCUSED (missed backup after <start_date>)`.
- A failure of a backup type the exception does **not** cover stays **NON-COMPLIANT** with `NOT EXCUSED (failing backup not covered)`, as before.

Where `start_date` shows up:
- `--check-config`: `... scope=backup (weekly,monthly) start_date 2026-12-21 expires 2027-12-31 - Onboarded Dec 21`
- E-mail and text summary, Exceptions box: `... prod-new-pg until 2027-12-31, covers weekly + monthly (before 2026-12-21), actual ...`
- HTML report: the Exception column adds `from 2026-12-21` above `until 2027-12-31`.
- CSV: the new `exception_start_date` column, between `exception_reason` and `exception_expires`.

### 2. Default run (file next to the script)

If `compliance_exceptions.conf` sits next to the script it is picked up automatically:

```bash
/home/cloudshell-user/rds-backup-compliance/rds_backup_compliance_report.sh -A -F html,csv \
  -o /home/cloudshell-user/out
```

### 3. Custom location

```bash
mkdir -p /home/cloudshell-user/configs
cp /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf \
   /home/cloudshell-user/configs/compliance_exceptions.conf
# uncomment or add a line in /home/cloudshell-user/configs/compliance_exceptions.conf, then:
/home/cloudshell-user/rds-backup-compliance/rds_backup_compliance_report.sh -A -F html,csv \
  -o /home/cloudshell-user/out \
  --exceptions /home/cloudshell-user/configs/compliance_exceptions.conf
```

Config file alternative: `exceptions = /home/cloudshell-user/configs/compliance_exceptions.conf` (CLI `--exceptions` wins).

### 4. Multi-account: `--save-data` then `--merge`

Exceptions are applied when the report is built. `--save-data` files are unchanged (with or without `--exceptions`).

```bash
# CloudShell, once per account (read-only) -> rds_backup_<ACCOUNT>_<YYYYMMDD>.json
/home/cloudshell-user/rds-backup-compliance/rds_backup_compliance_report.sh -A --save-data \
  -o /home/cloudshell-user/data

# Offline merge: exceptions applied here
/home/cloudshell-user/rds-backup-compliance/rds_backup_compliance_report.sh \
  --merge /home/cloudshell-user/data -F html,csv -o /home/cloudshell-user/out \
  --exceptions /home/cloudshell-user/configs/compliance_exceptions.conf
```

### 5. Validation error (run stops, exit 1, before any AWS call)

A missing field, a bad account / scope / date, or a duplicate account + identifier for the same scope stops the run with `file:line`. Real captured output:

Invalid date (2027 is not a leap year):

```text
2026-11-09 16:08:06 [ERROR] Exceptions /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf:3: expires '2027-02-29' is not a valid date
```

Wrong date format:

```text
2026-11-09 16:08:06 [ERROR] Exceptions /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf:3: expires must be a date YYYY-MM-DD (got '01-01-2027'); an expiry date is mandatory
```

Duplicate (case-insensitive identifier; `patch,backup` collides with an existing `backup` row):

```text
2026-11-09 16:08:06 [ERROR] Exceptions /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf:3: duplicate entry for 111111111111 GOOD-db (backup), already on line 2
```

Fix: correct the date to a real `YYYY-MM-DD`, or remove / change the duplicate line so each account + identifier appears at most once per scope (`patch` and `backup` may both be listed, either as two lines or as `patch,backup`).

### 6. Turning exceptions off

```bash
# comment out every entry in the file (the shipped example is already commented), or rename / remove it:
mv /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf \
   /home/cloudshell-user/rds-backup-compliance/compliance_exceptions.conf.off
```

With only comments in the file, or no file (and no `--exceptions`), the report matches the pre-exceptions behaviour.

### 7. Excuse only some backup types

The 3rd field can name the backup types the exception covers: `daily`, `weekly`, `monthly`, `yearly`, comma-separated, or `all`. `all` (and the legacy `backup` / `patch,backup`) covers every backup, as before.

```text
# account_id | identifier         | scope   | expires    | reason
111111111111 | crm-pg             | monthly | 2027-03-31 | Monthly plan not set up yet (CHG-3101)
111111111111 | payments-aurora-pg | monthly | 2027-03-31 | Monthly copies pending vendor change (CHG-3110)
111111111111 | legacy-mysql       | all     | 2027-03-31 | Decommission in Q1 (CHG-1234)
```

In this sample run `crm-pg` is excused for monthly only, but its daily backup failed, so it stays NON-COMPLIANT. `payments-aurora-pg` is excused for monthly and only monthly failed, so it is COMPLIANT (EXCEPTION). `legacy-mysql` has `all`, so its daily failure is excused as before.

```bash
./rds_backup_compliance_report.sh -F text -o '' --exceptions compliance_exceptions.conf 2>/dev/null | grep -E '^(Compliance|Resources)|^Exceptions|^  '
```
```text
Compliance: 55% (6 of 11)
Resources 11: compliant 6 (incl. 2 exceptions), non-compliant 5, not yet due 0, unknown 0
Exceptions: 2 applied (counted as compliant)
  111111111111 crm-pg until 2027-03-31, covers monthly only, actual NON-COMPLIANT, NOT EXCUSED (failing backup not covered): Monthly plan not set up yet (CHG-3101)
  111111111111 legacy-mysql until 2027-03-31, covers all backups, actual NON-COMPLIANT: Decommission in Q1 (CHG-1234)
  111111111111 payments-aurora-pg until 2027-03-31, covers monthly only, actual NON-COMPLIANT: Monthly copies pending vendor change (CHG-3110)
```

CSV (status and the exception columns at the end):
```text
identifier          status                  exception  actual_status
crm-pg              NON-COMPLIANT           partial    NON-COMPLIANT
legacy-mysql        COMPLIANT (EXCEPTION)   yes        NON-COMPLIANT
payments-aurora-pg  COMPLIANT (EXCEPTION)   yes        NON-COMPLIANT
```

The alert e-mail lists `crm-pg` in the NON-COMPLIANT table, with `exception covers monthly only (until 2027-03-31)` added to What's missing, and marks it `NOT EXCUSED (failing backup not covered)` in the Exception servers box. A typed exception never excuses UNKNOWN.
