#!/usr/bin/env python3
"""Validate a captured sendmail message for the alert e-mail tests."""
from __future__ import annotations

import argparse
import sys
from email import policy
from email.parser import BytesParser
from pathlib import Path


def load(path: Path):
    return BytesParser(policy=policy.default).parsebytes(path.read_bytes())


def part_text(p) -> str:
    body = p.get_content()
    return body if isinstance(body, str) else body.decode("utf-8", "replace")


def check_mixed(msg_path: Path, reports_dir: Path | None, expect_status: str, expect_nc: int) -> None:
    msg = load(msg_path)
    if msg.get_content_type() != "multipart/mixed":
        raise SystemExit(f"expected multipart/mixed, got {msg.get_content_type()}")
    parts = list(msg.iter_parts())
    if len(parts) != 3:
        raise SystemExit(f"expected 3 mixed parts, got {[p.get_content_type() for p in parts]}")
    alt, hatt, catt = parts
    if alt.get_content_type() != "multipart/alternative":
        raise SystemExit(f"expected alternative, got {alt.get_content_type()}")
    bodies = list(alt.iter_parts())
    types = [b.get_content_type() for b in bodies]
    if types != ["text/plain", "text/html"]:
        raise SystemExit(f"expected text then html, got {types}")
    text, html = part_text(bodies[0]), part_text(bodies[1])
    if text.startswith("What to do:\n"):   # the "What to do" box is always at the top
        text = text.split("\n\n", 1)[1] if "\n\n" in text else text
    if not text.startswith(f"RDS backup compliance: {expect_status}"):
        raise SystemExit(f"text start: {text.splitlines()[:1]}")
    if "RDS backup compliance report from" in text:
        raise SystemExit("hostname lead line still present in the text body")
    if expect_nc > 0:
        if f"NON-COMPLIANT servers ({expect_nc}):" not in text:
            raise SystemExit("missing NON-COMPLIANT table in text")
        if "background:#b3261e" not in html or "<table" not in html or ("What's missing" not in html and "What&apos;s missing" not in html):
            raise SystemExit("HTML body missing red banner or failures table")
        if "No NON-COMPLIANT servers." in html:
            raise SystemExit("unexpected empty-failures sentence")
    else:
        if "background:#137333" not in html:
            raise SystemExit("HTML body missing green banner")
        if "No NON-COMPLIANT servers." not in html and "No NON-COMPLIANT servers." not in text:
            raise SystemExit("missing 'No NON-COMPLIANT servers.'")
        if "NON-COMPLIANT servers (" in html or "NON-COMPLIANT servers (" in text:
            raise SystemExit("failures table present on a compliant run")
    import re
    short = re.compile(r"^[A-Za-z0-9._-]+_[0-9]{4}-[0-9]{2}-[0-9]{2}\.(html|csv)$")
    hf, cf = hatt.get_filename() or "", catt.get_filename() or ""
    if hatt.get_content_type() != "text/html" or not short.fullmatch(hf) or not hf.endswith(".html"):
        raise SystemExit(f"bad html attachment {hatt.get_content_type()} {hf}")
    if catt.get_content_type() != "text/csv" or not short.fullmatch(cf) or not cf.endswith(".csv"):
        raise SystemExit(f"bad csv attachment {catt.get_content_type()} {cf}")
    for body in (text, html):
        if "is attached" in body.lower() or "Attachment (sendmail" in body:
            raise SystemExit("attachment list still present in the e-mail body")
        if "Report files" in body:
            raise SystemExit("Report files section still present in the e-mail body")
    if reports_dir is not None:
        html_file = next(reports_dir.glob("*.html"))
        csv_file = next(
            p
            for p in reports_dir.glob("*.csv")
            if not any(s in p.name for s in ("_backups", "_orphaned", "_manual_older"))
        )
        if hatt.get_payload(decode=True) != html_file.read_bytes():
            raise SystemExit("HTML attachment does not match the written report")
        if catt.get_payload(decode=True) != csv_file.read_bytes():
            raise SystemExit("CSV attachment does not match the written compliance CSV")
    print("mime ok")


def check_escape(jq_file: Path) -> None:
    import json
    import subprocess

    doc = {
        "totals": {
            "resources": 1,
            "compliant": 1,
            "non_compliant": 1,
            "not_yet_due": 0,
            "unknown": 0,
            "compliance": {"pct": 50, "compliant": 1, "of": 2},
            "exceptions": {"applied": 1, "attention": 0, "expired": 0, "unmatched": [{"line": 4, "account": "111111111111", "identifier": "<gone>"}]},
        },
        "accounts": [{"account": "111111111111", "name": "prod-payments"}],
        "regions": [],
        "rows": [
            {
                "status": "NON-COMPLIANT",
                "account_id": "111111111111",
                "account_name": "prod-payments",
                "region": "us-east-1",
                "identifier": "<img src=x onerror=alert(1)>",
                "engine": "postgres",
                "gaps": "weekly 0/1 missing <Sat>",
            },
            {
                "status": "COMPLIANT",
                "actual_status": "NON-COMPLIANT",
                "exception": "yes",
                "exception_expires": "2026-12-31",
                "exception_flag": "",
                "exception_reason": "freeze <b>q1</b>",
                "account_id": "111111111111",
                "account_name": "prod-payments",
                "region": "us-east-1",
                "identifier": "legacy-mysql",
                "engine": "mysql",
                "gaps": "",
            },
        ],
    }
    html = subprocess.check_output(
        [
            "jq",
            "-r",
            "-f",
            str(jq_file),
            "--arg",
            "mode",
            "html",
            "--arg",
            "host",
            "jumpbox-01",
            "--arg",
            "tool",
            "rds_backup_compliance_report.sh v1.7.2",
            "--arg",
            "when",
            "now",
        ],
        input=json.dumps(doc),
        text=True,
    )
    if "<img" in html or "<b>q1</b>" in html or "<gone>" in html:
        raise SystemExit("raw HTML leaked into the e-mail body")
    if "&lt;img src=x onerror=alert(1)&gt;" not in html or "&lt;Sat&gt;" not in html:
        raise SystemExit("expected escaped identifier / gaps not found")
    if "freeze &lt;b&gt;q1&lt;/b&gt;" not in html or "line 4: 111111111111 &lt;gone&gt; matched no server" not in html:
        raise SystemExit("expected escaped exception reason / unmatched identifier not found")
    print("escape ok")

def check_b64(msg_path: Path) -> None:
    """The HTML body part is base64 (lines <= 76 chars) and decodes to HTML without a split '< /tr>'."""
    msg = load(msg_path)
    html = [p for p in msg.walk() if p.get_content_type() == "text/html" and not p.get_filename()]
    if len(html) != 1:
        raise SystemExit(f"expected one HTML body part, got {len(html)}")
    h = html[0]
    if (h.get("Content-Transfer-Encoding") or "").lower() != "base64":
        raise SystemExit(f"HTML part encoding is {h.get('Content-Transfer-Encoding')}, expected base64")
    payload = h.get_payload()
    lines = [l for l in payload.splitlines() if l.strip()]
    too_long = [l for l in lines if len(l) > 76]
    if too_long:
        raise SystemExit(f"base64 line longer than 76 chars: {len(too_long)}")
    body = h.get_payload(decode=True).decode("utf-8")
    if "< /tr>" in body or "</html>" not in body or "<table" not in body:
        raise SystemExit("decoded HTML body is not valid HTML")
    print(f"b64 ok ({len(lines)} lines, max {max(len(l) for l in lines)} chars, longest decoded line {max(len(l) for l in body.splitlines())})")


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    m = sub.add_parser("mixed")
    m.add_argument("message")
    m.add_argument("reports", nargs="?")
    m.add_argument("--status", default="NON-COMPLIANT")
    m.add_argument("--nc", type=int, default=3)
    e = sub.add_parser("escape")
    e.add_argument("jqfile")
    b = sub.add_parser("b64")
    b.add_argument("message")
    pt = sub.add_parser("part")
    pt.add_argument("message")
    pt.add_argument("kind", choices=["text", "html"])
    args = ap.parse_args()
    if args.cmd == "b64":
        check_b64(Path(args.message))
        return 0
    if args.cmd == "part":
        msg = load(Path(args.message))
        want = "text/plain" if args.kind == "text" else "text/html"
        for p in msg.walk():
            if p.get_content_type() == want:
                sys.stdout.write(part_text(p))
                return 0
        raise SystemExit(f"no {want} part")
        return 0
    if args.cmd == "mixed":
        check_mixed(
            Path(args.message),
            Path(args.reports) if args.reports else None,
            args.status,
            args.nc,
        )
    else:
        check_escape(Path(args.jqfile))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
