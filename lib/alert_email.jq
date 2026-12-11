# Alert e-mail body (text or HTML). Input is the `render json` document.
# Args: $mode (text|html), $host, $tool (e.g. "rds_backup_compliance_report.sh v1.7.2"),
#       $when (timestamp for the footer).
# Optional named arg (read as $ARGS.named, so it may be left out): latest_due (true|false, the email-latest-due setting).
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
     engine: (.engine // ""), missing: (.gaps // "")}
  end;
# email-latest-due: servers whose latest weekly / monthly slot is DUE because its window is still open with no point yet.
# Left out: DUE only because the server is too new (slot day on or before its creation day), N/A and UNKNOWN (their state is
# not DUE), applied exceptions, and a check that is switched off (weekly 0 / monthly 0). Status and totals are never touched.
def latest_due: ($ARGS.named.latest_due // false);
def SECONDS_PER_DAY: 86400;
def DAYS_PER_WEEK: 7;
def EPOCH_WEEKDAY: 4;   # epoch day 0 (1 Jan 1970) was a Thursday; 0 = Sunday
def due_day:
  (. * SECONDS_PER_DAY | gmtime) as $g
  | "\(["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][(. + EPOCH_WEEKDAY) % DAYS_PER_WEEK]) \($g[2] | if . < 10 then "0\(.)" else "\(.)" end) \(["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][$g[1]])";
def due_rows($key; $check):
  if (latest_due | not) or ((.thresholds[$check] // null) == 0) then [] else
    [.rows[]? | select((.exception // "no") != "yes" and .[$key].st == "DUE" and .[$key].exp_d != null
                       and (.created_epoch == null or .[$key].exp_d > ((.created_epoch / SECONDS_PER_DAY) | floor)))
              | as_fail("row") + {missing: (.[$key].exp_d | due_day)}]
  end;
def weekly_due_rows: due_rows("latest_weekly"; "weekly");
def monthly_due_rows: due_rows("latest_monthly"; "monthly");
def due_head($what; $rows): "\($what) backup not found yet (DUE): \($rows | length) server\(if ($rows | length) == 1 then "" else "s" end)";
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
def banner_bg:
  if status_word == "NON-COMPLIANT" then col_red
  elif status_word == "ERRORS" then col_amber
  else col_green end;
def footer:
  "\($tool)"
  + (if $host != "" then " · \($host)" else "" end)
  + (if $when != "" then " · \($when)" else "" end);
def counts_text:
  "Resources: \(.totals.resources)\n"
  + "Compliant: \(.totals.compliant)\n"
  + "Non-compliant: \(.totals.non_compliant)\n"
  + "Not yet due: \(.totals.not_yet_due)\n"
  + "Unknown: \(.totals.unknown)\n"
  + "Compliance: \(.totals.compliance.pct // 0)% (\(.totals.compliance.compliant) of \(.totals.compliance.of); not yet due not counted)"
  + (if (.totals.exceptions.applied // 0) > 0 then ", incl. \(.totals.exceptions.applied) exception(s)" else "" end);
def text_table_x($head; $rows; $last):
  if ($rows | length) == 0 then empty else
    ["Account", "Server", "Region", "Engine", $last] as $h
    | ($rows | map([.account, .server, .region, .engine, .missing])) as $d
    | [0,1,2,3,4] as $ix
    | ($ix | map( . as $i | ([$h[$i]] + [$d[][$i]] | map(length) | max) )) as $w
    | ($head,
       "",
       ($ix | map(. as $i | $h[$i] | rpad($w[$i])) | join("  ")),
       ($ix | map(. as $i | "-" * $w[$i]) | join("  ")),
       ($d[] | . as $r | ($ix | map(. as $i | $r[$i] | rpad($w[$i])) | join("  "))),
       "")
  end;
def text_table($title; $rows): text_table_x("\($title) (\($rows | length)):"; $rows; "What's missing");
def text_due($what; $rows): text_table_x(due_head($what; $rows); $rows; "Expected");
def exc_on: .totals.exceptions != null;
# One line: account, server, expiry, actual status, flag (if any), reason.
# Expired entries keep the text-report wording "EXPIRED (evaluated normally)".
def exc_items: [.rows[]? | select((.exception // "no") != "no")];
def exc_flag:
  if .exception == "expired" then ", EXPIRED (evaluated normally)"
  elif (.exception_flag // "") != "" then " [\(.exception_flag)]"
  else "" end;
def exc_line:
  "\(lab) \(.identifier) until \(.exception_expires), actual \(.actual_status)\(exc_flag): \(.exception_reason)";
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
def html_exc:
  if exc_on | not then "" else
    exc_items as $xs
    | exc_unmatched as $u
    | "<tr><td style=\"padding:8px 20px 16px;font-size:14px;line-height:1.5;\">\n"
    + "<div style=\"font-weight:700;margin-bottom:4px;\">Exception servers (\($xs | length))</div>\n"
    + "<div style=\"font-size:12px;color:#667085;margin-bottom:8px;\">\(exc_counts_line | @html)</div>\n"
    + (if ($xs | length) == 0 and ($u | length) == 0 then
         "<div>No exception servers in this report.</div>\n"
       else
         ($xs | map("<div style=\"margin:0 0 4px;\">\(exc_line | @html)</div>") | join("\n"))
         + (if ($u | length) > 0 then
             "\n" + ($u | map("<div style=\"font-size:12px;color:#667085;margin:4px 0 0;\">\(. | @html)</div>") | join("\n"))
           else "" end)
         + "\n"
       end)
    + "</td></tr>\n"
  end;
def text_body:
  status_word as $st
  | ("RDS backup compliance: \($st)",
     "\(.totals.non_compliant) non-compliant of \(.totals.resources) servers, \(.totals.compliance.pct // 0)% compliant",
     "",
     "Accounts: \(acct_list)",
     counts_text,
     "",
     text_exc,
     (if (nc_rows | length) == 0 and (un_rows | length) == 0 and (re_rows | length) == 0 then
        "No NON-COMPLIANT servers.",
        (if ((weekly_due_rows | length) + (monthly_due_rows | length)) > 0 then "" else empty end)
      else empty end),
     (text_table("NON-COMPLIANT servers"; [nc_rows[] | as_fail("row")])),
     text_due("Weekly"; weekly_due_rows),
     text_due("Monthly"; monthly_due_rows),
     (text_table("UNKNOWN (an AWS call failed)"; [un_rows[] | as_fail("row")])),
     (text_table("Region errors"; [re_rows[] | as_fail("region")])),
     "",
     footer);

def th($s):
  "<th align=\"left\" style=\"border:1px solid #d0d5dd;background:#f2f4f7;padding:8px 10px;font-size:11px;text-transform:uppercase;letter-spacing:.03em;color:#475467;\">\($s | @html)</th>";
def td($s; $extra):
  "<td style=\"border:1px solid #d0d5dd;padding:8px 10px;font-size:13px;line-height:1.4;vertical-align:top;\($extra)\">\($s | dash | @html)</td>";
def html_table_x($head; $rows; $last):
  if ($rows | length) == 0 then "" else
    "<tr><td style=\"padding:8px 20px 4px;font-size:14px;font-weight:700;\">\($head | @html)</td></tr>\n"
    + "<tr><td style=\"padding:0 20px 16px;\">\n"
    + "<table width=\"100%\" cellspacing=\"0\" cellpadding=\"0\" style=\"border-collapse:collapse;width:100%;\">\n"
    + "<thead><tr>" + th("Account") + th("Server") + th("Region") + th("Engine") + th($last) + "</tr></thead>\n"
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
def html_table($title; $rows): html_table_x("\($title) (\($rows | length))"; $rows; "What's missing");
def html_due($what; $rows): html_table_x(due_head($what; $rows); $rows; "Expected");
def html_body:
  status_word as $st
  | (banner_bg) as $bg
  | ("<!DOCTYPE html>\n<html lang=\"en\"><head>\n"
     + "<meta charset=\"utf-8\">\n"
     + "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
     + "<title>RDS backup compliance: \($st | @html)</title>\n"
     + "</head>\n"
     + "<body style=\"margin:0;padding:0;background:#f2f4f7;font-family:Arial,Helvetica,sans-serif;color:#1d2939;\">\n"
     + "<table role=\"presentation\" width=\"100%\" cellspacing=\"0\" cellpadding=\"0\" style=\"background:#f2f4f7;padding:0;\">\n"
     + "<tr><td align=\"center\">\n"
     + "<table role=\"presentation\" width=\"680\" cellspacing=\"0\" cellpadding=\"0\" style=\"width:680px;max-width:680px;background:#ffffff;border:1px solid #d0d5dd;\">\n"
     + "<tr><td style=\"padding:16px 20px;background:\($bg);color:#ffffff;\">\n"
     + "<div style=\"font-size:11px;letter-spacing:.04em;text-transform:uppercase;opacity:.9;\">RDS backup compliance</div>\n"
     + "<div style=\"font-size:20px;font-weight:700;margin-top:4px;\">\($st | @html)</div>\n"
     + "<div style=\"font-size:13px;margin-top:4px;\">\(.totals.non_compliant) non-compliant of \(.totals.resources) servers · \(.totals.compliance.pct // 0)% compliant</div>\n"
     + "</td></tr>\n"
     + "<tr><td style=\"padding:16px 20px 8px;font-size:14px;line-height:1.5;\">\n"
     + "<div style=\"margin-bottom:10px;\"><b>Accounts:</b> \(acct_list | @html)</div>\n"
     + "<table role=\"presentation\" cellspacing=\"0\" cellpadding=\"0\" style=\"border-collapse:collapse;\">\n"
     + "<tr>\n"
     + "<td style=\"padding:8px 14px 8px 0;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Resources</div><div style=\"font-size:18px;font-weight:700;\">\(.totals.resources)</div></td>\n"
     + "<td style=\"padding:8px 14px;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Compliant</div><div style=\"font-size:18px;font-weight:700;color:\(col_green);\">\(.totals.compliant)</div></td>\n"
     + "<td style=\"padding:8px 14px;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Non-compliant</div><div style=\"font-size:18px;font-weight:700;color:\(col_red);\">\(.totals.non_compliant)</div></td>\n"
     + "<td style=\"padding:8px 14px;border-right:1px solid #e4e7ec;\"><div style=\"font-size:11px;color:#667085;\">Not yet due</div><div style=\"font-size:18px;font-weight:700;\">\(.totals.not_yet_due)</div></td>\n"
     + "<td style=\"padding:8px 14px;\"><div style=\"font-size:11px;color:#667085;\">Unknown</div><div style=\"font-size:18px;font-weight:700;\">\(.totals.unknown)</div></td>\n"
     + "</tr></table>\n"
     + "<div style=\"font-size:12px;color:#667085;margin-top:8px;\">Compliance is \(.totals.compliance.pct // 0)% (\(.totals.compliance.compliant) of \(.totals.compliance.of)). Servers that are not yet due are not counted in the percentage."
     + (if (.totals.exceptions.applied // 0) > 0 then " Includes \(.totals.exceptions.applied) exception(s)." else "" end)
     + "</div>\n"
     + "</td></tr>\n"
     + html_exc
     + (if (nc_rows | length) == 0 and (un_rows | length) == 0 and (re_rows | length) == 0 then
         "<tr><td style=\"padding:8px 20px 16px;font-size:14px;\">No NON-COMPLIANT servers.</td></tr>\n"
       else
         html_table("NON-COMPLIANT servers"; [nc_rows[] | as_fail("row")])
       end)
     + html_due("Weekly"; weekly_due_rows)
     + html_due("Monthly"; monthly_due_rows)
     + html_table("UNKNOWN (an AWS call failed)"; [un_rows[] | as_fail("row")])
     + html_table("Region errors"; [re_rows[] | as_fail("region")])
     + "<tr><td style=\"padding:12px 20px;border-top:1px solid #e4e7ec;font-size:11px;color:#667085;\">\(footer | @html)</td></tr>\n"
     + "</table>\n</td></tr></table>\n</body></html>\n");

if $mode == "html" then html_body else text_body end
