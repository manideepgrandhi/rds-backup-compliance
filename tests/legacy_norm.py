#!/usr/bin/env python3
"""Normalize report output so identity tests can ignore Latest weekly / Latest monthly.
Also maps the old NOT YET DUE rule (any check building up) onto the new one (nothing owed yet)."""
import csv
import io
import json
import re
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import page_data  # noqa: E402  (v1.9.0 packed HTML page data)

NOTE = re.compile(r"(?:; )?(?:last|latest) (?:weekly|monthly) missed(?: \([^)]*\))?")
COLS = ("last_weekly", "last_monthly", "latest_weekly", "latest_monthly")
TCOLS = ("LAST_WEEKLY", "LAST_MONTHLY", "LATEST_WEEKLY", "LATEST_MONTHLY")


def strip_notes(s):
    if not s:
        return s or ""
    return NOTE.sub("", s).strip(" ;")


def walk_json(x):
    if isinstance(x, dict):
        x.pop("version", None)
        x.pop("tool_version", None)
        x.pop("last_weekly", None)
        x.pop("last_monthly", None)
        x.pop("latest_weekly", None)
        x.pop("latest_monthly", None)
        x.pop("gsum", None)
        x.pop("exception_covers", None)   # added with exception backup types
        x.pop("exception_types", None)    # added with the Due / exception fix
        x.pop("exception_start_date", None)   # added with exception start_date
        if "gaps" in x:
            x["gaps"] = strip_notes(x.get("gaps") or "")
        return {k: walk_json(v) for k, v in x.items()}
    if isinstance(x, list):
        return [walk_json(i) for i in x]
    return x


def drop_csv(text):
    rows = list(csv.reader(io.StringIO(text)))
    if not rows:
        return text
    head = rows[0]
    drop = {i for i, h in enumerate(head) if h in COLS}
    gi = head.index("gaps") if "gaps" in head else None
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\n")
    for r in rows:
        if gi is not None and len(r) > gi:
            r = list(r)
            r[gi] = strip_notes(r[gi])
        w.writerow([c for i, c in enumerate(r) if i not in drop])
    return out.getvalue()


def drop_text(text):
    lines = text.splitlines(True)
    out = []
    drop = set()
    gi = None
    seen = False
    for line in lines:
        cols = line.rstrip("\n").split("\t")
        if cols and cols[0] == "ACCOUNT":
            seen = True
            drop = {j for j, c in enumerate(cols) if c in TCOLS}
            gi = cols.index("GAPS") if "GAPS" in cols else None
            cols = [c for j, c in enumerate(cols) if j not in drop]
            out.append("\t".join(cols) + ("\n" if line.endswith("\n") else ""))
            continue
        if seen and drop and len(cols) > 3:
            raw = line.rstrip("\n").split("\t")
            if gi is not None and gi < len(raw):
                raw[gi] = strip_notes(raw[gi])
            cols = [c for j, c in enumerate(raw) if j not in drop]
            out.append("\t".join(cols) + ("\n" if line.endswith("\n") else ""))
            continue
        out.append(line)
    return "".join(out)


def html_data(path):
    text = open(path, encoding="utf-8").read()
    m = re.search(r'<script id="data" type="application/json">(.*?)</script>', text, re.S)
    if not m:
        raise SystemExit("no data script in " + path)
    d = page_data.unpack(json.loads(m.group(1)))   # v1.9.0 packs the page data; older reports are plain JSON
    d.pop("version", None)
    d.pop("tool_version", None)
    drop = set()
    if "csvh" in d:
        drop = {i for i, h in enumerate(d["csvh"]) if h in COLS}
        d["csvh"] = [h for h in d["csvh"] if h not in COLS]
    for r in d.get("rows") or []:
        r.pop("gsum", None)
        r.pop("last_weekly", None)
        r.pop("last_monthly", None)
        r.pop("latest_weekly", None)
        r.pop("latest_monthly", None)
        if "gaps" in r:
            r["gaps"] = strip_notes(r.get("gaps") or "")
        if drop and isinstance(r.get("csv"), list):
            r["csv"] = [c for i, c in enumerate(r["csv"]) if i not in drop]
    return d


def load(path, fmt, versions=()):
    text = open(path, encoding="utf-8").read()
    for a, b in versions:
        text = text.replace(a, b)
    if fmt == "json":
        return walk_json(json.loads(text))
    if fmt == "csv":
        return drop_csv(text)
    if fmt == "text":
        return drop_text(text)
    if fmt == "html":
        import tempfile, os
        fd, tmp = tempfile.mkstemp(suffix=".html")
        try:
            os.write(fd, text.encode("utf-8"))
            os.close(fd)
            return html_data(tmp)
        finally:
            os.unlink(tmp)
    raise SystemExit("unknown fmt " + fmt)


# --- Due / NOT YET DUE rule change: map the OLD rule's output onto the new rule, so the identity checks with
# v1.7.0 / v1.7.2 still compare everything else. Old rule: NOT YET DUE when any check is still building up.
# New rule: NOT YET DUE only when no daily / weekly / monthly backup is owed yet (every expected count is 0).
def _num(v):
    try:
        return int(str(v).strip() or 0)
    except ValueError:
        return 0


def _pct(c, d):
    return None if d == 0 else int(c * 100 / d + 0.5)


def _fix_totals(t, rows_status):
    if not isinstance(t, dict) or "not_yet_due" not in t:
        return
    nyd = sum(1 for s in rows_status if s == "NOT YET DUE")
    comp = sum(1 for s in rows_status if s == "COMPLIANT")
    t["not_yet_due"] = nyd
    t["compliant"] = comp
    c = t.get("compliance")
    if isinstance(c, dict):
        of = t.get("resources", len(rows_status)) - nyd
        c["compliant"], c["of"], c["not_yet_due"] = comp, of, nyd
        if "pct" in c:
            c["pct"] = _pct(comp, of)


def due_rules_json(d):
    if not isinstance(d, dict) or not isinstance(d.get("rows"), list):
        return d
    for r in d["rows"]:
        if not isinstance(r, dict):
            continue
        owed = any(_num((r.get(k) or {}).get("need")) > 0 for k in ("daily", "weekly", "monthly") if isinstance(r.get(k), dict))
        for k in ("status", "actual_status"):
            if r.get(k) == "NOT YET DUE" and owed:
                r[k] = "COMPLIANT"
    allst = None
    if isinstance(d.get("all_rows"), list):
        due_rules_json({"rows": d["all_rows"]})
        allst = [r.get("status") for r in d["all_rows"]]
    if isinstance(d.get("csvh"), list) and "status" in d["csvh"]:
        ch = d["csvh"]
        si = ch.index("status")
        ai = ch.index("actual_status") if "actual_status" in ch else None
        ci = ch.index("counted_in_compliance_pct") if "counted_in_compliance_pct" in ch else None
        exp = [ch.index(k) for k in ("daily_expected", "weekly_expected", "monthly_expected") if k in ch]
        for r in d["rows"]:
            c = r.get("csv") if isinstance(r, dict) else None
            if not isinstance(c, list) or len(c) <= si:
                continue
            owed = any(_num(c[i]) > 0 for i in exp)
            changed = False
            for i in [si] + ([ai] if ai is not None else []):
                if c[i] == "NOT YET DUE" and owed:
                    c[i] = "COMPLIANT"
                    changed = True
            if changed and ci is not None and c[si] == "COMPLIANT":
                c[ci] = "yes"
    st = [r.get("status") for r in d["rows"] if isinstance(r, dict)]
    _fix_totals(d.get("totals"), allst if allst is not None else st)
    _fix_totals(d.get("all_totals"), allst if allst is not None else st)
    return d


def due_rules_csv(text):
    rows = list(csv.reader(io.StringIO(text)))
    if not rows or "status" not in rows[0]:
        return text
    h = rows[0]
    si = h.index("status")
    ai = h.index("actual_status") if "actual_status" in h else None
    ci = h.index("counted_in_compliance_pct") if "counted_in_compliance_pct" in h else None
    exp = [h.index(k) for k in ("daily_expected", "weekly_expected", "monthly_expected") if k in h]
    for r in rows[1:]:
        if len(r) <= si:
            continue
        owed = any(_num(r[i]) > 0 for i in exp if i < len(r))
        changed = False
        for i in [si] + ([ai] if ai is not None else []):
            if r[i] == "NOT YET DUE" and owed:
                r[i] = "COMPLIANT"
                changed = True
        if changed and ci is not None and r[si] == "COMPLIANT":
            r[ci] = "yes"
    out = io.StringIO()
    csv.writer(out, lineterminator="\n").writerow(h)
    csv.writer(out, lineterminator="\n").writerows(rows[1:])
    return out.getvalue()


def due_rules_text(text):
    lines = text.splitlines(True)
    st_i = None
    statuses = []
    body = []
    for line in lines:
        cols = line.rstrip("\n").split("\t")
        if cols and cols[0] == "ACCOUNT" and "STATUS" in cols:
            st_i = cols.index("STATUS")
            gi = cols.index("GAPS") if "GAPS" in cols else None
            body.append(line)
            continue
        if st_i is not None and len(cols) > st_i and cols[st_i] in ("COMPLIANT", "NON-COMPLIANT", "NOT YET DUE", "UNKNOWN", "COMPLIANT (EXCEPTION)"):
            gaps = cols[gi] if gi is not None and gi < len(cols) else ""
            if cols[st_i] == "NOT YET DUE" and "full on" in gaps:
                cols[st_i] = "COMPLIANT"
                line = "\t".join(cols) + ("\n" if line.endswith("\n") else "")
            statuses.append("COMPLIANT" if cols[st_i] == "COMPLIANT (EXCEPTION)" else cols[st_i])
        body.append(line)
    nyd = statuses.count("NOT YET DUE")
    comp = statuses.count("COMPLIANT")
    res = len(statuses)
    out = []
    for line in body:
        m = re.match(r"^Compliance: (\d+%|-) \((\d+) of (\d+)\)(, \d+ not yet due not counted)?(.*)$", line.rstrip("\n"))
        if m and res:
            of = res - nyd
            pct = "-" if of == 0 else "%d%%" % _pct(comp, of)
            tail = "" if nyd == 0 else ", %d not yet due not counted" % nyd
            line = "Compliance: %s (%d of %d)%s%s\n" % (pct, comp, of, tail, m.group(5))
        m = re.match(r"^(Resources \d+: compliant )\d+((?: \(incl\. \d+ exceptions\))?, non-compliant \d+, not yet due )\d+(, unknown \d+.*)$", line.rstrip("\n"))
        if m:
            line = "%s%d%s%d%s\n" % (m.group(1), comp, m.group(2), nyd, m.group(3))
        out.append(line)
    return "".join(out)


def main():
    if len(sys.argv) < 4:
        raise SystemExit("usage: legacy_norm.py OLD NEW FMT [oldver newver]...")
    oldp, newp, fmt = sys.argv[1], sys.argv[2], sys.argv[3]
    versions = list(zip(sys.argv[4::2], sys.argv[5::2]))
    a, b = load(oldp, fmt, versions), load(newp, fmt, versions)
    fix = {"json": due_rules_json, "html": due_rules_json, "csv": due_rules_csv, "text": due_rules_text}[fmt]
    a, b = fix(a), fix(b)
    if a != b:
        raise SystemExit(fmt + " differs after dropping latest weekly / latest monthly")


if __name__ == "__main__":
    main()
