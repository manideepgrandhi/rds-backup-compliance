#!/usr/bin/env python3
"""Normalize report output so identity tests can ignore Latest weekly / Latest monthly."""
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


def main():
    if len(sys.argv) < 4:
        raise SystemExit("usage: legacy_norm.py OLD NEW FMT [oldver newver]...")
    oldp, newp, fmt = sys.argv[1], sys.argv[2], sys.argv[3]
    versions = list(zip(sys.argv[4::2], sys.argv[5::2]))
    a, b = load(oldp, fmt, versions), load(newp, fmt, versions)
    if a != b:
        raise SystemExit(fmt + " differs after dropping latest weekly / latest monthly")


if __name__ == "__main__":
    main()
