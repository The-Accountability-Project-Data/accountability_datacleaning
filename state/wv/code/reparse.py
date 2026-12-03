"""
West Virginia CFRS yearly downloads -> one parsed CSV per kind (November 2026).
  python3 -I state/wv/code/reparse.py <raw dir> <out dir>
Input: Contributions_<year>_<stamp>.csv (2016-2026), Loan_<year>_<stamp>.csv (2016-2026, 11 columns: no employer) and
Expenditure_<year>_<stamp>.csv (2015-2026), 12 columns each,
from https://cfrs.wvsos.gov (Access Reports > Data Downloads). Files are by transaction year.
- Decoded as Windows-1252 (bytes it leaves undefined, such as 0x9D, as the Latin-1 character of the same value).
- Values are not quoted, so a comma inside a value splits it. A line with more fields than the header is rejoined:
  the transaction type ("Contributions" / "Loans" / "Expenditures"), category, transaction date, amount and party type are
  found by their values; the committee and candidate names come from the same registrant's other lines when they
  match. The remaining pieces are split into the contributor or payee name, the address and (contributions) the
  employer by score: the address is empty or ends in a state and ZIP code (+3) and starts like an address, with a
  number, PO Box, Route ... (+1); a field that would start with a space -2 (a comma typed inside a value is followed
  by a space, "Kirby, III", "Blvd, 10th Floor"; the file's own separators are not); each extra name piece that is a
  suffix (Jr, Sr, III, Inc, LLC ...) +0.5; each extra employer piece -0.5; ties go to the shortest name. Rejoined lines are marked rejoined = TRUE; a line that
  cannot be placed is listed and left out.
Output: header names in snake case, plus file_year and rejoined. Values as published.
"""
import collections, csv, glob, os, re, sys

RAW, OUT = sys.argv[1:3]
DATE = re.compile(r"^\d{4}-\d\d-\d\d$")
AMOUNT = re.compile(r"^-?\d*\.\d+$|^-?\d+$")
SUFFIX = re.compile(r"^\s*(jr|sr|ii|iii|iv|v|md|m\.d|dds|d\.d\.s|ms|phd|ph\.d|esq|cpa|rn|dvm|do|pa|pc|p\.c|pllc|"
                    r"llc|l\.l\.c|llp|lp|inc|incorporated|co|corp|corporation|ltd|na|n\.a|the|a|an)\.?\s*$", re.I)
ADDRESS_END = re.compile(r"[A-Z]{2} \d{5}(-?\d{4})?\s*$")
PARTY_TYPES = {"Individual", "Business or Organization", "Political Action Committee", "Candidate", "Self",
               "Political Party Committee / Caucus Campaign Committee", "Independent Expenditure Committee", ""}


def snake(h):
    s = re.sub(r"(?<=[a-z])(?=[A-Z])", "_", h.strip())
    return re.sub(r"_+", "_", re.sub(r"[^a-z0-9]+", "_", s.lower())).strip("_")


def decode(b):
    out, i = [], 0
    while True:
        try:
            out.append(b[i:].decode("cp1252")); break
        except UnicodeDecodeError as e:
            out.append(b[i:i + e.start].decode("cp1252")); out.append(b[i + e.start:i + e.start + 1].decode("latin-1"))
            i += e.start + 1
    return "".join(out)


def split_names(pieces, known):
    """committee, candidate from the pieces between the registrant ID and the transaction type."""
    for k in range(1, len(pieces) + 1):
        pair = (",".join(pieces[:k]), ",".join(pieces[k:]))
        if pair in known:
            return pair
    # a candidate name keeps its trailing suffixes; the rest is the committee
    k = len(pieces) - 1
    while k > 1 and SUFFIX.match(pieces[k]):
        k -= 1
    return ",".join(pieces[:k]), ",".join(pieces[k:])


ADDRESS_START = re.compile(r"^\s*(\d|p\.?\s?o\.?\s|post office|box\s|r\.?r\.?\s|route|rt\.?\s|hc\s|one\s)", re.I)


def split_tail(rest, employer):
    """(name, address, employer) from the pieces after the party type, by score (see the module doc)."""
    best = None
    n = len(rest)
    for i in range(1, n + 1):
        for j in range(i, n + 1):
            name, addr, emp = rest[:i], rest[i:j], rest[j:]
            if employer and len(emp) < 1 or not employer and emp or not addr:
                continue
            a = ",".join(addr)
            score = (3 if a.strip() == "" or ADDRESS_END.search(a) else 0) + \
                    (1 if a.strip() == "" or ADDRESS_START.match(addr[0]) else 0) + \
                    0.5 * sum(1 for x in name[1:] if SUFFIX.match(x)) - 0.5 * max(0, len(emp) - 1) - \
                    2 * sum(1 for x in (addr[0], emp[0] if emp else "") if x[:1] == " " and x.strip())
            if best is None or score > best[0]:
                best = (score, ",".join(name), a, ",".join(emp))
    return best[1:] if best else None


def rejoin(f, kind, known):
    """Return the 12 values, or None."""
    t = next((i for i in range(3, len(f)) if f[i] == kind), None)
    if t is None:
        return None
    committee, candidate = split_names(f[1:t], known.get(f[0], set()))
    if kind in ("Contributions", "Loans"):
        # type, category, date, amount, party type, name, address, [employer,] filed
        cat, date, amount, ptype = f[t + 1], f[t + 2], f[t + 3], f[t + 4]
        if not (DATE.match(date) and AMOUNT.match(amount) and ptype in PARTY_TYPES and DATE.match(f[-1])):
            return None
        tail = split_tail(f[t + 5:-1], employer=kind == "Contributions")
        if tail is None:
            return None
        if kind == "Loans":
            return [f[0], committee, candidate, kind, cat, date, amount, ptype, *tail[:2], f[-1]]
        return [f[0], committee, candidate, kind, cat, date, amount, ptype, *tail, f[-1]]
    # expenditures: type, expenditure type, purpose, date, amount, party type, name, address, filed
    d = next((i for i in range(t + 2, len(f) - 1) if DATE.match(f[i]) and AMOUNT.match(f[i + 1])), None)
    if d is None or f[d + 2] not in PARTY_TYPES or not DATE.match(f[-1]):
        return None
    tail = split_tail(f[d + 3:-1], employer=False)
    if tail is None:
        return None
    return [f[0], committee, candidate, kind, f[t + 1], ",".join(f[t + 2:d]), f[d], f[d + 1], f[d + 2], *tail[:2],
            f[-1]]


def run(prefix, kind, out_name):
    files = sorted(glob.glob(os.path.join(RAW, prefix + "_*.csv")))
    lines = []
    for p in files:
        year = os.path.basename(p).split("_")[1]
        text = decode(open(p, "rb").read())
        rows = list(csv.reader(text.splitlines(), quoting=csv.QUOTE_NONE))
        header, body = rows[0], [r for r in rows[1:] if r]
        lines.append((year, header, body))
    header = lines[0][1]
    assert all(h == header for _, h, _ in lines), "headers differ"
    w = len(header)
    known = collections.defaultdict(set)
    for _, _, body in lines:
        for r in body:
            if len(r) == w:
                known[r[0]].add((r[1], r[2]))
    out_path = os.path.join(OUT, out_name)
    n = rejoined = 0
    failed = []
    with open(out_path, "w", newline="", encoding="utf-8") as fh:
        wr = csv.writer(fh)
        wr.writerow([snake(h) for h in header] + ["file_year", "rejoined"])
        for year, _, body in lines:
            for r in body:
                if len(r) == w:
                    wr.writerow(r + [year, "FALSE"]); n += 1
                    continue
                fixed = rejoin(r, kind, known) if len(r) > w else None
                if fixed is None:
                    failed.append((year, r)); continue
                wr.writerow(fixed + [year, "TRUE"]); n += 1; rejoined += 1
    print(out_name, "rows", n, "rejoined", rejoined, "left out", len(failed))
    for year, r in failed:
        print("  left out", year, r)


os.makedirs(OUT, exist_ok=True)
run("Contributions", "Contributions", "wv_contribs.csv")
run("Loan", "Loans", "wv_loans.csv")
run("Expenditure", "Expenditures", "wv_expends.csv")
