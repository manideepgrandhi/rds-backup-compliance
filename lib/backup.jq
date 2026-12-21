# rds_backup_compliance_report.sh - evaluation and rendering (jq 1.6+; no strftime %G/%V so jq.exe on Windows works).
# Input: one data document {schema, accounts, regions, resources}. Args: $mode (rows|json|csv|bcsv|mcsv|ocsv|osum|txt|html),
# $now (epoch), $cfg (thresholds + tz), $page (JS, html only), $tool (version).
# Named constants: unit facts, not settings. Every setting comes from $cfg, which the script builds from
# rds_backup_compliance_report.conf (and CLI options); there are no setting fallbacks in this file.
def SECONDS_PER_DAY: 86400;
def SECONDS_PER_HOUR: 3600;
def HOURS_PER_DAY: 24;
def DAYS_PER_WEEK: 7;
def MONTHS_PER_YEAR: 12;
def DAYS_PER_YEAR: 365.25;
def EPOCH_WEEKDAY: 4;          # 1970-01-01 (day 0) was a Thursday; weekdays count 0 = Sunday
def SPARE_SLOTS: 2;            # extra scheduled days looked at beyond the expected count (late / early points)
def MONTHS_AHEAD: 14;          # months searched forward for the "full on" date of a young resource
def MONTHLY_SLACK_DAYS: 7;     # counts mode: the monthly window is N months plus this many days (first-<weekday> dates move up to 6 days a year)
# r1: round a number to one decimal place.
def r1: (. * 10 | round) / 10;
# utc: epoch seconds -> "YYYY-MM-DD HH:MM UTC" ("" for null).
def utc: if . == null then "" else (floor | todate | sub("T"; " ") | sub(":[0-9]{2}Z$"; " UTC")) end;
# loc: epoch seconds -> the same format in the second time zone ($cfg.tz_offset / tz_label).
def loc: if . == null then "" else ((. + $cfg.tz_offset) | floor | todate | sub("T"; " ") | sub(":[0-9]{2}Z$"; " " + $cfg.tz_label)) end;
# day: epoch seconds -> UTC day number (days since 1970-01-01). Schedules work on day numbers.
def day: floor / SECONDS_PER_DAY | floor;
# year: epoch seconds -> UTC year.
def year: gmtime | .[0];
# MON / DOW: short month and weekday names for labels.
def MON: ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
def DOW: ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"];
# wdname(n): full weekday name for 0 = Sunday .. 6 = Saturday.
def wdname($n): ["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"][$n];
# dow: day number -> weekday 0 = Sunday .. 6 = Saturday.
def dow: (. + EPOCH_WEEKDAY) % DAYS_PER_WEEK;                                         # day number -> 0 = Sunday (epoch day 0 = Thursday)
# dgm: day number -> broken-down time [year, month 0-11, day, ...] (gmtime).
def dgm: . * SECONDS_PER_DAY | gmtime;
# p2: pad a number to two digits.
def p2: if . < 10 then "0\(.)" else "\(.)" end;
# dshort / dlong / diso / mlabel: day number -> "Sat 17 Oct", "17 Oct 2026", "2026-10-17", "Oct 2026".
def dshort: (dgm) as $g | "\(DOW[. | dow]) \($g[2] | p2) \(MON[$g[1]])";           # Sat 17 Oct
def dlong: (dgm) as $g | "\($g[2] | p2) \(MON[$g[1]]) \($g[0])";                   # 17 Oct 2026
def diso: (dgm) as $g | "\($g[0])-\($g[1] + 1 | p2)-\($g[2] | p2)";
def mlabel: (dgm) as $g | "\(MON[$g[1]]) \($g[0])";                               # Oct 2026
# firstdow(month index; weekday): day number of the first <weekday> of a month. Month index = year * 12 + month (0-11):
# take day 1 of the month, then move forward 0-6 days to the wanted weekday.
def firstdow($mi; $wd): ([($mi / MONTHS_PER_YEAR | floor), ($mi % MONTHS_PER_YEAR), 1, 0, 0, 0, 0, 0] | mktime / SECONDS_PER_DAY | floor) as $d1
  | $d1 + (($wd - ($d1 | dow) + DAYS_PER_WEEK) % DAYS_PER_WEEK);                     # first <weekday> of month index y*12+m (0-based month)

# counts: check-mode=counts (v1.8.0). $cfg.check_mode is only passed in counts mode, so schedule mode reads the same $cfg as before.
def counts: $cfg.check_mode == "counts";
# mfirst(month index): day number of the first day of a month (month index = year * 12 + month 0-11).
def mfirst($mi): [($mi / MONTHS_PER_YEAR | floor), ($mi % MONTHS_PER_YEAR), 1, 0, 0, 0, 0, 0] | mktime / SECONDS_PER_DAY | floor;
# mback($today; $mi; $n): day number of today's day-of-month, $n months earlier (clamped to the last day of that month).
def mback($today; $mi; $n): ($today | dgm | .[2]) as $dom
  | [ mfirst($mi - $n) + $dom - 1, mfirst($mi - $n + 1) - 1 ] | min;
# ccount($have; $need; $target): counts-mode result of one schedule, same shape as sched(); the found count is capped at
# what is expected now, so a young resource reads "2/2 so far (target 4)" like in schedule mode. No dates are listed.
def ccount($have; $need; $target): {have: ([$have, $need] | min), need: $need, target: $target, _days: [], missing: []};
# ctail(schedule): the window of a counts-mode gap text, like " in last 30d" / " in last 12 months".
def ctail($k): if $k == "daily" then " in last \($cfg.daily)d"
  elif $k == "weekly" then " in last \($cfg.weekly_window_days)d"
  elif $k == "monthly" then " in last \($cfg.monthly) month\(if $cfg.monthly == 1 then "" else "s" end)"
  else "" end;

# class of an AWS Backup recovery point from its retention (days between creation and DeleteAt)
# DeleteAt - creation; falls back to Lifecycle.DeleteAfterDays (v1.3.1 data) when CalculatedLifecycle is missing
# rp_ret: retention of a recovery point in whole days (expiry - creation), else the saved ret_days, else null (never expires).
def rp_ret: if .expires_epoch != null and .created_epoch != null then ((.expires_epoch - .created_epoch) / SECONDS_PER_DAY | round) else (.ret_days // null) end;
# rp_live: the point can count: COMPLETED / AVAILABLE and not a continuous (PITR) backup.
def rp_live: (.status == "COMPLETED" or .status == "AVAILABLE") and (.continuous // false | not);
# dwk: day number -> "2026-10-24 Sat" (CSV dates Excel keeps as text).
def dwk: "\(diso) \(DOW[dow])";                                                 # 2026-10-24 Sat (not read as a date by Excel)
# rp_class: weekly / monthly / yearly / mismatch from the retention alone (not from the plan name or the date).
# Checked in order: weekly range, then monthly range (min defaults to weekly max + 1), then yearly (only when
# yearly > 0: no expiry or retention above the monthly max). Anything else is "mismatch": a warning, never counted.
def rp_class: rp_ret as $d
  | if $d != null and $d >= $cfg.weekly_min_days and $d <= $cfg.weekly_max_days then "weekly"
    elif $d != null and $d >= $cfg.monthly_min_days and $d <= $cfg.monthly_max_days then "monthly"
    elif $cfg.yearly > 0 and ($d == null or $d > $cfg.monthly_max_days) then "yearly"
    else "mismatch" end;
# v1.5.0: backup type and schedule of one snapshot / recovery point (Backups tab filters, CSV)
# btype: backup type label: pitr / aws_backup for AWS Backup points, else the snapshot kind (automated, manual, ...).
def btype: if .kind == "backup" then (if .continuous then "pitr" else "aws_backup" end) else .kind end;
# bsched: schedule a snapshot / point counts for: daily (automated), weekly / monthly / yearly (live points), else not_counted.
def bsched: if .kind == "automated" then "daily" elif .kind == "backup" and rp_live
  then (rp_class | if . == "mismatch" then "not_counted" else . end) else "not_counted" end;

# v1.4.0 strict retention: the windows above decide the class (so a 35d point still counts as weekly); the expected
# retention per class (daily = RDS BackupRetentionPeriod) is checked separately and a difference is a yellow highlight only.
# rtol: allowed retention difference in days (--retention-tolerance-days).
def rtol: $cfg.ret_tolerance_days;
# exp_ret(class): expected retention of a weekly / monthly point (null for other classes).
def exp_ret($cl): if $cl == "weekly" then $cfg.weekly_retention_days elif $cl == "monthly" then $cfg.monthly_retention_days else null end;
# rmis_note(class; ret): text like "weekly point has 35d, expected 30d" when ret is outside expected +/- rtol, else null.
def rmis_note($cl; $ret): exp_ret($cl) as $e
  | if $e != null and $ret != null and (($ret - $e) | fabs) > rtol then "\($cl) point has \($ret)d, expected \($e)d" else null end;
# dret: expected RDS BackupRetentionPeriod (--daily-retention-days, default --daily).
def dret: $cfg.daily_retention_days;
# over_cut(ret): epoch before which an automated backup is older than its retention (+ tolerance): over-retention.
def over_cut($ret): $now - ((($ret // 0) + rtol) * SECONDS_PER_DAY);

# v1.5.2/1.5.4: Role=replica/secondary engines matching replica-exempt-engines -> all schedules N/A (always COMPLIANT).
# v1.5.4: eng_exempt compares the engine against each glob (not against itself).
# glob2re: engine glob (only * is special) -> anchored regex.
def glob2re: "^" + (gsub("\\*"; "`") | gsub("\\."; "\\.") | gsub("`"; ".*")) + "$";
# eng_exempt(engine): true when the engine matches any --replica-exempt-engines glob (case-insensitive).
def eng_exempt($eng):
  (($eng // "") | ascii_downcase) as $e
  | [ $cfg.replica_exempt_engines[]? | (ascii_downcase | glob2re) as $re | select($e | test($re)) ] | length > 0;
# role_exempt(resource): replica / global secondary whose engine is exempt: every schedule N/A, always COMPLIANT.
def role_exempt($r): ($r.global_role == "secondary" or $r.global_role == "replica") and eng_exempt($r.engine);
# alab(account): "name (number)" when a name is known, else the number.
def alab($a): if ($a.name // "") != "" then "\($a.name) (\($a.account))" else "\($a.account)" end;
# accounts_label: every account of the document as a comma-separated label.
def accounts_label: [ .accounts[] | alab(.) ] | join(", ");
# anmap: {account: name} from the data, with --config names on top.
def anmap: (([.accounts[] | {key: .account, value: (.name // "")}] | from_entries) + ($acct_names // {}));

# schedule check. $cand: candidate scheduled day numbers, newest first. $pts: epochs. $tol: days either side.
# A day whose tolerance window has not closed yet and has no point is pending (not expected yet).
# $n: number of days expected (null = all candidates above $low). Days on or before $cday (creation day) are never expected.
# Returns {have, need, target, _days, missing}: have = expected days with a point, need = expected days,
# target = days the full schedule needs. need < target means the resource is still building up (schedule status DUE).
def sched($cand; $pts; $tol; $n; $low; $cday):
  # hit: a point within the day +/- tol. closed: the tolerance window has ended. A day still open without a point
  # is dropped (not expected yet); then the newest $n days (or those after $low) are kept and days up to creation removed.
  [ $cand[] | . as $d | {d: $d, hit: any($pts[]; . >= ($d - $tol) * SECONDS_PER_DAY and . < ($d + 1 + $tol) * SECONDS_PER_DAY),
                          closed: ((($d + 1 + $tol) * SECONDS_PER_DAY) <= $now)} | select(.hit or .closed) ] as $c
  | (if $n == null then [ $c[] | select(.d > $low) ] else $c[:$n] end) as $full
  | [ $full[] | select(.d > $cday) ] as $exp
  | {have: ([ $exp[] | select(.hit) ] | length), need: ($exp | length), target: ($full | length), _days: [ $exp[].d ],
     missing: [ $exp[] | select(.hit | not) | .d ] | reverse};
# stx(sched result): FAIL (a point missing), DUE (fewer days expected than the target: still building up), else OK.
def stx($c): if $c.have < $c.need then "FAIL" elif $c.need < $c.target then "DUE" else "OK" end;

# last_due(month index; weekday; today): latest first-<weekday> of a month on or before today.
def last_due($mi; $wd; $today): firstdow($mi; $wd) as $d
  | if $d <= $today then $d else firstdow($mi - 1; $wd) end;
# last_check(point epochs; expected day; tolerance; creation day; next scheduled day after creation): did the latest expected
# weekly / monthly day land? Uses the same UTC day +/- tolerance window as sched().
# DUE only when the team can still act: the scheduled day is after the creation day, its tolerance window is still open
# and no point has landed. A scheduled day on or before creation is not owed by this server: NOT YET DUE (next_d = the
# first scheduled day after creation). Never changes Status.
# iso is the UTC date of the newest point of that class ("" when there is none, or when DUE / NOT YET DUE).
def last_check($pts; $due; $tol; $cday; $next):
  (if ($pts | length) == 0 then null else ($pts | max) end) as $newest
  | (if $newest == null then "" else ($newest | day | diso) end) as $iso
  | any($pts[]; . >= ($due - $tol) * SECONDS_PER_DAY and . < ($due + 1 + $tol) * SECONDS_PER_DAY) as $hit
  | ((($due + 1 + $tol) * SECONDS_PER_DAY) <= $now) as $closed
  | if $due <= $cday then {st: "NOT YET DUE", iso: "", exp_d: $due, next_d: $next}
    elif $hit then {st: "OK", iso: $iso, exp_d: $due}
    elif $closed | not then {st: "DUE", iso: "", exp_d: $due}
    else {st: "MISSED", iso: $iso, exp_d: $due} end;
# last_txt(last_check result): cell text is the result word (OK / MISSED / DUE / NOT YET DUE / N/A / UNKNOWN);
# NOT YET DUE adds the first scheduled day this server owes, e.g. "NOT YET DUE (first due Sun 03 Jan 2027)".
def last_txt($x): if $x.st == "NOT YET DUE" and $x.next_d != null then "NOT YET DUE (first due \($x.next_d | dshort) \($x.next_d | dgm | .[0]))" else $x.st end;
# last_na / last_unk: N/A and UNKNOWN rows (replicas / unreadable), with the same object shape.
def last_na: {st: "N/A", iso: "", exp_d: null, text: "N/A"};
def last_unk: {st: "UNKNOWN", iso: "", exp_d: null, text: "UNKNOWN"};

# evaluate: one resource from the data document -> one report row (status, per-schedule counts, gaps, warnings,
# recovery point diagnostics, settings). Uses $now and $cfg; never reads AWS.
def evaluate:
  . as $r
  | ($now | day) as $today
  | (if $r.created_epoch == null then -1 else ($r.created_epoch | day) end) as $cday
  # exception start_date (._xf: backup types whose misses before start_date are excused -> start day number).
  # A covered type is evaluated as if the server only owed backups from start_date on: scheduled days on or after
  # start_date count, like days after the creation day. $cd_<type> = the creation day, raised to start_date - 1.
  | ($r._xf // {}) as $xf
  | def cdf($k): if $xf[$k] == null then $cday else ([$cday, $xf[$k] - 1] | max) end;
  cdf("daily") as $cd_daily | cdf("weekly") as $cd_weekly | cdf("monthly") as $cd_monthly
  | (($now - ($r.created_epoch // $now)) / SECONDS_PER_DAY) as $age
  | $cfg.tolerance_days as $tol
  # automated backups (daily) and live, unexpired AWS Backup points with their class and retention (weekly / monthly / yearly)
  | [ $r.snapshots[]? | select(.kind == "automated" and (.status // "available") == "available") ] as $auto
  | ($auto | map(.created_epoch) | max) as $last_auto
  | ([ $r.snapshots[]? | select(.kind == "backup" and rp_live and (.expires_epoch == null or .expires_epoch > $now))
       | . + {class: rp_class, ret: rp_ret} ]) as $rps
  # daily decision: exempt replica -> N/A; snapshots unreadable -> UNKNOWN; else check the last $cfg.daily UTC days
  # (tolerance 0), retention >= daily and the newest backup <= daily_max_age_h. Any gap = FAIL; too young or none yet = DUE.
  | (if role_exempt($r) then {st: "N/A", have: null, need: null, gap: "", missing: []}
     elif $r.snap_ok == false then {st: "UNKNOWN", have: null, need: $cfg.daily, gap: "snapshots unreadable", missing: []}
     else sched([ range(0; $cfg.daily + SPARE_SLOTS) | $today - . ]; [ $auto[].created_epoch ]; 0; $cfg.daily; null; $cd_daily)
          # counts mode: the same count of days with an automated backup (this check never used tolerance-days), but no dates are listed
          | (if counts then . + {missing: []} else . end) as $s
       | (if $last_auto == null then null else (($now - $last_auto) / SECONDS_PER_HOUR | r1) end) as $h
       | [ (if ($r.retention // 0) < $cfg.daily then "daily: retention \($r.retention // 0)d < \($cfg.daily)d" else empty end),
           (if $h == null then (if $age * HOURS_PER_DAY > $cfg.daily_max_age_h then "daily: no automated backup" else empty end)
            elif $h > $cfg.daily_max_age_h then "daily: last automated \($h)h ago" else empty end),
           (if stx($s) == "FAIL" then (if counts then "daily \($s.have)/\($s.need)" + ctail("daily") else "daily \($s.have)/\($s.need) missing \([ $s.missing[] | dshort ] | join(", "))" end) else empty end) ] as $g
       | $s + {last_h: $h, gap: ($g | join("; ")), full_d: (if $s.need < $s.target then ($cd_daily + $s.target) else null end),
               st: (if ($g | length) > 0 then "FAIL" elif stx($s) == "DUE" or $h == null then "DUE" else "OK" end)} end) as $daily
  # weekly / monthly anchors: $lastw = the latest scheduled weekday on or before today; $mi = this month index
  | $cfg.weekly_weekday as $wd | $cfg.monthly_weekday as $md
  | (if $cfg.weekly == "auto" then null else $cfg.weekly end) as $wn
  | (($today - (($today | dow) - $wd + DAYS_PER_WEEK) % DAYS_PER_WEEK)) as $lastw
  | ($now | gmtime | .[0] * MONTHS_PER_YEAR + .[1]) as $mi
  # counts mode windows (day numbers): weekly = the last weekly-window-days days including today; monthly = N months back
  # from today's date, plus MONTHLY_SLACK_DAYS ($mstart0 without the slack, for the excess warning)
  | ($today - $cfg.weekly_window_days + 1) as $wstart
  | mback($today; $mi; $cfg.monthly) as $mstart0
  | ($mstart0 - MONTHLY_SLACK_DAYS) as $mstart
  # weekly / monthly / yearly: N/A for secondaries and replicas (daily only, unless replica-exempt-engines makes them always COMPLIANT), UNKNOWN if recovery points are unreadable.
  # weekly candidates go back 7 days at a time from $lastw; monthly candidates are the first <weekday> of past months.
  | ([ $rps[] | select(.class == "weekly") | .created_epoch ]) as $wp
  | ([ $rps[] | select(.class == "monthly") | .created_epoch ]) as $mp
  | (if $r.global_role == "secondary" or $r.global_role == "replica" then
       {weekly: {st: "N/A"}, monthly: {st: "N/A"}, yearly: {st: "N/A"}}
     elif $r.backup_ok == false then
       {weekly: {st: "UNKNOWN"}, monthly: {st: "UNKNOWN"}, yearly: {st: "UNKNOWN"}}
     else
       (if counts then
            # counts: weekly-class points created in the last weekly-window-days UTC days (target = weekly, or floor(window / 7) for auto);
            # expected now = whole weeks since the resource was created (closed days only), at most the target
            (if $wn == null then ($cfg.weekly_window_days / DAYS_PER_WEEK | floor) else $wn end) as $wt
            | ([ $wstart, (if $xf.weekly == null then $wstart else $xf.weekly end) ] | max) as $wstart_x
            | ccount([ $wp[] | select(day >= $wstart_x) ] | length; ([ $wt, ((($today - 1 - $cd_weekly) / DAYS_PER_WEEK) | floor | [., 0] | max) ] | min); $wt)
          else sched([ range(0; ($wn // ($cfg.weekly_window_days / DAYS_PER_WEEK | floor)) + SPARE_SLOTS + 1) | $lastw - DAYS_PER_WEEK * . ]; $wp; $tol; $wn; $today - $cfg.weekly_window_days; $cd_weekly) end) as $w
       | (if counts then
            # counts: monthly-class points created in the last N months (+ MONTHLY_SLACK_DAYS), catch-ups count; expected now = whole months since the
            # month the resource was created, not counting the current one, at most N
            (if $r.created_epoch == null then null else ($r.created_epoch | gmtime | .[0] * MONTHS_PER_YEAR + .[1]) end) as $cmi
            # start_date: months whose monthly day is on or after start_date, before the current month
            | (if $xf.monthly == null then (if $cmi == null then $cfg.monthly else [($mi - $cmi - 1), 0] | max end)
               else [ range($mi - $cfg.monthly - 1; $mi) | firstdow(.; $md) | select(. >= $xf.monthly and . > $cday and ((dgm | .[0] * MONTHS_PER_YEAR + .[1]) < $mi)) ] | length end) as $mneed_x
            | ([ $mstart, (if $xf.monthly == null then $mstart else $xf.monthly end) ] | max) as $mstart_x
            | ccount([ $mp[] | select(day >= $mstart_x) ] | length; ([ $cfg.monthly, $mneed_x ] | min); $cfg.monthly)
          else sched([ range(0; $cfg.monthly + SPARE_SLOTS) | firstdow($mi - .; $md) ]; $mp; $tol; $cfg.monthly; null; $cd_monthly) end) as $m
       | {weekly: ($w + {st: stx($w), dfmt: "week",
                         full_d: (if $w.need < $w.target then
                                     (if counts then $cd_weekly + DAYS_PER_WEEK * $w.target + 1
                                      elif $wn == null then $cd_weekly + $cfg.weekly_window_days
                                      else (($cd_weekly + 1) as $f | $f + (($wd - ($f | dow) + DAYS_PER_WEEK) % DAYS_PER_WEEK) + DAYS_PER_WEEK * ($wn - 1)) end) else null end)}),
          monthly: ($m + {st: stx($m), dfmt: "month",
                          full_d: (if $m.need < $m.target then
                                      (if counts then mfirst((if $xf.monthly != null then ([$cd_monthly + 1, 0] | max | dgm | .[0] * MONTHS_PER_YEAR + .[1]) elif $r.created_epoch == null then $mi else ($r.created_epoch | gmtime | .[0] * MONTHS_PER_YEAR + .[1]) end) + $cfg.monthly + 1)
                                       else ([ range(0; $cfg.monthly + MONTHS_AHEAD) | firstdow(($cd_monthly | dgm | .[0] * MONTHS_PER_YEAR + .[1]) + .; $md) | select(. > $cd_monthly) ][$cfg.monthly - 1]) end)
                                    else null end)}),
          # yearly: distinct calendar years with a yearly-class point; DUE while the resource is younger than N years
          yearly: (if $cfg.yearly > 0 then
                     ([ $rps[] | select(.class == "yearly" and ($xf.yearly == null or (.created_epoch | day) >= $xf.yearly)) | .created_epoch | year ] | unique | length) as $y
                     # start_date: only the years from the start_date year on are owed (at most yearly)
                     | (if $xf.yearly == null then $cfg.yearly else ([$cfg.yearly, ($today | year) - ($xf.yearly | year) + 1] | min) end) as $yneed
                     | {have: $y, need: $yneed, target: $cfg.yearly, missing: [],
                        st: (if $y >= $yneed then "OK" elif ($xf.yearly != null and $yneed < $cfg.yearly) or $age < $cfg.yearly * DAYS_PER_YEAR then "DUE" else "FAIL" end)}
                   else {st: "OFF"} end)} end) as $wmy
  # fin: add the date the full schedule will be due (full_on, shown as NOT YET DUE until) when need < target
  | def fin: if .full_d != null then . + {full_on: (.full_d | dlong), full_on_iso: (.full_d | dwk)} else . end;
  ($daily | fin) as $daily | ($wmy | map_values(fin)) as $wmy
  # latest weekly / latest monthly: latest expected scheduled day (weekday / first-<day>), even in counts mode.
  # N/A and UNKNOWN follow the weekly/monthly check; these results never go into $sts (Status is unchanged).
  # next weekly / monthly scheduled day after the creation day: the first one this server owes (shown when NOT YET DUE)
  | (($cd_weekly + 1) as $f | $f + (($wd - ($f | dow) + DAYS_PER_WEEK) % DAYS_PER_WEEK)) as $wnext
  | ([ range(0; 3) | firstdow(($cd_monthly | dgm | .[0] * MONTHS_PER_YEAR + .[1]) + .; $md) | select(. > $cd_monthly) ] | first) as $mnext
  | (if $wmy.weekly.st == "N/A" then last_na elif $wmy.weekly.st == "UNKNOWN" then last_unk
     else last_check($wp; $lastw; $tol; $cd_weekly; $wnext) | . + {text: last_txt(.)} end) as $lw
  | (if $wmy.monthly.st == "N/A" then last_na elif $wmy.monthly.st == "UNKNOWN" then last_unk
     else last_check($mp; last_due($mi; $md; $today); $tol; $cd_monthly; $mnext) | . + {text: last_txt(.)} end) as $lm
  # mtxt(schedule; result): missing days as text (months for monthly, "Sat 24 Oct" for the others)
  | def mtxt($k; $c): if $k == "monthly" then [ $c.missing[] | mlabel ] else [ $c.missing[] | dshort ] end | join(", ");
  ([ ($daily | select(.st == "FAIL") | .gap),
       (if $daily.st == "UNKNOWN" then "daily: snapshots unreadable" else empty end),
       ($wmy | to_entries[] | select(.value.st == "FAIL") | "\(.key) \(.value.have)/\(.value.need)"
          + (if counts then ctail(.key) elif (.value.missing // []) | length > 0 then " missing " + mtxt(.key; .value) else "" end)),
       (if $wmy.weekly.st == "UNKNOWN" then "AWS Backup recovery points unreadable" else empty end),
       (if $lw.st == "MISSED" then "latest weekly missed" else empty end),
       (if $lm.st == "MISSED" then "latest monthly missed" else empty end) ] | join("; ")) as $gaps
  | ([ $rps[] | select(.class == "mismatch") ]) as $mis
  # every schedule status except OFF: the overall status is decided from this list below
  | ([ $daily.st, ($wmy[] | .st | select(. != "OFF")) ]) as $sts
  # per recovery point: why it was / wasn't counted (v1.3.1; shown in the HTML row detail)
  | $cfg.monthly_min_days as $mmin
  # wtxt / mtxt2: counted retention ranges as text for the per-point reasons
  | def wtxt: "the weekly range \($cfg.weekly_min_days)-\($cfg.weekly_max_days)d (expected \(exp_ret("weekly"))d)";
  def mtxt2: "the monthly range \($mmin)-\($cfg.monthly_max_days)d (expected \(exp_ret("monthly"))d)";
  # hitday(class): the checked scheduled day this point counts for (within +/- tol), or null
  def hitday($k): . as $p | [ ($wmy[$k]._days // [])[] | select($p >= (. - $tol) * SECONDS_PER_DAY and $p < (. + 1 + $tol) * SECONDS_PER_DAY) ] | first;
  ([ $r.snapshots[]? | select(.kind == "backup") ] | sort_by(-(.created_epoch // 0)) | map(
      . as $p | rp_ret as $ret | rp_class as $cl
      | (if .continuous then {counted: false, reason: "continuous backup (point-in-time restore), not a snapshot: never counted"}
         elif (.status == "COMPLETED" or .status == "AVAILABLE") | not then {counted: false, reason: "status \(.status // "unknown"): only COMPLETED / AVAILABLE count"}
         elif .expires_epoch != null and .expires_epoch <= $now then {counted: false, reason: "expired"}
         elif role_exempt($r) then {counted: false, reason: "not evaluated: replica/secondary exempt (replica-exempt-engines)"}
         elif $wmy.weekly.st == "N/A" then {counted: false, reason: "not evaluated: global secondary / replica (daily only)"}
         elif $wmy.weekly.st == "UNKNOWN" then {counted: false, reason: "not evaluated: recovery points unreadable"}
         elif $cl == "mismatch" then {counted: false, reason: (if $ret == null then "no expiry (never expires): not weekly or monthly" + (if $cfg.yearly > 0 then "" else "; yearly check is off" end)
                                                             else "retention \($ret)d is outside \(wtxt) and \(mtxt2)" end)}
         elif $cl == "yearly" then {counted: true, reason: "yearly (\(.created_epoch | year)), retention \(if $ret == null then "never expires" else "\($ret)d" end)"}
         else (if counts then (.created_epoch | day) as $cd | (if ($cl == "weekly" and $cd >= $wstart) or ($cl == "monthly" and $cd >= $mstart) then $cd else null end)
               else (.created_epoch | hitday($cl)) end) as $h
           | (if $cl == "weekly" then wtxt else mtxt2 end) as $win
           | rmis_note($cl; $ret) as $rn
           | if $h != null then {counted: true, ret_mismatch: ($rn != null), reason: ("\($cl): counts for \(if counts then "the last" + (ctail($cl) | sub("^ in last"; "")) elif $cl == "monthly" then ($h | dshort) + " (first \(wdname($md)))" else $h | dshort end), "
                 + (if $rn != null then "but \($rn)" else "retention \($ret)d as expected" end))}
             elif counts then {counted: false, reason: ("retention \($ret)d = \($cl), but \(.created_epoch | day | dshort) is older than the last" + (ctail($cl) | sub("^ in last"; "")))}
             else {counted: false, reason: ("retention \($ret)d = \($cl), but \(.created_epoch | day | dshort) is not within ±\($tol)d of a checked \(if $cl == "weekly" then wdname($wd) else "first " + wdname($md) end)"
                     + (if ($wmy[$cl]._days // []) | length > 0 then " (" + ([ $wmy[$cl]._days[] | dshort ] | join(", ")) + ")" else "" end))} end end)
      | {id: $p.id, c: $p.created_epoch, date: (if $p.created_epoch == null then "" else ($p.created_epoch | day | dwk) end),
         ret: $ret, class: $cl, status: ($p.status // ""), vault: ($p.vault // "")} + .)) as $diag
  # v1.4.0: retention mismatch (counted, highlighted), excess backups and over-retention (warnings, never a failure)
  | ([ (if ($r.retention // 0) > dret and $r.snap_ok != false then "daily retention \($r.retention)d, expected \(dret)d" else empty end),
       ($diag[] | select(.ret_mismatch == true) | rmis_note(.class; .ret)) ]
     | group_by(.) | map(if length > 1 then "\(.[0]) (x\(length))" else .[0] end)) as $rmt
  | (([ $diag[] | select(.ret_mismatch == true) ] | length) + (if ($r.retention // 0) > dret and $r.snap_ok != false then 1 else 0 end)) as $rmn
  | (if $r.snap_ok == false then null
     else ([ $auto[] | select(.created_epoch != null and .created_epoch >= $now - $cfg.daily * SECONDS_PER_DAY) ] | length) as $n
       | {n: $n, max: ($cfg.daily + 1), exp: "\($cfg.daily)"} end) as $exd
  | (if $wmy.weekly.st == "N/A" or $wmy.weekly.st == "UNKNOWN" then null
     else ([ $rps[] | select(.class == "weekly" and (if counts then (.created_epoch | day) >= $wstart else .created_epoch >= ($today - $cfg.weekly_window_days - $tol) * SECONDS_PER_DAY end)) ] | length) as $n
       | (if $wn == null then [($cfg.weekly_window_days / DAYS_PER_WEEK | floor), ($cfg.weekly_window_days / DAYS_PER_WEEK | ceil)] else [$wn, $wn] end) as $lh
       | {n: (if $wn == null or counts then $n else ([ $rps[] | select(.class == "weekly" and .created_epoch >= ($lastw - DAYS_PER_WEEK * ($wn - 1) - $tol) * SECONDS_PER_DAY) ] | length) end),
          max: $lh[1], exp: (if $lh[0] == $lh[1] then "\($lh[0])" else "\($lh[0])-\($lh[1])" end)} end) as $exw
  | (if $wmy.monthly.st == "N/A" or $wmy.monthly.st == "UNKNOWN" then null
     else (if counts then $mstart0 else ([ range(0; $cfg.monthly + SPARE_SLOTS) | firstdow($mi - .; $md) | select(. <= $today) ][$cfg.monthly - 1]) end) as $old
       | {n: ([ $rps[] | select(.class == "monthly" and (if counts then (.created_epoch | day) >= $old else .created_epoch >= (($old // 0) - $tol) * SECONDS_PER_DAY end)) ] | length), max: ($cfg.monthly + (if counts then 1 else 0 end)), exp: "\($cfg.monthly)"} end) as $exm
  | ({daily: $exd, weekly: $exw, monthly: $exm}) as $ex
  | ([ $ex | to_entries[] | select(.value != null and .value.n > .value.max) | "\(.key) \(.value.n) (expected \(.value.exp))" ] | join("; ")) as $ext
  | ([ $auto[] | select(.created_epoch != null and .created_epoch < over_cut($r.retention)) ] | sort_by(.created_epoch)) as $old
  | (if ($old | length) == 0 and ($auto | length) <= ($r.retention // 0) + 1 + rtol then ""
     else "holds \($auto | length) automated backup\(if ($auto | length) == 1 then "" else "s" end) for \($r.retention // 0)d retention"
          + (if ($old | length) > 0 then "; \($old | length) older than \($r.retention // 0)d, oldest \($old[0].id) (\(($now - $old[0].created_epoch) / SECONDS_PER_DAY | floor)d)" else "" end) end) as $ort
  # rset(class): distinct retentions of the counted points of one class, like "30d, 35d"
  | def rset($k): [ $rps[] | select(.class == $k) | .ret ] | unique | map("\(.)d") | join(", ");
  # status precedence: any FAIL -> NON-COMPLIANT, else any UNKNOWN -> UNKNOWN, else NOT YET DUE only when no backup is
  # owed yet at all (every daily / weekly / monthly check has need 0: nothing expected so far), else COMPLIANT.
  # A server that is still building up (need < target) but has every backup owed so far is COMPLIANT and counted in the %.
  ([ $daily, $wmy.weekly, $wmy.monthly ] | all((.need // 0) == 0) and $daily.st != "N/A") as $nothing_owed |
  { account_id: $r.account_id, region: $r.region, identifier: $r.id, type: $r.type, engine: $r.engine,
      engine_version: $r.engine_version, global_cluster: ($r.global_cluster // ""), global_role: (if ($r.global_role // "none") == "none" then "primary" else $r.global_role end),   # v1.6.1: "none" (older saved data) is shown as primary
      created: ($r.created_epoch | utc), created_epoch: $r.created_epoch,
      age_days: (if $r.created_epoch == null then null else ($age | floor) end),
      retention_days: $r.retention, last_automated_utc: ($last_auto | utc),
      last_automated_local: ($last_auto | loc), daily: ($daily | del(._days, .full_d)), weekly: ($wmy.weekly | del(._days, .full_d)),
      monthly: ($wmy.monthly | del(._days, .full_d)), yearly: ($wmy.yearly | del(._days, .full_d)),
      latest_weekly: $lw, latest_monthly: $lm,
      status: (if any($sts[]; . == "FAIL") then "NON-COMPLIANT" elif any($sts[]; . == "UNKNOWN") then "UNKNOWN"
               elif $nothing_owed then "NOT YET DUE" else "COMPLIANT" end),
      gaps: $gaps,
      not_yet_due: ([ ({k: "daily", v: $daily}, ($wmy | to_entries[] | {k: .key, v: .value})) | select(.v.full_on != null) | "\(.k) full on \(.v.full_on)" ] | join("; ")),
      warnings: (if ($mis | length) == 0 then "" else "retention doesn't match: \($mis | length) recovery point\(if ($mis | length) == 1 then "" else "s" end) ("
                   + ([ $mis[] | if .ret == null then "never expires" else "\(.ret)d" end ] | unique | join(", ")) + ") not counted" end),
      settings: {backup_window: ($r.backup_window // ""), copy_tags: (if $r.copy_tags == null then "" else $r.copy_tags end),
                 weekly_retention: rset("weekly"), monthly_retention: rset("monthly"), yearly_retention: rset("yearly"),
                 plans: ([ $rps[] | select(.plan != null or .rule != null) | "\(.plan // "?") / \(.rule // "?")" ] | unique | join(", ")),
                 schedules: ([ $rps[] | select(.cron != null) | .cron + (if .rtz then " (\(.rtz))" else "" end) ] | unique | join(", "))},
      manual: ([ $r.snapshots[]? | select(.kind == "manual") ] | length), automated: ($auto | length), backup_points: ($rps | length),
      retention_mismatch: ($rmt | join("; ")), retention_mismatch_count: $rmn,
      excess: $ext, excess_counts: ($ex | map_values(if . == null then null elif .n > .max then .n - .max else 0 end)),
      over_retention: $ort, over_retention_count: ($old | length),
      pitr: ([ $r.snapshots[]? | select(.kind == "backup" and .continuous == true and .created_epoch != null) | .created_epoch ]
             | if length > 0 then {on: true, since: (min | utc)} else {on: false, since: ""} end),
      recovery_points: [ $diag[] | del(.ret_mismatch) + (if .ret_mismatch == true then {retention_mismatch: rmis_note(.class; .ret)} else {} end) ] };

# cell(schedule result): text cell for txt output, like "3/4 · missing Sat 24 Oct", N/A, ? (unknown) or "" (off).
def cell($c): if $c.st == "N/A" then "N/A" elif $c.st == "UNKNOWN" then "?" elif $c.st == "OFF" then ""
  else (if ($c.target // $c.need) > $c.need then "\($c.have)/\($c.need) so far (target \($c.target))" else "\($c.have)/\($c.need)" end)
       + (if ($c.missing // []) | length > 0 then " · missing " + ([ $c.missing[] | if $c.dfmt == "month" then mlabel else dshort end ] | join(", ")) else "" end) end;
# HTML: compact count cell {t: "3/4" | "2/2 so far (target 4)", n: missing count, m: "Sat 24 Oct, ..."} and one-line gap summary
# ccell(schedule result): the same as an object {t: text, n: missing count, m: missing days} for the HTML page.
def ccell($c): if $c.st == "N/A" then {t: "N/A", n: 0, m: ""} elif $c.st == "UNKNOWN" then {t: "?", n: 0, m: ""} elif $c.st == "OFF" then {t: "", n: 0, m: ""}
  else {t: (if ($c.target // $c.need) > $c.need then "\($c.have)/\($c.need) so far (target \($c.target))" else "\($c.have)/\($c.need)" end),
        n: (($c.missing // []) | length),
        m: ([ ($c.missing // [])[] | if $c.dfmt == "month" then mlabel else dshort end ] | join(", "))} end;
# gsum: one short summary of a row's problems (failed schedules, unreadable, warnings) joined with " · ".
def gsum: . as $r
  | [ (["daily","weekly","monthly","yearly"][] as $k | $r[$k] | select(.st == "FAIL")
        | if ((.missing // []) | length) > 0 then "\($k) \(.missing | length) missing"
          elif $k == "daily" then (.gap | split("; ") | first)
          else "\($k) \(.have)/\(.need)" end),
      (if $r.weekly.st == "UNKNOWN" or $r.daily.st == "UNKNOWN" then "unreadable" else empty end),
      (if ($r.latest_weekly.st // "") == "MISSED" then "latest weekly missed" else empty end),
      (if ($r.latest_monthly.st // "") == "MISSED" then "latest monthly missed" else empty end),
      (if $r.warnings != "" then "retention warning" else empty end),
      (if ($r.retention_mismatch // "") != "" then "retention mismatch" else empty end),
      (if ($r.excess // "") != "" then "excess backups" else empty end),
      (if ($r.over_retention // "") != "" then "holds more than retention" else empty end) ] | join(" · ");
# ------------------------------------------------------------------ compliance exceptions (v1.6.0)
# $ARGS.named.exc = [null] or absent: feature off; [[entries]]: compliance_exceptions.conf entries (validated by the script).
# An unexpired entry for the scope makes the server compliant (actual_status keeps the evaluated one); expires = last valid
# UTC day; within 14 days -> "expiring soon"; actual already compliant -> "no longer needed"; past expiry -> normal status.
# exc_list: the exception entries passed with --slurpfile exc, or null when the feature is off.
def exc_list: (($ARGS.named.exc // [null])[0]);
# exc_on: true when an exceptions file is in use.
def exc_on: exc_list != null;
# exc_left(expires): days from today (UTC, $exc_now in tests) to the expiry day; 0 = last valid day, < 0 = expired.
def exc_left($d): (($d + "T00:00:00Z" | fromdateiso8601) / SECONDS_PER_DAY | floor) - (($ARGS.named.exc_now // $now) | floor / SECONDS_PER_DAY | floor);
# exc_find(scope; account; identifier): the first entry for this account + identifier (any case) that covers scope, or null.
def exc_find($scope; $acct; $id): ($id | ascii_downcase) as $i
  | [ exc_list[]? | select(.account == $acct and (.identifier | ascii_downcase) == $i and ((.scopes | index([$scope])) != null)) ] | .[0];
# exc_eval(entry; already compliant): exception columns. exception = no / yes / expired; flag = "exception expired",
# or "no longer needed" (evaluated status is already COMPLIANT) and / or "expiring soon" (14 days or less left).
def exc_eval($e; $ok):
  if $e == null then {exception: "no", exception_reason: "", exception_expires: "", exception_flag: ""}
  else exc_left($e.expires) as $d
  | {exception: (if $d < 0 then "expired" else "yes" end), exception_reason: $e.reason, exception_expires: $e.expires,
     exception_flag: (if $d < 0 then "exception expired"
                      else [ (if $ok then "no longer needed" else empty end), (if $d <= 14 then "expiring soon" else empty end) ] | join(", ") end)} end;
# exc_unmatched(scope; rows): entries for scope that match no row (typo, deleted server or another account): [{line, account, identifier}].
def exc_unmatched($scope; $rows):
  [ exc_list[]? | select((.scopes | index([$scope])) != null) | . as $e | ($e.identifier | ascii_downcase) as $i
    | select([ $rows[] | select(.account_id == $e.account and (.identifier | ascii_downcase) == $i) ] | length == 0)
    | {line, account, identifier} ];
# exc_counts(rows; scope): entries, applied, attention, expiring soon, no longer needed, expired and unmatched counts.
def exc_counts($rows; $scope):
  {entries: ([ exc_list[]? | select((.scopes | index([$scope])) != null) ] | length),
   applied: ([ $rows[] | select(.exception == "yes") ] | length),
   attention: ([ $rows[] | select(.exception == "yes" and .exception_flag != "") ] | length),
   expiring_soon: ([ $rows[] | select(.exception == "yes" and (.exception_flag | contains("expiring soon"))) ] | length),
   no_longer_needed: ([ $rows[] | select(.exception == "yes" and (.exception_flag | contains("no longer needed"))) ] | length),
   expired: ([ $rows[] | select(.exception == "expired") ] | length),
   unmatched: exc_unmatched($scope; $rows)};
# exc_apply: add the exception columns to a row; an active exception (yes) sets status COMPLIANT and the evaluated
# status is kept in actual_status. Expired entries change nothing (evaluated normally).
# exc_covers: text for what the exception covers: "all backups" (no types named) or e.g. "monthly only", "weekly + monthly only".
def exc_covers($e): if ($e.backup_types // null) == null then "all backups"
  else (["daily","weekly","monthly","yearly"] | map(select(. as $t | $e.backup_types | index($t))) | join(" + ")) + " only" end;
# exc_bad: the backup types that fail on this row (daily / weekly / monthly / yearly with st FAIL).
def exc_bad: . as $r | ["daily","weekly","monthly","yearly"] | map(select(($r[.].st // "") == "FAIL"));
# exc_start_day(entry): the start_date of an entry as a UTC day number, or null when the entry has none.
def exc_start_day($e): if ($e.start_date // null) == null then null else ($e.start_date + "T00:00:00Z" | fromdateiso8601) / SECONDS_PER_DAY | floor end;
# exc_apply($res): add the exception columns to a row ($res = the resource the row was evaluated from); an active
# exception (yes) sets status COMPLIANT and the evaluated status is kept in actual_status. Expired entries change
# nothing (evaluated normally).
# start_date: an active entry with a start_date excuses only misses before start_date for the covered types. The row is
# evaluated again with those types counted from start_date on; actual_status stays the un-excused evaluation.
# If that re-evaluation fails (a covered backup missed on or after start_date, or another type failing), the exception
# is "partial" and the row keeps the re-evaluated status (NON-COMPLIANT); UNKNOWN is never excused.
def exc_apply($res):
  . as $row | exc_find("backup"; .account_id; .identifier) as $e
  | exc_eval($e; .status == "COMPLIANT") as $v
  | . + $v + {actual_status: .status, exception_start_date: (if $e == null then "" else ($e.start_date // "") end)}
  | if $e == null then .
    else . + {exception_covers: exc_covers($e),
              # backup types the exception covers (all four when no type is named); used by the Due lists (only an active exception covering all backups leaves a server out of Due)
              exception_types: (if ($e.backup_types // null) == null then ["daily","weekly","monthly","yearly"] else $e.backup_types end)}
    | if $v.exception == "yes" and ($e.start_date // null) != null then
        exc_start_day($e) as $sd
        | ($e.backup_types // ["daily","weekly","monthly","yearly"]) as $cov
        | . as $row2
        | (($res + {_xf: ([$cov[] | {(.): $sd}] | add)}) | evaluate) as $x
        | $row2 + {daily: $x.daily, weekly: $x.weekly, monthly: $x.monthly, yearly: $x.yearly, latest_weekly: $x.latest_weekly,
               latest_monthly: $x.latest_monthly, gaps: $x.gaps, not_yet_due: $x.not_yet_due, recovery_points: $x.recovery_points}
        | if ($x.status | IN("NON-COMPLIANT", "UNKNOWN")) then . + {exception: "partial", status: $x.status}
          else . + {status: "COMPLIANT"} end
      else
        # typed exception: excused only when every failing backup type is covered (UNKNOWN or other failures are not excused)
        (if $v.exception == "yes" and ($e.backup_types // null) != null and (.actual_status | IN("NON-COMPLIANT", "UNKNOWN"))
            and ((exc_bad | length) == 0 or ([exc_bad[] | . as $t | $e.backup_types | index($t)] | any(. == null)))
         then .exception = "partial" else . end)
        | (if .exception == "yes" then .status = "COMPLIANT" else . end)
      end
    end;
# exc_since: " (before YYYY-MM-DD)" when the exception has a start_date (only misses before it are excused), else "".
def exc_since: if (.exception_start_date // "") != "" then " (before \(.exception_start_date))" else "" end;
# exc_notx: the NOT EXCUSED text of a partial exception: a missed backup on or after start_date, else a failing backup
# type the exception does not cover.
def exc_notx: . as $xr | if (.exception_start_date // "") != "" and ((exc_bad | length) == 0 or ([exc_bad[] | . as $t | ($xr.exception_types // []) | index($t)] | all(. != null)))
  then "NOT EXCUSED (missed backup after \(.exception_start_date))" else "NOT EXCUSED (failing backup not covered)" end;
# exc_label: status text for the CSV / text: "COMPLIANT (EXCEPTION)" for an applied exception.
def exc_label: if .exception == "yes" then "COMPLIANT (EXCEPTION)" else .status end;
# exc_cols: extra CSV columns when exceptions are on (none otherwise, so the CSV is unchanged without a file).
def exc_cols: if exc_on then ["exception","exception_reason","exception_start_date","exception_expires","exception_flag","actual_status"] else [] end;
# yon: the yearly check is on. ycols(cols): cols only when it is.
def yon: $cfg.yearly > 0;
def ycols($a): if yon then $a else [] end;
# compliance CSV, full column set (script --format csv --full-csv and the HTML "Export CSV" use these, so both are identical). Numbers per period,
# dates as "2026-10-24 Sat" so Excel never turns a cell into a date.
# PER: the schedules that get CSV columns.
def PER: ["daily","weekly","monthly"] + ycols(["yearly"]);
# chead: header row of the compliance CSV.
def chead: ["account_id","region","identifier","type","engine","engine_version","global_cluster","global_role","retention_days",
      "created_utc","age_days","backup_window","copy_tags_to_snapshot","last_automated_utc","last_automated_" + ($cfg.tz_label | ascii_downcase)]
    + [ PER[] as $k | "\($k)_status", "\($k)_found", "\($k)_expected", "\($k)_target", "\($k)_missing", "\($k)_full_on",
          (if $k == "weekly" then "latest_weekly" elif $k == "monthly" then "latest_monthly" else empty end) ]
    + ["status","not_yet_due","gaps","warnings","weekly_retention","monthly_retention","backup_plans",
       "retention_mismatch_count","retention_mismatch","excess_daily","excess_weekly","excess_monthly","excess",
       "over_retention_count","over_retention","counted_in_compliance_pct","pitr_enabled","pitr_since_utc","account_name"] + exc_cols;
# pcols(schedule result): the six CSV columns of one schedule (status, found, expected, target, missing, full on).
def pcols($c): if $c.st == "N/A" or $c.st == "UNKNOWN" or $c.st == "OFF" or $c.have == null then [$c.st, null, null, null, "", ""]
  else [$c.st, $c.have, $c.need, ($c.target // $c.need), ([ ($c.missing // [])[] | dwk ] | join("; ")), ($c.full_on_iso // "")] end;
# crow: one evaluated row -> compliance CSV values in chead order.
def crow: . as $r | [.account_id, .region, .identifier, .type, .engine, .engine_version, .global_cluster, .global_role, .retention_days,
             .created, .age_days, .settings.backup_window, .settings.copy_tags, .last_automated_utc, .last_automated_local]
           + [ PER[] as $k | ($r[$k] | pcols(.)[]),
                 (if $k == "weekly" then $r.latest_weekly.text elif $k == "monthly" then $r.latest_monthly.text else empty end) ]
           + [exc_label, .not_yet_due, .gaps, .warnings, .settings.weekly_retention, .settings.monthly_retention, .settings.plans,
              .retention_mismatch_count, .retention_mismatch, .excess_counts.daily, .excess_counts.weekly, .excess_counts.monthly, .excess,
              .over_retention_count, .over_retention, (if .status == "NOT YET DUE" then "no" else "yes" end),
              (if .pitr.on then "yes" else "no" end), .pitr.since, (.account_name // "")] + [exc_cols[] as $c | $r[$c] // ""];
# Short compliance CSV (the script default; --full-csv writes the full chead / crow set above). cshort picks these columns by
# header name, so the order below is the file order and the full definitions stay available to the HTML page.
def SHORT_CSV: ["account_id","account_name","region","identifier","engine","type","global_role","status","not_yet_due","daily_status","weekly_status","monthly_status",
      "daily_found","daily_expected","weekly_found","weekly_expected","monthly_found","monthly_expected"]
    + ycols(["yearly_status","yearly_found","yearly_expected"]) + ["latest_weekly","latest_monthly","last_automated_" + ($cfg.tz_label | ascii_downcase),"retention_days","backup_plans","gaps","warnings"] + exc_cols;
# cshort(full): the short CSV columns of a full chead or crow array.
def cshort($full): chead as $h | [ SHORT_CSV[] as $n | $full[$h | index($n)] ];
# full_csv: --full-csv was given (1; the argument is optional, so other callers need not pass it).
def full_csv: ($ARGS.named.full_csv // 0) == 1;
# cstr: values -> strings (null -> "").
def cstr: map(if . == null then "" else tostring end);
# csvcell: one CSV value as a string. All-digit values with a leading zero (e.g. AWS
# account ID 011111111111) become ="..." so Excel keeps the zeros. Other cells that
# start with = + @ - get a ' so spreadsheets do not run them as a formula. The wrap
# is applied first so the guard does not prefix the ="..." form.
def csvcell:
  if . == null then "" else tostring end
  | if test("^0[0-9]+$") then "=\"\(.)\""
    elif test("^[=+@-]") then "'" + .
    else . end;
# csvrow: values -> one CSV line (script --format csv and the HTML export use this).
def csvrow: map(csvcell) | @csv;
# rows: evaluate every resource, add the account name, apply exceptions, sort (account, global cluster group, region, id).
def rows: anmap as $an | [ .resources[] | . as $res | evaluate | . + {account_name: ($an[.account_id] // "")} | if exc_on then exc_apply($res) else . end ]
  | sort_by(
      .account_id,
      (if (.global_cluster // "") != "" and .global_cluster != "unknown" then .global_cluster else .identifier end),
      (if (.global_cluster // "") != "" and .global_cluster != "unknown" then (if .global_role == "primary" then 0 else 1 end) else 0 end),
      .region,
      .identifier
    );
# totals(rows): counts per status and the compliance % (compliant of all minus NOT YET DUE), plus exception counts.
def totals($rs): {resources: ($rs | length),
  compliant: ([ $rs[] | select(.status == "COMPLIANT") ] | length),
  non_compliant: ([ $rs[] | select(.status == "NON-COMPLIANT") ] | length),
  not_yet_due: ([ $rs[] | select(.status == "NOT YET DUE") ] | length),
  unknown: ([ $rs[] | select(.status == "UNKNOWN") ] | length)}
  | . + {compliance: ((.resources - .not_yet_due) as $d | {compliant: .compliant, of: $d, not_yet_due: .not_yet_due,
                       pct: (if $d == 0 then null else (100 * .compliant / $d | round) end)})}
  | if exc_on then . + {exceptions: exc_counts($rs; "backup")} else . end;
# comptxt(totals): "Compliance: 75% (3 of 4), 1 not yet due not counted".
def comptxt($t): if $t.compliance.pct == null then "Compliance: - (nothing due yet)"
  else "Compliance: \($t.compliance.pct)% (\($t.compliance.compliant) of \($t.compliance.of))" end
  + (if $t.not_yet_due > 0 then ", \($t.not_yet_due) not yet due not counted" else "" end);
# ruletxt_schedule: the rules in effect as one line in check-mode=schedule (unchanged since v1.7.2).
# secdaily: a secondary / replica row is checked for daily backups only (not covered by replica-exempt-engines). The "daily only" note is shown only then.
def secdaily($R): [$R[] | select((.global_role == "secondary" or .global_role == "replica") and (role_exempt(.) | not))] | length > 0;
def ruletxt_schedule($RR): "daily: each of the last \($cfg.daily) days (RDS automated, last <= \($cfg.daily_max_age_h)h)"
  + " · weekly every \(wdname($cfg.weekly_weekday)) " + (if $cfg.weekly == "auto" then "in the last \($cfg.weekly_window_days) days" else "x\($cfg.weekly)" end)
  + " (retention \($cfg.weekly_retention_days)d, counted \($cfg.weekly_min_days)-\($cfg.weekly_max_days)d)"
  + " · monthly first \(wdname($cfg.monthly_weekday)) x\($cfg.monthly) (retention \($cfg.monthly_retention_days)d, counted \($cfg.monthly_min_days)-\($cfg.monthly_max_days)d)"
  + (if yon then " · yearly x\($cfg.yearly)" else "" end)
  + " · daily retention \(dret)d · retention ±\(rtol)d · schedule ±\($cfg.tolerance_days)d, UTC dates" + (if secdaily($RR) then " · global secondaries: daily only" else "" end) + (if $cfg.replica_exempt_engines | length > 0 then " · replica-exempt-engines \($cfg.replica_exempt_engines | join(",")): always COMPLIANT" else "" end);
# ruletxt_counts: the same line in check-mode=counts (weekday, monthly-rule and tolerance-days are not used).
def ruletxt_counts($RR): "check-mode counts: daily at least \($cfg.daily) of the last \($cfg.daily) days have an RDS automated backup (last <= \($cfg.daily_max_age_h)h)"
  + " · weekly at least " + (if $cfg.weekly == "auto" then "\($cfg.weekly_window_days / DAYS_PER_WEEK | floor)" else "\($cfg.weekly)" end) + " points in the last \($cfg.weekly_window_days) days"
  + " (retention \($cfg.weekly_retention_days)d, counted \($cfg.weekly_min_days)-\($cfg.weekly_max_days)d)"
  + " · monthly at least \($cfg.monthly) points in the last \($cfg.monthly) month\(if $cfg.monthly == 1 then "" else "s" end) (+\(MONTHLY_SLACK_DAYS) days) (retention \($cfg.monthly_retention_days)d, counted \($cfg.monthly_min_days)-\($cfg.monthly_max_days)d)"
  + (if yon then " · yearly x\($cfg.yearly)" else "" end)
  + " · daily retention \(dret)d · retention ±\(rtol)d, UTC dates" + (if secdaily($RR) then " · global secondaries: daily only" else "" end) + (if $cfg.replica_exempt_engines | length > 0 then " · replica-exempt-engines \($cfg.replica_exempt_engines | join(",")): always COMPLIANT" else "" end);
# ruletxt: the rules in effect as one line (text output header).
def ruletxt($RR): if counts then ruletxt_counts($RR) else ruletxt_schedule($RR) end;
# v1.5.1 page header: one bullet per rule, every value from $cfg; tolerances / counted ranges in ⓘ tips
# htip(text): HTML info icon with text as its tooltip.
def htip($t): " <span class=\"ti\" tabindex=\"0\" title=\"\($t | @html)\">&#9432;</span>";
# hdrhtml(rows): HTML header list with one bullet per rule, all values from $cfg.
def hdrhtml($R):
  $cfg.monthly_min_days as $mmin
  | "<ul class=\"hdr\" id=\"hdr\">"
  + "<li>Generated \($now | loc) (\($now | utc))</li>"
  + "<li id=\"h-daily\">Daily: " + (if counts then "at least \($cfg.daily) of the last \($cfg.daily) days" else "last \($cfg.daily) days" end) + ", newest within \($cfg.daily_max_age_h)h, retention \(dret)d</li>"
  + (if counts then "<li id=\"h-weekly\">Weekly: at least " + (if $cfg.weekly == "auto" then "\($cfg.weekly_window_days / DAYS_PER_WEEK | floor)" else "\($cfg.weekly)" end) + " points in the last \($cfg.weekly_window_days) days, retention \($cfg.weekly_retention_days)d"
      + htip("Check mode counts (any weekday). Counted when retention is \($cfg.weekly_min_days)-\($cfg.weekly_max_days)d; retention ±\(rtol)d; dates in UTC") + "</li>"
    else "<li id=\"h-weekly\">Weekly: every \(wdname($cfg.weekly_weekday)), "
    + (if $cfg.weekly == "auto" then "last \($cfg.weekly_window_days) days" else "last \($cfg.weekly)" end)
    + ", retention \($cfg.weekly_retention_days)d"
    + htip("Counted when retention is \($cfg.weekly_min_days)-\($cfg.weekly_max_days)d; retention ±\(rtol)d; schedule ±\($cfg.tolerance_days)d; dates in UTC") + "</li>" end)
  + (if counts then "<li id=\"h-monthly\">Monthly: at least \($cfg.monthly) points in the last \($cfg.monthly) month\(if $cfg.monthly == 1 then "" else "s" end), retention \($cfg.monthly_retention_days)d"
      + htip("Check mode counts (any day; catch-up points count). Counted when retention is \($mmin)-\($cfg.monthly_max_days)d; retention ±\(rtol)d; the window has \(MONTHLY_SLACK_DAYS) days of slack; dates in UTC") + "</li>"
    else "<li id=\"h-monthly\">Monthly: first \(wdname($cfg.monthly_weekday)), last \($cfg.monthly) months, retention \($cfg.monthly_retention_days)d"
    + htip("Counted when retention is \($mmin)-\($cfg.monthly_max_days)d; retention ±\(rtol)d; schedule ±\($cfg.tolerance_days)d; dates in UTC") + "</li>" end)
  + (if yon then "<li id=\"h-yearly\">Yearly: last \($cfg.yearly)</li>" else "" end)
  + (if $cfg.replica_exempt_engines | length > 0 then "<li id=\"h-exempt\">Role=replica/secondary matching \($cfg.replica_exempt_engines | join(",")): always COMPLIANT</li>" else "" end)
  + (if secdaily($R) then "<li id=\"h-global\">Global secondaries: daily only</li>" else "" end)
  + "</ul>";

# orphaned manual snapshots (data .orphans, absent in v1.0/v1.1 files). Source status of one entry:
# SHARED     shared to this account, or copied from a snapshot in another account
# EXISTING   cross-region copy whose source still exists in its source region (same account, region scanned)
# UNVERIFIED cross-region copy whose source region was not scanned
# ORPHANED   source cluster / instance is not in this account + region (deleted, or only a same-name one elsewhere)
# osrc(regions): source status of one orphan candidate (see the list above); regions = the scanned regions with their existing ids.
def osrc($regs):
  if .kind == "shared" or (.source_account != null and .source_account != .account_id) then "SHARED"
  elif .source_region != null and .source_region != .region then
    . as $o | ([ $regs[] | select(.account == $o.account_id and .region == $o.source_region and .existing != null) ] | first) as $sr
    | if $sr == null then "UNVERIFIED"
      elif ($sr.existing[if .type == "cluster" then "clusters" else "instances" end] | index([$o.source_id])) then "EXISTING"
      else "ORPHANED" end
  else "ORPHANED" end;
# price: snapshot price per GB-month. usd: round to cents.
def price: $cfg.snapshot_price_per_gb;
def usd: (. * 100 | round) / 100;
# orows(document): orphan candidates with source status, age in days and estimated monthly cost, oldest first.
def orows($D): [ ($D.orphans // [])[] | . + {source_status: osrc($D.regions)}
                 | . + {age_days: (if .created_epoch == null then null else (($now - .created_epoch) / SECONDS_PER_DAY | floor) end),
                        est_monthly_usd: (if .size_gb == null then null else (.size_gb * price | usd) end)} ]
               | sort_by(.created_epoch, .account_id, .region, .id);
# ototals(orphans): totals for ORPHANED snapshots (count, GB, USD) plus SHARED / UNVERIFIED counts.
def ototals($O): [ $O[] | select(.source_status == "ORPHANED") ] as $o
  | {orphaned: ($o | length), size_gb: ([ $o[].size_gb // 0 ] | add // 0), est_monthly_usd: ([ $o[].est_monthly_usd // 0 ] | add // 0 | usd),
     shared: ([ $O[] | select(.source_status == "SHARED") ] | length), unverified: ([ $O[] | select(.source_status == "UNVERIFIED") ] | length),
     price_per_gb_month: price};
# gbtxt: GB as "700 GB" or "1.8 TB".
def gbtxt: if . >= 1024 then "\(. / 1024 | r1) TB" else "\(. | r1 | tostring | sub("\\.0$"; "")) GB" end;
# osumtxt(totals): one-line orphaned snapshot summary for the log and the reports.
def osumtxt($t): "\($t.orphaned) orphaned snapshot\(if $t.orphaned == 1 then "" else "s" end), \($t.size_gb | gbtxt), ~$\(if $t.est_monthly_usd >= 10 then ($t.est_monthly_usd | round) else $t.est_monthly_usd end)/month (estimate)";

# ------------------------------------------------------------------ HTML page data, packed (v1.9.0)
# The page decodes this back (rbcUnpack in lib/backup_page.js) into exactly the object that used to be embedded, so
# the page and its in-page CSV export behave as before; only the file is smaller. Two steps:
# rp_shared: each row's AWS Backup recovery point already sits in .snaps (same id, time, retention, class, status,
#   vault); the row keeps only {"@": [snaps index, point index], date, counted, reason, ...}. A point whose fields
#   differ in any way keeps its full object, so nothing is guessed.
def RP_SHARED_KEYS: ["id","c","date","ret","class","status","vault"];
def rp_shared:
  . as $P
  | (reduce range(0; $P.snaps | length) as $i ({}; reduce range(0; $P.snaps[$i].s | length) as $j (.;
       $P.snaps[$i].s[$j] as $s | if $s.kind == "backup" and ($s.id | type) == "string" and (has($s.id) | not) then .[$s.id] = [$i, $j] else . end))) as $AT
  | .rows |= map(if (.recovery_points | type) == "array" then .recovery_points |= map(
        . as $p | ($AT[($p.id // "") | tostring]) as $at
        | (if $at == null then null else $P.snaps[$at[0]].s[$at[1]] end) as $s
        | if $s != null and (keys_unsorted[0:7]) == RP_SHARED_KEYS and $s.c == $p.c and $s.rd == $p.ret and $s.cl == $p.class
             and ($s.st // "") == $p.status and $s.v == $p.vault
          then {"@": $at, date: .date} + del(.id, .c, .date, .ret, .class, .status, .vault)
          else . end) else . end);
# pack: {pack: 1, s: strings, k: key lists, d: value}. In d a JSON number is an index into s (a string), a JSON string
#   is a number written as text (decoded with Number(), the same text tojson wrote), an array [0, v...] is a list and
#   [n, v...] (n >= 1) an object with the keys k[n - 1]. null / true / false stay as they are. Frequent strings get
#   the smallest indexes.
def pack:
  . as $d
  | ([ $d | .. | strings ] | group_by(.) | sort_by(-length) | map(.[0])) as $S
  | (reduce range(0; $S | length) as $i ({}; .[$S[$i]] = $i)) as $SI
  | ([ $d | .. | objects | keys_unsorted ] | unique) as $K
  | (reduce range(0; $K | length) as $i ({}; .[$K[$i] | tojson] = $i + 1)) as $KI
  | def p: if type == "string" then $SI[.] elif type == "number" then tojson elif type == "array" then [0] + map(p)
           elif type == "object" then [$KI[keys_unsorted | tojson]] + [ .[] | p ] else . end;
  {pack: 1, s: $S, k: $K, d: ($d | p)};

# ------------------------------------------------------------------ main program
# Evaluate once ($R rows, $O orphans, $OT orphan totals), then print the output selected by $mode.
. as $D | rows as $R | orows($D) as $O | ototals($O) as $OT
# unmatched exceptions are checked against every scanned server ($D.exc_ids is set by --non-compliant-only)
# totals_all: totals of $R, with unmatched exceptions checked against every scanned server
| def totals_all: totals($R) | if .exceptions then .exceptions.unmatched = exc_unmatched("backup"; ($D.exc_ids // $R)) else . end;
  if $mode == "rows" then $R
  elif $mode == "totals" then totals_all   # --non-compliant-only: totals of every server, stored as .all_totals
  elif $mode == "osum" then osumtxt($OT)
  elif $mode == "exclog" then   # script log lines (tab: W = warning, I = info); @FILE@ = exceptions file name
    if exc_on then totals_all.exceptions as $e
      | ($e.unmatched[] | "W\tException @FILE@:\(.line) (\(.account) \(.identifier)) matched no server in this report"),
        ($R[] | select(.exception == "expired") | "W\tException for \(.account_id) \(.identifier) expired on \(.exception_expires): evaluated normally (\(.status))"),
        "I\tExceptions (backup): \($e.applied) applied (counted as COMPLIANT), \($e.attention) expiring soon or no longer needed, \($e.expired) expired, \($e.unmatched | length) unmatched"
    else empty end
  elif $mode == "ocsv" then   # orphaned manual snapshots only, oldest first
    (["account_id","region","snapshot_id","type","source_id","engine","engine_version","created_utc","created_" + ($cfg.tz_label | ascii_downcase),
      "age_days","size_gb","est_monthly_usd","encrypted","kms_key"] | csvrow),
    ($O[] | select(.source_status == "ORPHANED")
     | [.account_id, .region, .id, .type, .source_id, .engine, .engine_version, (.created_epoch | utc), (.created_epoch | loc),
        .age_days, .size_gb, .est_monthly_usd, .encrypted, .kms_key] | csvrow)
  elif $mode == "json" then
    {tool: "rds_backup_compliance_report", version: $tool, generated_utc: ($now | utc), generated_local: ($now | loc),
     accounts: $D.accounts, thresholds: ($cfg | del(.tz_offset)), totals: totals_all,
     regions: [ $D.regions[] | select(.status != "empty") | del(.existing) ], rows: $R,
     orphan_totals: ($OT + {summary: osumtxt($OT)}),
     orphaned_snapshots: [ $O[] | . + {created_utc: (.created_epoch | utc), created_local: (.created_epoch | loc)} ]}
  elif $mode == "csv" then
    (if full_csv then chead else cshort(chead) end | csvrow), ($R[] | crow | if full_csv then . else cshort(.) end | csvrow)
  elif $mode == "bcsv" then   # same columns and order as the HTML Backups tab "Export CSV"
    (["account_id","region","identifier","type","kind","snapshot_or_recovery_point","created_utc","created_" + ($cfg.tz_label | ascii_downcase),
      "age_days","status","size_gb","rule","retention_days","expires_utc","vault","source_status","backup_type","schedule"] | csvrow),
    ($D.resources | sort_by(.account_id, .region, .id)[] as $r
     | $r.snapshots | sort_by(-.created_epoch)[]
     | [$r.account_id, $r.region, $r.id, $r.type, .kind, .id, (.created_epoch | utc), (.created_epoch | loc),
        (if .created_epoch == null then null else (($now - .created_epoch) / SECONDS_PER_DAY | floor) end), .status, .size_gb,
        (if .kind == "backup" then rp_class elif .kind == "automated" then "daily" else "" end),
        (if .kind == "backup" then rp_ret else null end), (.expires_epoch | utc), (.vault // ""), "EXISTING", btype, bsched] | csvrow),
    ($O | sort_by(.account_id, .region, .source_id, -.created_epoch)[]
     | [.account_id, .region, .source_id, .type, "manual", .id, (.created_epoch | utc), (.created_epoch | loc), .age_days, .status, .size_gb,
        "", null, "", "", .source_status, "manual", "not_counted"] | csvrow)
  elif $mode == "mcsv" then
    (["account_id","region","identifier","type","engine","snapshot","created_utc","created_" + ($cfg.tz_label | ascii_downcase),"age_days","status","size_gb","source_status"] | csvrow),
    ([ $D.resources[] as $r | $r.snapshots[]? | select(.kind == "manual" and .created_epoch != null
         and ($now - .created_epoch) > $cfg.manual_older_than * SECONDS_PER_DAY) | {r: $r, s: ., o: "EXISTING"} ]
     + [ $O[] | select(.created_epoch != null and ($now - .created_epoch) > $cfg.manual_older_than * SECONDS_PER_DAY)
         | {r: {account_id, region, id: .source_id, type, engine}, s: ., o: .source_status} ]
     | sort_by(.s.created_epoch, .r.account_id, .r.id)[]
     | [.r.account_id, .r.region, .r.id, .r.type, .r.engine, .s.id, (.s.created_epoch | utc), (.s.created_epoch | loc),
        (($now - .s.created_epoch) / SECONDS_PER_DAY | floor), .s.status, .s.size_gb, .o] | csvrow)
  elif $mode == "txt" then
    ($D.all_totals // totals_all) as $t   # with --non-compliant-only the totals still count every server
    | "RDS backup compliance - account \($D | accounts_label)",
      "Generated \($now | utc) / \($now | loc)",
      "Rule: \(ruletxt($R))",
      "Orphaned manual snapshots: \(osumtxt($OT)) at $\(price)/GB-month - rough upper estimate, snapshot billing is incremental",
      comptxt($t),
      "Resources \($t.resources): compliant \($t.compliant)\(if $t.exceptions then " (incl. \($t.exceptions.applied) exceptions)" else "" end), non-compliant \($t.non_compliant), not yet due \($t.not_yet_due), unknown \($t.unknown)",
      "",
      ([ "ACCOUNT", "REGION", "IDENTIFIER", "TYPE", "ROLE", "AGE_DAYS", "DAILY", "WEEKLY", "LATEST_WEEKLY", "MONTHLY", "LATEST_MONTHLY" ] + ycols(["YEARLY"]) + [ "STATUS", "GAPS", "WARNINGS" ] | join("\t")),
      ($R[] | [ (if (.account_name // "") != "" then "\(.account_name) (\(.account_id))" else .account_id end), .region, .identifier, .type, .global_role, (.age_days // "" | tostring), cell(.daily), cell(.weekly), .latest_weekly.text, cell(.monthly), .latest_monthly.text ] + ycols([cell(.yearly)])
              + [ exc_label, ([.gaps, .not_yet_due] | map(select(. != "")) | join("; ")),
                 ([ .warnings, (.retention_mismatch // "" | if . != "" then "retention mismatch: " + . else . end),
                    (.excess // "" | if . != "" then "excess backups: " + . else . end),
                    (.over_retention // "" | if . != "" then "holds more than retention: " + . else . end) ] | map(select(. != "")) | join("; ")) ] | join("\t")),
      (if $t.exceptions then "", "Exceptions: \($t.exceptions.applied) applied (counted as compliant)"
          + (if $t.exceptions.attention > 0 then "; expiring soon or no longer needed: \($t.exceptions.attention)" else "" end)
          + (if $t.exceptions.expired > 0 then "; expired: \($t.exceptions.expired)" else "" end),
         ($R[] | select(.exception != "no") | "  \(.account_id) \(.identifier) until \(.exception_expires), \(if .exception_covers then "covers \(.exception_covers)\(exc_since), " else "" end)actual \(.actual_status)"
            + (if .exception == "partial" then ", \(exc_notx)" else "" end)
            + (if .exception == "expired" then ", EXPIRED (evaluated normally)" elif .exception_flag != "" then " [\(.exception_flag)]" else "" end) + ": \(.exception_reason)"),
         ($t.exceptions.unmatched[] | "  line \(.line): \(.account) \(.identifier) matched no server") else empty end),
      (if any($D.regions[]; .status == "error") then "", "Region errors:", ($D.regions[] | select(.status == "error") | "  \(.account) \(.region): \(.errors | join("; "))") else empty end)
  elif $mode == "html" then
    {generated_utc: ($now | utc), generated_local: ($now | loc), tz_label: $cfg.tz_label, tz_offset: $cfg.tz_offset, now: $now,
     cfg: ($cfg | del(.tz_offset)), version: $tool, accounts: $D.accounts,
     regions: [ $D.regions[] | select(.status != "empty") | del(.existing) ],
     orph: [ $O[] | {a: .account_id, r: .region, t: .type, id, sid: .source_id, kind, eng: .engine, ev: .engine_version, c: .created_epoch,
                     st: .status, gb: .size_gb, usd: .est_monthly_usd, enc: .encrypted, kms: (.kms_key // ""), src: .source_status,
                     sr: (.source_region // ""), sa: (.source_account // "")} ],
     osum: ($OT + {text: osumtxt($OT)}),
     csvh: chead,
     rows: [ $R[] | . + {cells: {daily: cell(.daily), weekly: cell(.weekly), monthly: cell(.monthly), yearly: cell(.yearly)},
                         cc: {daily: ccell(.daily), weekly: ccell(.weekly), monthly: ccell(.monthly), yearly: ccell(.yearly)},
                         gsum: gsum, csv: (crow | cstr)} ],
     snaps: [ $D.resources[] | .retention as $rr | {k: "\(.account_id)|\(.region)|\(.id)",
               s: [ .snapshots[] | {fl: (if .kind == "backup" and rp_live then rmis_note(rp_class; rp_ret)
                                         elif .kind == "automated" and .created_epoch != null and .created_epoch < over_cut($rr) then "older than the \($rr // 0)d retention"
                                         else null end), kind, id, c: .created_epoch, st: .status, gb: .size_gb, x: .expires_epoch, v: (.vault // ""),
                                    cl: (if .kind == "backup" then rp_class else "" end), rd: (if .kind == "backup" then rp_ret else null end),
                                    pl: (.plan // ""), ru: (.rule // ""), bt: btype, sc: bsched} ]} ]} + (if exc_on then {exc: totals_all.exceptions} else {} end)
    | rp_shared | pack + {row_batch: $ARGS.named.row_batch}
    | if (.row_batch | type) != "number" then error("html: --argjson row_batch N is required") else . end
    | tojson | gsub("</"; "<\\/") as $json
    | "<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>RDS backup compliance - \($D | accounts_label)</title>\n<style>
body{font-family:Segoe UI,Arial,sans-serif;margin:16px;color:#222;font-size:13px;max-width:100%;box-sizing:border-box}h1{font-size:18px;margin:0 0 4px}.sub{color:#666;margin-bottom:10px}
.tabs button{padding:6px 14px;border:1px solid #bbb;background:#f4f4f4;cursor:pointer;font-size:13px}.tabs button.on{background:#1f5fa8;color:#fff;border-color:#1f5fa8}
.tab{display:none;margin-top:10px;max-width:100%;min-width:0}.tab.on{display:block}#comp,#bk{max-width:100%;min-width:0}#b-out{overflow-x:auto;max-width:100%}.cards{display:flex;gap:8px;flex-wrap:wrap;margin:8px 0}.card{border:1px solid #ddd;border-radius:6px;padding:6px 12px;min-width:90px}
.card .v{font-size:20px;font-weight:600}.card .l{color:#666;font-size:11px}.filters{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin:8px 0;max-width:100%;box-sizing:border-box}
select,input{font-size:13px;padding:3px}table{border-collapse:collapse;margin:6px 0 14px}th,td{border:1px solid #ddd;padding:3px 7px;text-align:left;white-space:nowrap}
th{background:#f0f3f7}td.OK{background:#e6f4ea}td.FAIL{background:#fde7e7}td.DUE{background:#fff6dc}td.UNKNOWN{background:#eee}td.NA{color:#999}
.s-COMPLIANT{color:#137333;font-weight:600}.s-NON-COMPLIANT{color:#b3261e;font-weight:600}.s-NOT-YET-DUE{color:#a56a00;font-weight:600}.s-UNKNOWN{color:#666;font-weight:600}
td.gaps{white-space:normal}.tw{overflow-x:auto;-webkit-overflow-scrolling:touch;max-width:100%;width:100%}
#main{table-layout:fixed;width:100%;min-width:1440px}#main th,#main td{white-space:normal;overflow-wrap:break-word;vertical-align:top;padding:5px 5px}#main .s-COMPLIANT,#main .s-NON-COMPLIANT,#main .s-NOT-YET-DUE,#main .s-UNKNOWN{white-space:nowrap}#main .s-EXC{white-space:normal;overflow-wrap:break-word}#main tr.res{cursor:pointer}#main tr.res:hover td{filter:brightness(.97)}
.car{display:inline-block;width:14px;color:#1f5fa8;font-size:11px;user-select:none}tr.open .car{transform:rotate(90deg)}tr.hl>td{background:#fff4c2!important;box-shadow:inset 0 2px 0 #e0a800,inset 0 -2px 0 #e0a800}a.bkl{font-size:11px;margin-left:4px;white-space:nowrap}.pin{background:#e8f0fb;border:1px solid #9bb8e0;border-radius:3px;padding:2px 6px;font-size:12px}.pin button{font-size:11px;padding:0 4px;margin-left:4px}.blink{margin:6px 0}.empty{background:#fff4c2;border:1px solid #e0a800;padding:8px;margin:8px 0}a:focus-visible{outline:2px solid #1f5fa8;outline-offset:1px}.miss{display:inline-block;background:#b3261e;color:#fff;border-radius:3px;font-size:10px;padding:0 4px;margin-left:3px;white-space:nowrap}
tr.det>td{background:#fafbfd;padding:6px 10px}tr.det table{margin:4px 0;table-layout:auto}tr.det td,tr.det th{white-space:normal;font-size:12px}.det .dl{margin:2px 0}.cnt-y{color:#137333}.cnt-n{color:#b3261e}
@media(max-width:700px){body{margin:8px;font-size:12px}.filters{width:100%;max-width:100%}.filters label{flex:1 1 calc(50% - 8px);min-width:0;max-width:100%;box-sizing:border-box}.filters select,.filters input{max-width:100%;box-sizing:border-box;min-width:0}#f-status,#f-show{min-width:9.5em}}.ytag{display:inline-block;background:#fff3c4;color:#7a5200;border:1px solid #f0d58c;border-radius:3px;padding:0 4px;margin:2px 0 0 4px;font-size:11px;white-space:nowrap}tr.yl td{background:#fffbe6}.card.pct .v{color:#1f5fa8}#f-q,#b-q{min-width:220px}.warn{background:#fff6dc;color:#7a5200;padding:1px 4px;border-radius:3px;margin-top:2px}.kv th{width:230px}.osum{background:#fff6dc;border:1px solid #f0d58c;border-radius:4px;padding:5px 9px;margin:6px 0}tr.orph td{background:#fff3f0}td.src-ORPHANED{color:#b3261e;font-weight:600}td.src-SHARED{color:#1f5fa8}h2{font-size:15px;margin:14px 0 4px}.muted{color:#777}
.pitr{display:inline-block;background:#e8f0fb;color:#1f5fa8;border:1px solid #9bb8e0;border-radius:3px;padding:0 4px;font-size:11px}.card.cl{cursor:pointer}.card.on{border-color:#1f5fa8;box-shadow:0 0 0 2px #9bb8e0}
.ti{cursor:help;color:#1f5fa8;position:relative}.ti.open::after{content:attr(title);position:absolute;left:0;top:16px;background:#333;color:#fff;padding:4px 6px;border-radius:3px;font-size:11px;white-space:pre;z-index:5;font-weight:normal}
ul.hdr{margin:2px 0 8px;padding-left:18px;color:#444;font-size:12px}ul.hdr li{margin:1px 0}.filters{flex-wrap:wrap}.cp{position:fixed;top:60px;right:16px;background:#fff;border:1px solid #999;border-radius:4px;z-index:9;box-shadow:0 2px 8px rgba(0,0,0,.2)}.cph{position:sticky;top:0;background:#f4f6f9;border-bottom:1px solid #ccc;padding:6px 8px}.cph button{margin-right:4px}.cpl{max-height:55vh;overflow:auto;padding:6px 8px}a.osum-n{color:#b3261e;font-weight:600}.rsel{position:relative}#b-rq{min-width:260px}.rl{position:absolute;left:0;top:100%;z-index:8;background:#fff;border:1px solid #999;list-style:none;margin:0;padding:0;max-height:300px;overflow:auto;min-width:340px;box-shadow:0 2px 6px rgba(0,0,0,.2)}.rl li{padding:3px 6px;cursor:pointer;white-space:nowrap}.rl li.on,.rl li:hover{background:#e8f0fb}.cpl label{display:block;white-space:nowrap}
</style></head><body>
<h1 title=\"\($D | accounts_label | @html)\">RDS backup compliance · \($D | [.accounts[].account] | unique | length) account\(if ($D | [.accounts[].account] | unique | length) == 1 then "" else "s" end)</h1>
\(hdrhtml($R))
<div class=\"tabs\"><button data-t=\"comp\" class=\"on\">Compliance</button><button data-t=\"bk\">Backups</button></div>
<div id=\"comp\" class=\"tab on\"></div><div id=\"bk\" class=\"tab\"></div>
<script id=\"data\" type=\"application/json\">\($json)</script>
<script>\($page)</script></body></html>"
  else error("unknown mode \($mode)") end
