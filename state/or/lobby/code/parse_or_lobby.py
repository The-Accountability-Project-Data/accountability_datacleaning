"""Oregon lobbying: turn the pages saved by scrape_or_lobby.py into flat tables, values as published (text), each row
with the URL of the page it came from. Joining and cleaning happen in R (or_lobby_*.R).
Phones and emails on the profile pages are not written out.
  python3 -I state/or/lobby/code/parse_or_lobby.py   (from the repo root)
Output, data/raw/efs_2026-12-15/ (UTF-8 CSV):
  client_profiles.csv      one row per client/employer profile (address, contact name and title, interests, total)
  lobbyist_profiles.csv    one row per lobbyist profile (address, totals)
  profile_legislators.csv  "Legislative Assembly Members" listed on a profile
  reports.csv              every report listed on a profile (client and lobbyist), with fetched yes/no
  client_report_paid.csv   client reports: "Lobbyist/Organization paid for Lobbying" rows
  report_itemized.csv      client and lobbyist reports: "Itemized Expenses" rows
  lobbyist_reimbursed.csv  lobbyist reports: "Reimbursed Expenses" rows (received from a client)
  report_contributors.csv  client and lobbyist reports: "Additional Contributors" rows
  report_headers.csv       each fetched report: period, filed by, on behalf of, total, amendment flag, summary
"""
import csv, glob, gzip, html, os, re

ROOT = os.path.join("state", "or", "lobby", "data", "raw")   # run from the repo root
OUT = os.path.join(ROOT, "efs_2026-12-15")
BASE = "https://apps.oregon.gov"
os.makedirs(OUT, exist_ok=True)


def text(s):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", s or ""))).strip()


def main_part(page):
    i = page.find('<main id="main"')
    j = page.find('id="PrintDivData"', i)
    return page[i:j if j > 0 else None]


def tables(part):
    """[(caption, headers, rows of cells, row hrefs)] for every captioned table."""
    out = []
    for t in re.findall(r"<table[^>]*>.*?</table>", part, re.S):
        cap = text((re.search(r"<caption>(.*?)</caption>", t, re.S) or [None, ""])[1])
        heads = [text(h) for h in re.findall(r"<th[^>]*>(.*?)</th>", (re.search(r"<thead>(.*?)</thead>", t, re.S) or [None, ""])[1], re.S)]
        rows, links = [], []
        body = (re.search(r"<tbody>(.*?)</tbody>", t, re.S) or [None, t])[1]
        for tr in re.findall(r"<tr[^>]*>(.*?)</tr>", body, re.S):
            cells = [text(c) for c in re.findall(r"<td[^>]*>(.*?)</td>", tr, re.S)]
            if not cells or cells == ["No Data to Report"]:
                continue
            rows.append(cells)
            links.append([html.unescape(h) for h in re.findall(r'href="([^"]+)"', tr)])
        out.append((cap, heads, rows, links))
    return out


def dataview(part):
    """th/td pairs of the 'dataview' table (profile information, lobbyist report summary)."""
    m = re.search(r'<table[^>]*dataview[^>]*>(.*?)</table>', part, re.S)
    if not m:
        return {}
    return {text(k).rstrip(":"): text(v) for k, v in re.findall(r"<th[^>]*>(.*?)</th>\s*<td[^>]*>(.*?)</td>", m.group(1), re.S)}


def pages(stage):
    for f in sorted(glob.glob(os.path.join(ROOT, "efs_pages", stage, "*.html.gz")), key=lambda p: int(os.path.basename(p).split(".")[0])):
        with gzip.open(f, "rt", encoding="utf-8") as fh:
            yield os.path.basename(f).split(".")[0], fh.read()


W = {}
def write(name, row):
    if name not in W:
        fh = open(os.path.join(OUT, name), "w", newline="", encoding="utf-8")
        w = csv.DictWriter(fh, fieldnames=list(row)); w.writeheader(); W[name] = (fh, w)
    W[name][1].writerow(row)


fetched = {"client": {k for k, _ in []}, "lobbyist": set()}
for short in ("client", "lobbyist"):
    fetched[short] = {os.path.basename(f).split(".")[0] for f in glob.glob(os.path.join(ROOT, "efs_pages", "report_" + short, "*.html.gz"))}

# profiles
for short, ftq in (("client", "Lobbyist%20Client"), ("lobbyist", "Lobbyist")):
    for fid, page in pages("profile_" + short):
        url = BASE + "/OGEC/EFS/Records/GetUserProfile?filerID=%s&reportType=Expenditures&filerType=%s" % (fid, ftq)
        part = main_part(page)
        info = {k: v for k, v in dataview(part).items() if k not in ("Phone", "Email")}
        write("%s_profiles.csv" % short, dict({"filer_id": fid}, **{
            k: info.get(k, "") for k in (["Client / Employer Name", "Title", "Name", "Address", "City, State, Zip Code",
                                           "Legislative Interests", "Total Expended"] if short == "client" else
                                          ["Name", "Address", "City, State, Zip Code", "Total Expended",
                                           "Total Reimbursed", "Net Expenditures"])}, profile_url=url))
        extra = set(info) - {"Client / Employer Name", "Title", "Name", "Address", "City, State, Zip Code",
                             "Legislative Interests", "Total Expended", "Total Reimbursed", "Net Expenditures", "Role"}
        if extra:
            print("profile", short, fid, "unexpected fields", extra)
        for cap, heads, rows, links in tables(part):
            if cap.startswith("Legislative Assembly Members"):
                for r in rows:
                    write("profile_legislators.csv", {"filer_kind": short, "filer_id": fid, "last_name": r[0],
                                                      "first_name": r[1] if len(r) > 1 else "", "profile_url": url})
            elif cap.endswith("Reports"):
                for r, l in zip(rows, links):
                    href = l[0] if l else ""
                    rid = (re.search(r"report[Ii][Dd]=(\d+)", href) or [None, ""])[1]
                    d = dict(zip(heads, r))
                    write("reports.csv", {"kind": short, "filer_id": fid, "year": d.get("Year", ""),
                                          "quarter": d.get("Quarter", ""), "total_expended": d.get("Total Expended", ""),
                                          "total_reimbursed": d.get("Total Reimbursed", ""),
                                          "net_expenditures": d.get("Net Expenditures", ""),
                                          "date_filed": d.get("Date Filed", ""), "filing_status": d.get("Filing Status", ""),
                                          "report_id": rid, "fetched": "yes" if rid in fetched[short] else "no",
                                          "report_url": BASE + href if href else "", "profile_url": url})

# reports: the profile row gives the URL; rebuild it from reports.csv
W["reports.csv"][0].flush()
urls = {}
with open(os.path.join(OUT, "reports.csv"), encoding="utf-8") as fh:
    for r in csv.DictReader(fh):
        urls[(r["kind"], r["report_id"])] = (r["report_url"], r["filer_id"])
for short in ("client", "lobbyist"):
    for rid, page in pages("report_" + short):
        url, fid = urls.get((short, rid), ("", ""))
        part = main_part(page)
        h2 = text((re.search(r"<h2>(.*?)</h2>", part, re.S) or [None, ""])[1])
        m = re.match(r"Report Filed For (\d{4})-(\d)(?: by (.*?))?(?: on behalf of (.*))?$", h2)
        total = text((re.search(r"<h3>\s*Total Expended:(.*?)</h3>", part, re.S) or [None, ""])[1])
        amend = (re.search(r'id="Report_IsAmendment"[^>]*value="(\w+)"', part) or [None, ""])[1]
        dv = dataview(part)
        write("report_headers.csv", {"kind": short, "report_id": rid, "filer_id": fid, "heading": h2,
                                     "year": m.group(1) if m else "", "quarter": m.group(2) if m else "",
                                     "filed_by": (m.group(3) or "") if m else "", "on_behalf_of": (m.group(4) or "") if m else "",
                                     "total_expended": total, "is_amendment": amend,
                                     "estimated_expense": dv.get("Estimated Expense", ""),
                                     "total_reimbursed": dv.get("Total Reimbursed", ""),
                                     "net_expenditures": dv.get("Net Expenditures", ""), "report_url": url})
        for cap, heads, rows, links in tables(part):
            if cap == "" and not heads:
                continue   # the lobbyist report's summary (dataview) table, read above
            for r in rows:
                d = dict(zip(heads, r))
                base = {"kind": short, "report_id": rid, "filer_id": fid}
                if cap == "Lobbyist/Organization paid for Lobbying":
                    write("client_report_paid.csv", dict(base, paid_to=d.get("Paid To", ""),
                          compensation_total=d.get("Compensation Total", ""),
                          reimbursed_total=d.get("Reimbursed Total", ""), report_url=url))
                elif cap == "Itemized Expenses":
                    write("report_itemized.csv", dict(base, expense_date=d.get("Expense Date", ""),
                          paid_to=d.get("Paid To", ""), public_official=d.get("Name of Public Official", ""),
                          purpose=d.get("Purpose", ""), expense_amount=d.get("Expense Amount", ""),
                          estimated_expense=d.get("Estimated Expense", ""), report_url=url))
                elif cap == "Reimbursed Expenses":
                    write("lobbyist_reimbursed.csv", dict(base, received_from=d.get("Received From", ""),
                          reimbursed_amount=d.get("Reimbursed Amount", ""), report_url=url))
                elif cap == "Additional Contributors":
                    write("report_contributors.csv", dict(base, name=d.get("Name", ""), report_url=url))
                else:
                    print("report", short, rid, "unexpected table", repr(cap), heads)
for fh, _ in W.values():
    fh.close()
for f in sorted(os.listdir(OUT)):
    print(f, sum(1 for _ in open(os.path.join(OUT, f), encoding="utf-8")) - 1)
