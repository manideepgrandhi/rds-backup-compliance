# Alert e-mail body (text or HTML). Input is the `render json` document.
# The "What to do" box at the top is always shown (see td_lines).
# Args: $mode (text|html), $host, $tool (e.g. "rds_backup_compliance_report.sh v1.7.2"),
#       $when (timestamp for the footer).
# Named constants below are typography only (same colours as the HTML report); every
# setting still comes from the conf / CLI, not from this file.
def lab:
  if ((.account_name // "") != "") then "\(.account_name) (\(.account_id))"
  elif ((.name // "") != "") then "\(.name) (\(.account // .account_id))"
  else (.account_id // .account // "") end;
def dash: if . == null or . == "" then "—" else . end;
def rpad($w): tostring + (" " * ([0, $w - (tostring | length)] | max));
def nc_rows: [.rows[]? | select(.status == "NON-COMPLIANT")];
def un_rows: [.rows[]? | select(.status == "UNKNOWN")];
def re_rows: [.regions[]? | select(.status == "error")];
def as_fail($kind):
  if $kind == "region" then
    {account: (if ((.account_name // "") != "") then "\(.account_name) (\(.account))"
               elif ((.name // "") != "") then "\(.name) (\(.account))"
               else (.account // "") end),
     server: "—", region: (.region // ""), engine: "—",
     missing: ((.errors // []) | join("; "))}
  else
    {account: lab, server: (.identifier // ""), region: (.region // ""),
     engine: (.engine // ""),
     missing: ((.gaps // "") + (if .exception == "partial" then "; exception covers \(.exception_covers) (until \(.exception_expires)): \(.exception_reason)" else "" end))}
  end;
# ---- "What to do" box (always shown, no counts, no new setting) ----
# Four fixed instruction lines, the same on every run whatever the server statuses.
def td_lines:
  "Due: The latest weekly or monthly backup failed or hasn't run yet, and its backup window is still open. Fix the issue and take an on-demand AWS Backup by Tuesday 5:30 AM IST so it is counted. To see these servers, open the HTML report and choose Due in the Issue filter.",
  "NON-COMPLIANT: fix the cause shown in Gaps before the next scheduled backup; missed slots can't be filled.",
  "Daily missed: fix the cause (stopped instance, retention, backup window) before tonight's backup window; automated backups can't be run manually.",
  "Manual RDS snapshots don't count; use on-demand AWS Backup only.";
def text_todo:
  ("What to do:", (td_lines | "  " + .), "");
def html_todo:
  "<tr><td style=\"padding:16px 20px 0;\">\n"
  + "<div style=\"background:#f8fafc;border:1px solid #d0d5dd;border-left:4px solid #1f5fa8;border-radius:4px;padding:10px 14px;font-size:13px;line-height:1.5;\">\n"
  + "<div style=\"font-weight:700;margin-bottom:4px;\">What to do</div>\n"
  + "<ul style=\"margin:0;padding-left:18px;\">\n"
  + ([td_lines] | map("<li style=\"margin:0 0 3px;\">\(. | @html)</li>") | join("\n"))
  + "\n</ul>\n</div>\n</td></tr>\n";
def acct_list:
  ([.accounts[]? | if (.name // "") != "" then "\(.name) (\(.account))" else .account end] | join(", "));
def status_word:
  if .totals.non_compliant > 0 then "NON-COMPLIANT"
  elif ((un_rows | length) + (re_rows | length)) > 0 then "ERRORS"
  else "COMPLIANT" end;
# typography (matches the HTML report; not conf settings)
def col_red: "#b3261e";
def col_green: "#137333";
def col_amber: "#b54708";
def footer:
  "\($tool)"
  + (if $host != "" then " · \($host)" else "" end)
  + (if $when != "" then " · \($when)" else "" end);
# Due lists and exceptions: a latest weekly / monthly slot that is DUE is left out of the Due lists (tile, breakdown,
# DUE SERVERS table, due-only banner) ONLY when the server has an active exception (yes) covering all backups
# (scope all, or legacy backup / patch,backup). Exceptions are meant for older gaps, so a server with an active
# typed exception (daily / weekly / monthly / yearly or a combo, yes or partial) still shows its current DUE, marked
# with an "exception" tag. Expired exceptions change nothing. The Latest weekly / monthly cells stay as evaluated.
def covers_all: if .exception_covers != null then .exception_covers == "all backups"
  elif .exception_types == null then true
  else ((.exception_types | unique | sort) == ["daily","monthly","weekly","yearly"]) end;
def due_exempt: (.exception // "no") == "yes" and covers_all;
def due_typed_exc: ((.exception // "no") | IN("yes", "partial")) and (covers_all | not);
def due_w_open: ((.latest_weekly.st // "") == "DUE") and (due_exempt | not);
def due_m_open: ((.latest_monthly.st // "") == "DUE") and (due_exempt | not);
# Due tile: servers whose latest weekly or latest monthly slot is still open with no backup yet (DUE).
# A server due for both is counted once; the breakdown counts weekly and monthly separately.
def due_w: [.rows[]? | select(due_w_open)] | length;
def due_m: [.rows[]? | select(due_m_open)] | length;
def due_n: [.rows[]? | select(due_w_open or due_m_open)] | length;
def due_break: "weekly \(due_w), monthly \(due_m)";
# due servers that have an active typed exception (shown as "incl. N exception" under the Due tile)
def due_exc_n: [.rows[]? | select((due_w_open or due_m_open) and due_typed_exc)] | length;
def due_only:
  status_word == "COMPLIANT" and due_n > 0;
def banner_word:
  if due_only then "DUE" else status_word end;
def banner_bg:
  if status_word == "NON-COMPLIANT" then col_red
  elif status_word == "ERRORS" then col_amber
  elif due_only then col_amber
  else col_green end;
def counts_text:
  "Resources: \(.totals.resources)\n"
  + "Compliant: \(.totals.compliant)\n"
  + "Non-compliant: \(.totals.non_compliant)\n"
  + "Not yet due: \(.totals.not_yet_due)\n"
  + "Due: \(due_n) (\(due_break))\(if due_exc_n > 0 then " (incl. \(due_exc_n) exception)" else "" end)\n"
  + "Unknown: \(.totals.unknown)\n"
  + "Compliance: \(.totals.compliance.pct // 0)% (\(.totals.compliance.compliant) of \(.totals.compliance.of); not yet due not counted)"
  + (if (.totals.exceptions.applied // 0) > 0 then ", incl. \(.totals.exceptions.applied) exception(s)" else "" end);
def text_table($title; $rows):
  if ($rows | length) == 0 then empty else
    ($rows | length) as $n
    | ["Account", "Server", "Region", "Engine", "What's missing"] as $h
    | ($rows | map([.account, .server, .region, .engine, .missing])) as $d
    | [0,1,2,3,4] as $ix
    | ($ix | map( . as $i | ([$h[$i]] + [$d[][$i]] | map(length) | max) )) as $w
    | ($title + " (\($n)):",
       "",
       ($ix | map(. as $i | $h[$i] | rpad($w[$i])) | join("  ")),
       ($ix | map(. as $i | "-" * $w[$i]) | join("  ")),
       ($d[] | . as $r | ($ix | map(. as $i | $r[$i] | rpad($w[$i])) | join("  "))),
       "")
  end;
def exc_on: .totals.exceptions != null;
# One line: account, server, expiry, actual status, flag (if any), reason.
# Expired entries keep the text-report wording "EXPIRED (evaluated normally)".
def exc_items: [.rows[]? | select((.exception // "no") != "no")];
def exc_flag:
  if .exception == "expired" then ", EXPIRED (evaluated normally)"
  elif (.exception_flag // "") != "" then " [\(.exception_flag)]"
  else "" end;
def exc_cov: if .exception_covers then "covers \(.exception_covers)\(if (.exception_start_date // "") != "" then " (before \(.exception_start_date))" else "" end), " else "" end;
# exc_notx: NOT EXCUSED text of a partial exception. With a start_date, when every failing backup type is covered by the
# exception, the failure is a covered backup missed on or after start_date; otherwise a failing type is not covered.
def exc_bad_types: . as $r | ["daily","weekly","monthly","yearly"] | map(select((($r[.] // {}).st // "") == "FAIL"));
def exc_notx: . as $xr | if (.exception_start_date // "") != "" and ((exc_bad_types | length) == 0 or ([exc_bad_types[] | . as $t | ($xr.exception_types // []) | index($t)] | all(. != null)))
  then "NOT EXCUSED (missed backup after \(.exception_start_date))" else "NOT EXCUSED (failing backup not covered)" end;
def exc_part: if .exception == "partial" then ", \(exc_notx)" else "" end;
def exc_line:
  "\(lab) \(.identifier) until \(.exception_expires), \(exc_cov)actual \(.actual_status)\(exc_part)\(exc_flag): \(.exception_reason)";
def exc_counts_line:
  .totals.exceptions as $e
  | "\($e.applied) applied (counted as compliant)"
    + (if ($e.attention // 0) > 0 then "; expiring soon or no longer needed: \($e.attention)" else "" end)
    + (if ($e.expired // 0) > 0 then "; expired: \($e.expired)" else "" end);
def exc_unmatched:
  [(.totals.exceptions.unmatched // [])[] | "line \(.line): \(.account) \(.identifier) matched no server"];
def text_exc:
  if exc_on | not then empty else
    (exc_items | length) as $n
    | ("Exception servers (\($n)):",
       exc_counts_line,
       (exc_items[] | "  " + exc_line),
       (exc_unmatched[] | "  " + .),
       "")
  end;
# HTML exception line: account label and server in bold purple, the flag as a badge, the rest in normal dark text.
# Amber badge for "expiring soon" / "no longer needed"; solid red badge for an expired exception.
def exc_badge($bg; $fg; $bd; $t):
  "<span style=\"display:inline-block;padding:0 6px;border-radius:3px;font-size:11px;font-weight:700;white-space:nowrap;background:\($bg);color:\($fg);border:1px solid \($bd);\">\($t | @html)</span>";
def html_exc_flag:
  if .exception == "expired" then ", " + exc_badge("#b3261e"; "#ffffff"; "#b3261e"; "EXPIRED (evaluated normally)")
  elif (.exception_flag // "") != "" then " " + exc_badge("#fff3c4"; "#7a5200"; "#f0d58c"; "[\(.exception_flag)]")
  else "" end;
def html_exc_line:
  "<b style=\"color:#5b2d91;\">\("\(lab) \(.identifier)" | @html)</b> until \(.exception_expires), \(exc_cov | @html)actual \(.actual_status | @html)\(if .exception == "partial" then ", " + exc_badge("#fdecea"; "#b3261e"; "#f5c2bd"; exc_notx) else "" end)\(html_exc_flag): \(.exception_reason | @html)";
def html_exc:
  if exc_on | not then "" else
    exc_items as $xs
    | exc_unmatched as $u
    | "<tr><td style=\"padding:8px 20px 16px;\">\n"
    + "<div style=\"background:#f5f0ff;border:1px solid #d9c8f5;border-left:4px solid #6b3fa0;border-radius:4px;padding:10px 14px;font-size:14px;line-height:1.5;color:#1d2939;\">\n"
    + "<div style=\"font-weight:700;margin-bottom:4px;color:#5b2d91;\">Exception servers (\($xs | length))</div>\n"
    + "<div style=\"font-size:12px;color:#667085;margin-bottom:8px;\">\(exc_counts_line | @html)</div>\n"
    + (if ($xs | length) == 0 and ($u | length) == 0 then
         "<div>No exception servers in this report.</div>\n"
       else
         ($xs | map("<div style=\"margin:0 0 4px;\">\(html_exc_line)</div>") | join("\n"))
         + (if ($u | length) > 0 then
             "\n" + ($u | map("<div style=\"font-size:12px;color:#667085;margin:4px 0 0;\">\(. | @html)</div>") | join("\n"))
           else "" end)
         + "\n"
       end)
    + "</div>\n</td></tr>\n"
  end;
def text_body:
  banner_word as $st
  | (text_todo,
     "RDS backup compliance: \($st)",
     "\(.totals.non_compliant) non-compliant of \(.totals.resources) servers, \(.totals.compliance.pct // 0)% compliant\(if due_only then ", \(due_n) due" else "" end)",
     "",
     "Accounts: \(acct_list)",
     counts_text,
     "",
     text_exc,
     (if (nc_rows | length) == 0 and (un_rows | length) == 0 and (re_rows | length) == 0 then
        "No NON-COMPLIANT servers."
      else empty end),
     (text_table("NON-COMPLIANT servers"; [nc_rows[] | as_fail("row")])),
     (text_table("UNKNOWN (an AWS call failed)"; [un_rows[] | as_fail("row")])),
     (text_table("Region errors"; [re_rows[] | as_fail("region")])),
     "",
     footer);

# ---- DUE SERVERS table (HTML only): servers whose latest weekly or latest monthly slot is DUE (window still open, no
# backup yet). One row per due slot. Deadline = when that slot's tolerance window closes: UTC midnight at the start of
# (scheduled day + 1 + tolerance-days), shown in the second time zone ($tz_offset, from the conf tz).
# The table is left out when no server is due.
def p2: if . < 10 then "0\(.)" else "\(.)" end;
def MON_S: ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
def DOW_S: ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"];
# SECONDS_PER_DAY: unit fact. tz_off: the second time zone's offset in seconds, passed by the script as $tz_offset;
# when the e-mail body is built straight from a json report (no $tz_offset), it is read back from the report's own
# generated_utc / generated_local stamps.
def SECONDS_PER_DAY: 86400;
def tz_stamp($s): ($s | sub(" [A-Z0-9+:-]+$"; "") | sub(" "; "T") | strptime("%Y-%m-%dT%H:%M") | mktime);
def tz_off:
  if ($ARGS.named | has("tz_offset")) then $ARGS.named.tz_offset
  else tz_stamp(.generated_local) - tz_stamp(.generated_utc) end;
def deadline($exp_d):
  ((($exp_d + 1 + .thresholds.tolerance_days) * SECONDS_PER_DAY) + tz_off) as $t
  | ($t | gmtime) as $g
  | "\(DOW_S[$g[6]]) \($g[2] | p2) \(MON_S[$g[1]]) \($g[0]) \($g[3] | p2):\($g[4] | p2) \(.thresholds.tz_label)";
def due_rows:
  . as $doc
  | [ .rows[]?
      | . as $r
      | (if ($r | due_w_open) then {kind: "Weekly", d: $r.latest_weekly.exp_d} else empty end),
        (if ($r | due_m_open) then {kind: "Monthly", d: $r.latest_monthly.exp_d} else empty end)
      | . as $s
      | {account: ($r | lab), server: ($r.identifier // ""), region: ($r.region // ""), engine: ($r.engine // ""),
         due: "\($s.kind) (\(($s.d * SECONDS_PER_DAY | gmtime) as $g | "\(DOW_S[$g[6]]) \($g[2] | p2) \(MON_S[$g[1]])"))",
         deadline: ($doc | deadline($s.d)),
         exc: ($r | due_typed_exc),
         ord: $s.d} ]
  | sort_by(.ord, .account, .server);
def due_th($s):
  "<th align=\"left\" style=\"border:1px solid #f0d58c;background:#fff3c4;padding:8px 10px;font-size:11px;text-transform:uppercase;letter-spacing:.03em;color:\(col_amber);\">\($s | @html)</th>";
def due_td($s; $extra):
  "<td style=\"border:1px solid #f0d58c;padding:8px 10px;font-size:13px;line-height:1.4;vertical-align:top;\($extra)\">\($s | dash | @html)</td>";
def html_due_table:
  due_rows as $rows
  | if ($rows | length) == 0 then "" else
    "<tr><td style=\"padding:8px 20px 4px;font-size:14px;font-weight:700;color:\(col_amber);\">DUE SERVERS (\(due_n))</td></tr>\n"
    + "<tr><td style=\"padding:0 20px 16px;\">\n"
    + "<table width=\"100%\" cellspacing=\"0\" cellpadding=\"0\" style=\"border-collapse:collapse;width:100%;\">\n"
    + "<thead><tr>" + due_th("Account") + due_th("Server") + due_th("Region") + due_th("Engine") + due_th("Due backup") + due_th("Deadline (\(.thresholds.tz_label))") + "</tr></thead>\n"
    + "<tbody>\n"
    + ($rows | map(
        "<tr>"
        + due_td(.account; "")
        + due_td(.server; "font-weight:600;")
        + due_td(.region; "white-space:nowrap;")
        + due_td(.engine; "white-space:nowrap;")
        + (if .exc then
             "<td style=\"border:1px solid #f0d58c;padding:8px 10px;font-size:13px;line-height:1.4;vertical-align:top;white-space:nowrap;\">\(.due | dash | @html)<br><span style=\"display:inline-block;margin-top:3px;padding:0 6px;border-radius:3px;font-size:11px;font-weight:700;white-space:nowrap;background:#f5f0ff;color:#5b2d91;border:1px solid #d9c8f5;\">exception</span></td>"
           else due_td(.due; "white-space:nowrap;") end)
        + due_td(.deadline; "white-space:nowrap;")
        + "</tr>"
      ) | join("\n"))
    + "\n</tbody></table>\n</td></tr>\n"
  end;
def th($s):
  "<th align=\"left\" style=\"border:1px solid #d0d5dd;background:#f2f4f7;padding:8px 10px;font-size:11px;text-transform:uppercase;letter-spacing:.03em;color:#475467;\">\($s | @html)</th>";
def td($s; $extra):
  "<td style=\"border:1px solid #d0d5dd;padding:8px 10px;font-size:13px;line-height:1.4;vertical-align:top;\($extra)\">\($s | dash | @html)</td>";
def html_table($title; $rows):
  if ($rows | length) == 0 then "" else
    "<tr><td style=\"padding:8px 20px 4px;font-size:14px;font-weight:700;\">\($title | @html) (\($rows | length))</td></tr>\n"
    + "<tr><td style=\"padding:0 20px 16px;\">\n"
    + "<table width=\"100%\" cellspacing=\"0\" cellpadding=\"0\" style=\"border-collapse:collapse;width:100%;\">\n"
    + "<thead><tr>" + th("Account") + th("Server") + th("Region") + th("Engine") + th("What's missing") + "</tr></thead>\n"
    + "<tbody>\n"
    + ($rows | map(
        "<tr>"
        + td(.account; "")
        + td(.server; "font-weight:600;")
        + td(.region; "white-space:nowrap;")
        + td(.engine; "white-space:nowrap;")
        + td(.missing; "")
        + "</tr>"
      ) | join("\n"))
    + "\n</tbody></table>\n</td></tr>\n"
  end;
def html_body:
  status_word as $st
  | (banner_bg) as $bg
  | ("<!DOCTYPE html>\n<html lang=\"en\"><head>\n"
     + "<meta charset=\"utf-8\">\n"
     + "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
     + "<title>RDS backup compliance: \(banner_word | @html)</title>\n"
     + "</head>\n"
     + "<body style=\"margin:0;padding:0;background:#f2f4f7;font-family:Arial,Helvetica,sans-serif;color:#1d2939;\">\n"
     + "<table role=\"presentation\" width=\"100%\" cellspacing=\"0\" cellpadding=\"0\" style=\"background:#f2f4f7;padding:0;\">\n"
     + "<tr><td align=\"center\">\n"
     + "<table role=\"presentation\" width=\"680\" cellspacing=\"0\" cellpadding=\"0\" style=\"width:680px;max-width:680px;background:#ffffff;border:1px solid #d0d5dd;\">\n"
     + html_todo
     + "<tr><td style=\"padding:16px 20px;background:\($bg);color:#ffffff;\">\n"
     + "<div style=\"font-size:11px;letter-spacing:.04em;text-transform:uppercase;opacity:.9;\">RDS backup compliance</div>\n"
     + "<div style=\"font-size:20px;font-weight:700;margin-top:4px;\">\(banner_word | @html)</div>\n"
     + "<div style=\"font-size:13px;margin-top:4px;\">\(.totals.non_compliant) non-compliant of \(.totals.resources) servers · \(.totals.compliance.pct // 0)% compliant\(if due_only then " · \(due_n) due" else "" end)</div>\n"
     + "</td></tr>\n"
     + "<tr><td style=\"padding:16px 20px 8px;font-size:14px;line-height:1.5;\">\n"
     + "<div style=\"margin-bottom:10px;\"><b>Accounts:</b> \(acct_list | @html)</div>\n"
     + "<table role=\"presentation\" cellspacing=\"0\" cellpadding=\"0\" style=\"border-collapse:collapse;\">\n"
     + "<tr>\n"
     + "<td style=\"padding:8px 14px 8px 0;vertical-align:top;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Resources</div><div style=\"font-size:18px;font-weight:700;\">\(.totals.resources)</div></td>\n"
     + "<td style=\"padding:8px 14px;vertical-align:top;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Compliant</div><div style=\"font-size:18px;font-weight:700;color:\(col_green);\">\(.totals.compliant)</div></td>\n"
     + "<td style=\"padding:8px 14px;vertical-align:top;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Non-compliant</div><div style=\"font-size:18px;font-weight:700;color:\(col_red);\">\(.totals.non_compliant)</div></td>\n"
     + "<td style=\"padding:8px 14px;vertical-align:top;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Not yet due</div><div style=\"font-size:18px;font-weight:700;\">\(.totals.not_yet_due)</div></td>\n"
     + "<td style=\"padding:8px 14px;vertical-align:top;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Due</div><div style=\"font-size:18px;font-weight:700;\">\(due_n)</div><div style=\"font-size:11px;color:#667085;white-space:nowrap;\">\(due_break)</div>\(if due_exc_n > 0 then "<div style=\"font-size:11px;color:#5b2d91;white-space:nowrap;\">incl. \(due_exc_n) exception</div>" else "" end)</td>\n"
     + "<td style=\"padding:8px 14px;vertical-align:top;\"><div style=\"font-size:11px;color:#667085;\">Unknown</div><div style=\"font-size:18px;font-weight:700;\">\(.totals.unknown)</div></td>\n"
     + "</tr></table>\n"
     + "<div style=\"font-size:12px;color:#667085;margin-top:8px;\">Compliance is \(.totals.compliance.pct // 0)% (\(.totals.compliance.compliant) of \(.totals.compliance.of)). Servers that are not yet due are not counted in the percentage."
     + (if (.totals.exceptions.applied // 0) > 0 then " Includes \(.totals.exceptions.applied) exception(s)." else "" end)
     + "</div>\n"
     + "</td></tr>\n"
     + html_exc
     + html_due_table
     + (if (nc_rows | length) == 0 and (un_rows | length) == 0 and (re_rows | length) == 0 then
         "<tr><td style=\"padding:8px 20px 16px;font-size:14px;\">No NON-COMPLIANT servers.</td></tr>\n"
       else
         html_table("NON-COMPLIANT servers"; [nc_rows[] | as_fail("row")])
         + html_table("UNKNOWN (an AWS call failed)"; [un_rows[] | as_fail("row")])
         + html_table("Region errors"; [re_rows[] | as_fail("region")])
       end)
     + "<tr><td style=\"padding:12px 20px;border-top:1px solid #e4e7ec;font-size:11px;color:#667085;\">\(footer | @html)</td></tr>\n"
     + "</table>\n</td></tr></table>\n</body></html>\n");

if $mode == "html" then html_body else text_body end
