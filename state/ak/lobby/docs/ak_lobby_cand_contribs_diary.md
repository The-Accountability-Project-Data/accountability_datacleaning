# Alaska lobbyist contributions to legislative candidates

December 2026.

## Source

Alaska Public Offices Commission (APOC), Lobbyist Contribution to Legislative Candidate (form 15-5A) filings:
<https://aws.state.ak.us/ApocReports/Lobbying/LOCCForms.aspx>.

The search was run on December 4, 2026 with Report Year "Any" and Status "Complete, Not Amended", which leaves out
reports replaced by an amendment. It returned 230 reports, report years 2014 through 2026. The search's CSV export
has one row per report, with the number and total of its contributions but not the contributions themselves. Those
are listed only on each report's own page (`Common/View.aspx?ID=<id>&ViewType=LOCC`). The report IDs were read from
the search results, and each of the 230 report pages was opened in a web browser and saved (page text and
contributions table).

## Rows

One row per contribution: 268 contributions. For every report, the number and total of the contributions read from
its page equal the count and total in the search results and the total stated on the page. Five reports are
amendments (status "Filed **"); they are kept.

## Cleaning

The code is in `state/ak/lobby/code/ak_lobby_cand_contribs.R`, with its log.

- The lobbyist's name, business, voter district, mailing and legislative addresses, phone and email are read from
  the report page; "City, State Zip" is split into `city`, `state` and `zip`.
- `report_year`, `submitted` and `status` come from the search results; `signed` from the report page.
- The candidate cell is kept as published (`candidate`, e.g. "2018 - Kiehl, Jesse (State Primary Election , State
  General Election )") and split into `candidate_election_year`, `candidate_name` and `election`.
- Dates are written as YYYY-MM-DD and amounts as numbers. `year` is the year of the contribution date.
- `address_clean`, `city_clean`, `state_clean` and `zip_clean` are normalized with campfin.
- `na_flag` marks a row missing the lobbyist's last name, the candidate, the date or the amount (none).
- `dupe_flag` marks contributions with the same lobbyist, date, candidate, type, details and amount as another row
  (8 rows: 4 contributions each listed on two of the lobbyist's reports). They are kept.

## Result

`ak_lobby_cand_contribs_2014-2026.csv`: 268 rows, 37 columns, UTF-8, contribution dates 2014-2026, $136,742 in all.
