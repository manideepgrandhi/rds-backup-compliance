#!/usr/bin/env python3
"""Excel-safe CSV cells: leading-zero account IDs, formula guard, jq/JS identity."""
import json, re, subprocess, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
fail = 0

def ok(m):
    print("  ok   " + m)

def bad(m):
    global fail
    fail += 1
    print("  FAIL " + m)

def jq_csvrow(values):
    src = (ROOT / "lib/backup.jq").read_text()
    prelude = src.split("# ------------------------------------------------------------------ main program")[0]
    with tempfile.NamedTemporaryFile("w", suffix=".jq", delete=False) as f:
        f.write(prelude + "\ncsvrow\n")
        path = f.name
    r = subprocess.run(["jq", "-r", "-f", path], input=json.dumps(values), capture_output=True, text=True)
    Path(path).unlink(missing_ok=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr)
    return r.stdout.rstrip("\n")

def js_csvAll_row(values):
    src = (ROOT / "lib/backup_page.js").read_text()
    parts = []
    for name in ("csvcell", "csvq", "csvAll"):
        m = __import__("re").search(r"var " + name + r" = function \(v\) \{.*?\};", src)
        if not m:
            raise RuntimeError("could not find " + name + " in backup_page.js")
        parts.append(m.group(0))
    js = "\n".join(parts) + """
const vals = """ + json.dumps(values) + """;
process.stdout.write(vals.map(csvAll).join(','));
"""
    r = subprocess.run(["node", "-e", js], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr)
    return r.stdout

# Cases: leading-zero IDs wrap; ordinary accounts / 0 / dates / formula cells stay as before.
cases = [
    (["011111111111"], '"=""011111111111"""'),
    (["022222222222"], '"=""022222222222"""'),
    (["111111111111"], '"111111111111"'),
    (["222222222222"], '"222222222222"'),
    (["0"], '"0"'),
    (["7/7"], '"7/7"'),
    (["2026-10-24 Sat"], '"2026-10-24 Sat"'),
    (["=1+1"], '"\'=1+1"'),
    (["+cmd"], '"\'+cmd"'),
    (["@x"], '"\'@x"'),
    (["-hack"], '"\'-hack"'),
    ([None], '""'),
]
row = ["011111111111", "111111111111", "022222222222", "222222222222", "0", "7/7", "=1+1"]
for vals, want in cases:
    got = jq_csvrow(vals)
    (ok if got == want else bad)(f"jq csvrow {vals!r} -> {got!r}" + ("" if got == want else f" expected {want!r}"))
    jsg = js_csvAll_row(vals)
    (ok if jsg == want else bad)(f"JS csvAll {vals!r} -> {jsg!r}" + ("" if jsg == want else f" expected {want!r}"))

jq = jq_csvrow(row)
js = js_csvAll_row(row)
(ok if jq == js else bad)("jq csvrow and JS csvAll are byte-identical on the same row")
if '"=""011111111111"""' in jq and '"111111111111"' in jq and '"\'=1+1"' in jq:
    ok("mixed row keeps wrap, ordinary account, and formula guard")
else:
    bad(f"mixed row unexpected: {jq!r}")
# guard must not prefix the wrap
if "'=\"011111111111\"" in jq or "\"'=\"\"011111111111\"" in jq:
    bad("formula guard mangled the =\"...\" wrapper")
else:
    ok("formula guard does not mangle the =\"...\" wrapper")
sys.exit(1 if fail else 0)
