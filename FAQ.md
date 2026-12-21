# FAQ — rds-backup-compliance

Common questions about `rds_backup_compliance_report.sh` (v1.16.0).

### 1. Why did a server with 7 daily backups still show `NON-COMPLIANT`?
Two common reasons:
- **UTC day shift:** The daily check expects one automated backup per **UTC calendar day** with zero tolerance. If your backup time shifts across 05:30 IST (midnight UTC)—for example from 04:09 IST (previous UTC day) to 06:32 IST (next UTC day)—one UTC day ends up with no backup (`daily 6/7 missing <date>`).
- **Age or retention:** Even with 7 days covered, a server fails if the newest automated backup is older than `daily-max-age` (26 hours by default) or if the RDS retention period was lowered below `daily`.

### 2. Why did my Saturday 5:00 AM IST weekly backup show as `MISSED` with `weekly-weekday=sat` and `tolerance-days=0`?
All schedule rules run in **UTC**, and the report uses the backup's **start time**, not its finish time. Saturday 5:00 AM IST is **Friday 11:30 PM UTC**, so AWS dates it Friday. Either set `weekly-weekday=fri` (for tolerance 0) or keep `sat` with `tolerance-days=1` (which accepts Fri–Sun UTC).

### 3. How does `tolerance-days` work, and which backups use it?
`tolerance-days` applies **only to weekly and monthly** backups (never daily). With `tolerance-days=1`, a backup counts if it starts 1 UTC day early, on the scheduled day, or 1 UTC day late (for Saturday, Fri 05:30 IST to Mon 05:30 IST). With `tolerance-days=2`, that Saturday window stays open until Tue 05:29 AM IST.

### 4. What is the difference between `NOT YET DUE`, `DUE`, and `MISSED`?
- **`NOT YET DUE`:** A brand-new server that hasn't reached its first expected backup yet (about day 1, or while inside `grace-days` if set). No action needed; excluded from the compliance %. The `Latest weekly` and `Latest monthly` cells also show `NOT YET DUE (first due <date>)` until that new server's first weekly or monthly date arrives.
- **`DUE`:** The current weekly or monthly window is **open right now** and no backup has landed yet. Actionable: you can still run an on-demand AWS Backup job before the deadline shown in IST.
- **`MISSED`:** The window closed with no valid backup. The server is `NON-COMPLIANT`, and a late backup won't fill that closed slot.

### 5. When does a brand-new server start counting as `COMPLIANT`, and what if it misses a backup?
Since v1.13.0, a new server counts as `COMPLIANT` as soon as nothing it owed so far is missing (about day 1), instead of waiting months for full monthly history. A missed backup always overrides `NOT YET DUE`—the moment an owed window closes without a backup, it flips to `NON-COMPLIANT`.

### 6. What happens if a backup is still running when I run the report?
Nothing is affected—the report never connects to the database and only makes read-only AWS API calls. An in-progress ("creating") backup is **not counted** until it is `available` (RDS) or `COMPLETED` (AWS Backup). If the window is still open, the server shows `DUE` until the next run after it finishes.

### 7. We took a manual RDS snapshot to fix a gap—why is the server still `NON-COMPLIANT`?
**Manual RDS snapshots never count toward compliance.** They only appear in the Backups tab and the old/orphaned manual snapshot CSVs. To fix an open weekly or monthly gap, run an **on-demand AWS Backup job** with the matching weekly or monthly retention.

### 8. How does the report tell a weekly backup from a monthly backup?
It does **not** look at backup plan names or tags—it classifies AWS Backup recovery points purely by their **retention period** (`weekly-days=25-40`, `monthly-days=300-400`). If a monthly job ran with the wrong retention, the report ignores it as not counted.

### 9. Can we backfill an old missed backup (like a missed January monthly)?
No. AWS can't create a backup for a past date, and in `check-mode=schedule` (default) a catch-up backup won't fill a closed slot. The gap clears automatically when that date rolls out of the window (7 days for daily, ~30 days for weekly, 12 months for monthly—so a missed Jan 2026 monthly drops off in early Jan 2027). Until then, add a `monthly`-only exception expiring just after it rolls off.

### 10. What is the difference between `check-mode=schedule` and `check-mode=counts`?
- **`schedule` (default):** Checks that a backup landed on each expected scheduled date (within `tolerance-days`) and lists the exact missing dates in `Gaps`.
- **`counts`:** Only checks that at least N backups exist inside the retention window (e.g. 4 weeklies in 30 days, 12 monthlies in 365 days), regardless of which day they ran—so catch-up backups count.

### 11. If a server is on the exception list and a *different* backup fails, will it be hidden?
Not in v1.14.0+. The 3rd field in `compliance_exceptions.conf` takes specific backup types (`daily`, `weekly`, `monthly`, `yearly`, or `all`; old `backup` lines still mean `all`). If a server is excused for `monthly` only and its daily backup fails, it shows as `NON-COMPLIANT` in the HTML report, CSV (`partial`), and email (with a red `NOT EXCUSED` badge).

### 12. If I add a `weekly` exception and next week's backup also fails, will it alert me?
Yes, when the line has a `start_date` (required for `weekly` since the start_date change; see [question 19](#19-what-does-start_date-in-compliance_exceptionsconf-do)). Only missed weekly backups **before** `start_date` are excused; a weekly backup missed on or after `start_date` shows as `NON-COMPLIANT` with the red `NOT EXCUSED (missed backup after <start_date>)` badge. Before start_date, the answer was: no. An exception covered that backup type **until its expiry date**, not just one missed run—so every weekly failure stays `COMPLIANT (EXCEPTION)` until expiry (you do get a 14-day "expiring soon" flag and a "no longer needed" flag if the gap clears early). Failures on *other* backup types still show as `NON-COMPLIANT`.

### 13. Why does a server show `OK` for `Latest weekly` and `Latest monthly`, yet still show `NON-COMPLIANT`?
The `Latest` columns only reflect the **most recent** scheduled slot. A server can pass this week's backup and still be `NON-COMPLIANT` because of an older missing slot inside the 4-week or 12-month window (check the `Gaps` column).

### 14. Why did exceptions disappear or the script throw `\r` errors after upgrading on the jump box?
- Unzipping a new release into the same folder overwrites `compliance_exceptions.conf` with the shipped comments-only copy—keep your real file backed up or stored at a separate path in `exceptions=`.
- Unzipping on Windows and copying with WinSCP in text mode adds `\r` line endings. Always `curl` and `unzip` directly on the Linux jump box, then run `./rds_backup_compliance_report.sh --check-config`.

### 15. What happens if a server has multiple backups in the same day, week, or month?
Extra backups never fail compliance—they only add a yellow **excess backups** warning when the total in the window is above expected (for example `daily 9 (expected 7)` or `weekly 6 (expected 4)`). How they count depends on the backup type and mode:
- **Daily:** Checked per UTC calendar day, so multiple automated backups on the same UTC day count as **1 day covered** (extra backups today never make up for a missed day). The freshness check (`daily-max-age`) uses the newest one.
- **Weekly and Monthly (`check-mode=schedule`, default):** Checked per scheduled slot, so multiple AWS Backup points in the same window count as **1 slot covered** and won't fill an older missed slot.
- **Weekly and Monthly (`check-mode=counts`):** Every recovery point in the window counts toward the total, so two weekly backups in one week count as 2 toward the 4 needed.

### 16. How do I filter for Read Replicas or Primaries across all engines (not just Aurora Global)?
In v1.15.0+, the HTML **Global role** filter and column were renamed to **Role** (`Primary`, `Secondary`, `Replica`), are always visible even if you have no Aurora Global clusters, and work across every engine (for example `Engine = oracle-ee` + `Role = Replica`). The **Type** filter/column was renamed to **Resource** (`instance` / `cluster`). CSV and JSON column names (`type`, `global_role`) stayed unchanged so existing scripts don't break.

### 17. If a server is on the exception list, will it still show up in `DUE SERVERS` emails or the HTML `Due` filter?
Only when the exception covers **all** backups. A server with an active `all` exception (or legacy `backup` / `patch,backup`) is left out of the Due lists: the alert email `Due` tile, the `DUE SERVERS` table, the `alert-on-due` trigger and the HTML **Due** filter. Exceptions are meant for older gaps, so a server with an active typed exception (`daily`, `weekly`, `monthly`, `yearly`, or a combo such as `weekly,monthly`, whether `yes` or `partial`) **still shows up** in the Due lists when its latest weekly or monthly backup is `DUE`. In the `DUE SERVERS` table its row gets a small purple `exception` tag, and the email `Due` tile shows `incl. N exception` below `weekly X, monthly Y`. Expired exceptions count as `DUE` normally. The NON-COMPLIANT lists and the compliance % do not change: a server whose exception covers its failures stays `COMPLIANT (EXCEPTION)`. With a `start_date`, a typed exception still shows in the Due lists the same way while a backup on or after `start_date` is DUE; if that backup is later missed, the server moves to NON-COMPLIANT (see [question 19](#19-what-does-start_date-in-compliance_exceptionsconf-do)). The main HTML table still shows the raw `Latest weekly` / `Latest monthly` cells for audit visibility.

### 18. Why does the Weekly column show `5/5` or `4/5` on weekends instead of `/4`?
With `weekly=auto` and a 30-day window (`weekly-retention-days=30`), a 30-day lookback ending on Saturday or Sunday catches **5 Saturdays** (the oldest is 29 days old, still inside 30 days). On Monday–Friday it drops back to `/4`. The shipped `rds_backup_compliance_report.conf` uses `weekly=4`, which keeps the denominator at `/4` every day of the week (the only trade-off is that on weekends it won't flag a missing 29-day-old 5th Saturday). If your file still has `weekly=auto`, the weekend `/5` can show up.

### 19. What does `start_date` in `compliance_exceptions.conf` do?
It makes an exception cover **only past** missed backups. `start_date` sits right before `expires`, so the line reads *from → until* and `reason` stays last:

```text
account_id   | identifier     | scope          | start_date | expires    | reason
077539374103 | prod-new-pg    | weekly,monthly | 2026-12-21 | 2027-12-31 | Onboarded Dec 21
```

- It is **required** when the scope names backup types (`daily`, `weekly`, `monthly`, `yearly`). It is optional for `all`; old 5-field `all` lines (`account_id | identifier | scope | expires | reason`) keep working and still hide every failure until `expires`.
- Misses of the covered backups on days **before** `start_date` are excused: the server shows `Compliant (exception)`, and those old misses are not listed as gaps. The covered backups are counted from `start_date` on (`0/0`, `1/1`, ...).
- Backups scheduled **on or after** `start_date` are checked normally: listed in `DUE SERVERS` with the purple `exception` tag while the window is open, and **NON-COMPLIANT** with `exception` = `partial` and the red badge `NOT EXCUSED (missed backup after <start_date>)` when missed.
- A failure of a backup type the exception does not cover stays NON-COMPLIANT with `NOT EXCUSED (failing backup not covered)`, as before.
- `start_date` shows in `--check-config`, in the Exceptions box of the e-mail and text summary (`covers weekly + monthly (before 2026-12-21)`), in the HTML Exception column (`from 2026-12-21`), and in the CSV column `exception_start_date`.

For servers with missed monthly backups early in 2026, set `start_date` to the day backups started succeeding (for example `2026-04-01`), or simply to the day you add the line. The old misses are excused, and every monthly backup from `start_date` on is enforced.
