"""Oregon lobbying: profile and report pages from the Oregon Government Ethics Commission's Electronic Filing
System (EFS), https://apps.oregon.gov/OGEC/EFS. Run Dec. 14-15, 2026.

Input: data/raw/ogec_2026-12-14/or_lobby_filers_20261214.json, the Records page's Expenditures grids (every client/employer
and every lobbyist, each year 2014-2026, with FilerID and quarterly totals), saved from a browser.

Stages (resumable: a page already on disk is never fetched again):
  1. client profiles   Records/GetUserProfile?filerID=<id>&reportType=Expenditures&filerType=Lobbyist%20Client
  2. client reports    Client/ViewClientReportDetails?reportID=<r>&userID=<u>   (links from the client profiles)
  3. lobbyist profiles Records/GetUserProfile?filerID=<id>&reportType=Expenditures&filerType=Lobbyist
  4. lobbyist reports  Lobbyist/ViewLobbyistReportDetails?reportId=<r>             (links from the lobbyist profiles)
Reports whose profile row shows nothing spent (client: Total Expended $0.00; lobbyist: Total Expended, Total
Reimbursed and Net all $0.00) are not fetched; parse_or_lobby.py lists them with their URL.

Pages are saved gzipped under data/raw/efs_pages/<stage>/<id>.html.gz; every request is logged to
data/raw/fetch_log.jsonl (UTC time, url, HTTP status, bytes, sha256).

Pacing: one request at a time, PACE seconds (+ up to 0.3 s) apart, a PAUSE after every BATCH requests. Stops on
HTTP 403/429, a page without the site's <main id="main">, a bot check, or a second failure in a row.
  python3 -I state/or/lobby/code/scrape_or_lobby.py [max_requests]   (from the repo root)
"""
import gzip, hashlib, json, os, random, re, subprocess, sys, time, html
from datetime import datetime, timezone

ROOT = os.path.join("state", "or", "lobby", "data", "raw")   # run from the repo root
FILERS = os.path.join(ROOT, "ogec_2026-12-14", "or_lobby_filers_20261214.json")
PAGES = os.path.join(ROOT, "efs_pages")
LOG = os.path.join(ROOT, "fetch_log.jsonl")
JAR = os.path.join(ROOT, "cookies.txt")
BASE = "https://apps.oregon.gov"
UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) "
      "Chrome/131.0.0.0 Safari/537.36")
PACE, BATCH, PAUSE = 1.0, 100, 30
MAX = int(sys.argv[1]) if len(sys.argv) > 1 else 10**9
BOT = re.compile(r"captcha|request unsuccessful|access denied|incapsula|cf-chl|are you a robot", re.I)

sent = 0
last = 0.0


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def path(stage, key):
    return os.path.join(PAGES, stage, "%s.html.gz" % key)


def read(stage, key):
    with gzip.open(path(stage, key), "rt", encoding="utf-8") as f:
        return f.read()


def fetch(stage, key, rel):
    """Fetch BASE+rel once into pages/<stage>/<key>.html.gz. Returns True if saved, raises SystemExit to stop."""
    global sent, last
    if os.path.exists(path(stage, key)):
        return True
    if sent >= MAX:
        print("MAX requests reached:", MAX); raise SystemExit(0)
    if sent and sent % BATCH == 0:
        print(now(), "pause", PAUSE, "s after", sent, "requests", flush=True); time.sleep(PAUSE)
    fails = 0
    while True:
        wait = last + PACE + random.random() * 0.3 - time.time()
        if wait > 0:
            time.sleep(wait)
        url = BASE + rel
        tmp = path(stage, key) + ".part"
        os.makedirs(os.path.dirname(tmp), exist_ok=True)
        p = subprocess.run(["curl", "-s", "-A", UA, "-b", JAR, "-c", JAR, "-m", "90", "-o", tmp,
                            "-w", "%{http_code}", url], capture_output=True, text=True)
        last = time.time(); sent += 1
        code = p.stdout.strip() or "000"
        body = open(tmp, "rb").read() if os.path.exists(tmp) else b""
        rec = {"t": now(), "stage": stage, "key": key, "url": url, "http": code, "curl": p.returncode,
               "bytes": len(body), "sha256": hashlib.sha256(body).hexdigest()}
        with open(LOG, "a") as f:
            f.write(json.dumps(rec) + "\n")
        text = body.decode("utf-8", "replace")
        if code in ("403", "429") or BOT.search(text[:20000]):
            print(now(), "STOP: blocked or bot check", rec, flush=True)
            if os.path.exists(tmp): os.remove(tmp)
            raise SystemExit(2)
        if code == "200" and '<main id="main"' in text:
            os.makedirs(os.path.dirname(path(stage, key)), exist_ok=True)
            with gzip.open(path(stage, key), "wb") as f:
                f.write(body)
            os.remove(tmp)
            return True
        if os.path.exists(tmp): os.remove(tmp)
        fails += 1
        print(now(), "failed", rec, flush=True)
        if fails >= 2:
            print(now(), "STOP: two failures in a row", flush=True); raise SystemExit(3)
        time.sleep(120)


def report_rows(page):
    """(year, quarter, cells, href) for each row of the profile's reports table."""
    m = re.search(r'<table id="reportsTable".*?</table>', page, re.S)
    if not m:
        return []
    out = []
    for tr in re.findall(r"<tr>(.*?)</tr>", m.group(0), re.S):
        tds = re.findall(r"<td[^>]*>(.*?)</td>", tr, re.S)
        hrefs = re.findall(r'href="([^"]+)"', tr)
        if not tds or not hrefs:
            continue
        cells = [re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", t))).strip() for t in tds]
        out.append((cells, html.unescape(hrefs[0])))
    return out


def spent(cells):
    money = [c for c in cells if c.startswith("$")]
    return any(re.sub(r"[$,.0]", "", c) for c in money)


def main():
    d = json.load(open(FILERS))["data"]
    ids = {"LobbyistClient": set(), "Lobbyist": set()}
    for k, v in d.items():
        ft = k.rsplit("_", 1)[0]
        ids[ft] |= {r["FilerID"] for r in v["rows"]}
    print(now(), "clients", len(ids["LobbyistClient"]), "lobbyists", len(ids["Lobbyist"]), "max", MAX, flush=True)
    plan = [("LobbyistClient", "client", "Lobbyist%20Client", r"reportID=(\d+)"),
            ("Lobbyist", "lobbyist", "Lobbyist", r"reportId=(\d+)")]
    for ft, short, ftq, rid in plan:
        todo = sorted(ids[ft])
        for i, fid in enumerate(todo):
            fetch("profile_" + short, fid,
                  "/OGEC/EFS/Records/GetUserProfile?filerID=%s&reportType=Expenditures&filerType=%s" % (fid, ftq))
            for cells, href in report_rows(read("profile_" + short, fid)):
                if spent(cells):
                    fetch("report_" + short, re.search(rid, href).group(1), href)
            if i % 50 == 0:
                print(now(), short, "profiles done", i + 1, "of", len(todo), "| requests this run", sent, flush=True)
        print(now(), "STAGE DONE", short, flush=True)
    print(now(), "ALL DONE; requests this run", sent, flush=True)


if __name__ == "__main__":
    main()
