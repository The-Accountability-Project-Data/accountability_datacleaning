"""Georgia legacy lobbyist site (media.ethics.ga.gov), December 2026: roster downloads by year, and the expenditure
search's Excel export by year. ASP.NET postbacks, as the page's own form sends them; 1.5 s between requests.
  python3 -I state/ga/lobby/code/ga_legacy_download.py <out_dir> rosters 2022 2023
  python3 -I state/ga/lobby/code/ga_legacy_download.py <out_dir> exp 2023 2024
"""
import http.cookiejar, re, sys, time, urllib.parse, urllib.request
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
BASE = "https://media.ethics.ga.gov/search/Lobbyist/"
op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
n = 0
def req(url, data=None, ref=None):
    global n
    if n: time.sleep(1.5)
    n += 1
    h = {"User-Agent": UA}
    if ref: h["Referer"] = ref
    r = op.open(urllib.request.Request(url, data=urllib.parse.urlencode(data).encode() if data else None, headers=h), timeout=300)
    b = r.read(); print(n, r.status, len(b), r.geturl(), r.headers.get("Content-Type"), file=sys.stderr); return b, r.geturl()
def hidden(html):
    return {k: v for k, v in re.findall(r'<input[^>]*name="(__[A-Z]+)"[^>]*value="([^"]*)"', html)}
out, what, years = sys.argv[1], sys.argv[2], sys.argv[3:]
if what == "rosters":
    url = BASE + "Lobbyist_Menu.aspx"
    for grp in ("LR", "LGR"):
        for y in years:
            html = req(url)[0].decode("utf-8", "replace")
            d = hidden(html); d["__EVENTTARGET"] = ""; d["__EVENTARGUMENT"] = ""
            d.update({"ctl00$ContentPlaceHolder1$listGroup": grp, "ctl00$ContentPlaceHolder1$listReport": "XLS",
                      "ctl00$ContentPlaceHolder1$listYear": y, "ctl00$ContentPlaceHolder1$getFile": "Click Here to Get Report"})
            b, u = req(url, d, url)
            open("%s/ga_legacy_%s_%s.xls" % (out, grp, y), "wb").write(b)
elif what == "exp":
    url = BASE + "Lobbyist_ByExpenditures.aspx"
    for y in years:
        html = req(url)[0].decode("utf-8", "replace")
        d = hidden(html)
        d.update({"ctl00$ContentPlaceHolder1$ddlReportYear": y, "ctl00$ContentPlaceHolder1$btnSearch": "Search"})
        for k in ["txtFilerID", "txtLobLastName", "txtOnBehalfOf", "txtNOPOfficial", "txtIGroup", "txtDateFrom",
                  "txtDateAfter", "txtAmount", "txtDescription"]:
            d["ctl00$ContentPlaceHolder1$" + k] = ""
        b, u = req(url, d, url)
        res = b.decode("utf-8", "replace")
        if "RETURNS NO RESULTS" in res:
            print(y, "no results", file=sys.stderr); continue
        d2 = hidden(res); d2["__EVENTTARGET"] = ""; d2["__EVENTARGUMENT"] = ""
        d2.update({"ctl00$ContentPlaceHolder1$btnExport.x": "10", "ctl00$ContentPlaceHolder1$btnExport.y": "10"})
        b2, u2 = req(u, d2, u)
        open("%s/ga_legacy_exp_%s.xls" % (out, y), "wb").write(b2)
