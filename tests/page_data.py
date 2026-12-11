"""Page data of a backup compliance HTML report (packed since v1.9.0, see pack / rp_shared in lib/backup.jq and
rbcUnpack in lib/backup_page.js; older reports hold plain JSON). run_tests.sh checks that this decoder and the page's
own one give the same result. Usage: python3 page_data.py REPORT.html -> the data as JSON on stdout."""
import json, re, sys


def unpack(p):
    if not isinstance(p, dict) or p.get("pack") != 1:
        return p
    S, K = p["s"], p["k"]

    def u(v):
        if isinstance(v, bool) or v is None:
            return v
        if isinstance(v, int):
            return S[v]
        if isinstance(v, str):
            return json.loads(v)
        if v[0] == 0:
            return [u(x) for x in v[1:]]
        return dict(zip(K[v[0] - 1], (u(x) for x in v[1:])))
    d = u(p["d"])
    for r in d.get("rows") or []:
        if isinstance(r.get("recovery_points"), list):
            out = []
            for x in r["recovery_points"]:
                if isinstance(x, dict) and x.get("@"):
                    s = d["snaps"][x["@"][0]]["s"][x["@"][1]]
                    o = {"id": s["id"], "c": s["c"], "date": x["date"], "ret": s["rd"], "class": s["cl"],
                         "status": "" if s["st"] is None else s["st"], "vault": s["v"]}
                    o.update((k, v) for k, v in x.items() if k not in ("@", "date"))
                    x = o
                out.append(x)
            r["recovery_points"] = out
    return d


def html_data(text):
    m = re.search(r'<script id="data" type="application/json">(.*?)</script>', text, re.S)
    if not m:
        raise SystemExit("no page data")
    return unpack(json.loads(m.group(1)))


if __name__ == "__main__":
    sys.stdout.write(json.dumps(html_data(open(sys.argv[1], encoding="utf-8").read()), ensure_ascii=False, separators=(",", ":")))
