# Oregon lobbying expenditures

December 2026.

Three files from the quarterly expenditure reports in the Oregon Government Ethics Commission's Electronic Filing
System (EFS), 2015 through the third quarter of 2026: what clients paid lobbyists and firms, itemized expenses, and
reimbursements lobbyists received. Registrations are in `or_lobby_reg_diary`.

## Source

[EFS](https://apps.oregon.gov/OGEC/EFS/Records) has no export of report contents. Each client (employer) and each
lobbyist has a profile page listing its quarterly expenditure reports, each with a link to the report's page. A
client's report lists the lobbyists and firms it paid ("Lobbyist/Organization paid for Lobbying": compensation and
reimbursement), itemized expenses and additional contributors. A lobbyist's report lists the reimbursements received
("Received From"), itemized expenses and additional contributors.

The filer lists come from the Records page's Expenditures search, saved Dec. 14, 2026 for each year 2014-2026: 2,131
clients and 2,228 lobbyists, by EFS filer ID. Every profile page was fetched, then every report page whose row on
the profile shows money (a client report with a total other than $0.00; a lobbyist report with an expended,
reimbursed or net total other than $0.00), one page at a time, Dec. 14-15, 2026: 40,177 requests
(`code/scrape_or_lobby.py`). The pages were read into tables (`code/parse_or_lobby.py`,
`data/raw/efs_2026-12-15/`), each row with the URL of its page.

| | listed on the profiles | with money (fetched) |
|---|---:|---:|
| client reports | 44,787 | 33,566 |
| lobbyist reports | 35,864 | 2,249 |

EFS lists one report per filer per quarter. Amended reports have the status "Amended": 1,435 client and 87
lobbyist reports.

## Reading

Every value was read as text and trimmed; blanks are missing; values are otherwise as published. Amounts ("$1,234.56",
"($12.00)") were read as numbers, parentheses as negative. Dates (M/D/YYYY) were written YYYY-MM-DD. Each report's
heading ("Report Filed For 2017-1 by ... on behalf of ...") gives its year and quarter, the person who filed it
(`filed_by`; 16 client reports name none) and, on client reports, the client (`on_behalf_of`).

Every row carries its report's columns: `report_id`, `report_year`, `report_quarter`, `period_start` and
`period_end` (the quarter's first and last days), `filed_by`, `report_total_expended`, `is_amendment` (the report
page's amendment flag), `date_filed` and `filing_status` (from the profile's list). Addresses come from the filer's
profile page: street, and "City, State, Zip Code" split into city, state and ZIP, with `*_clean` versions (as in
`or_lobby_reg_diary`). `report_url` and `*_profile_url` are the pages each part of a row came from.

## Compensation

`or_lobby_comp_2016-2026.csv`: one row per line of a client report's "Lobbyist/Organization paid for Lobbying":
the client (`client_filer_id`, `client_name`), the lobbyist or firm paid (`paid_to`), `compensation_total` and
`reimbursed_total` for the quarter. 43,665 rows.

- `paid_to_filer_id`: the EFS filer ID of a lobbyist registered for that client in the report year's registration
  period whose name (first and last, case and spacing ignored) equals `paid_to`, where exactly one does: 13,986
  rows. Most other payees are firms.
- On 27,427 client reports the lines add up to the report's total, on 2,846 to less and on 1,387 to more. The
  amounts are as published. For example, NW Natural's report for the first quarter of 2017
  ([report 4787](https://apps.oregon.gov/OGEC/EFS/Client/ViewClientReportDetails?reportID=4787&userID=252)) lists
  $321,761.00 in compensation to Bruce Anderson and $4,684.98 to Gary Bauer, with $131.96 reimbursed, on a report
  total of $12,503.37.
- 2 rows have a negative amount.
- `year` is the report year.
- `na_flag` (no payee, or neither amount): 0. `dupe_flag` (every copy of a line repeated on a report): 300.

| year | rows | reports | clients | payees | compensation ($) | reimbursed ($) |
|---:|---:|---:|---:|---:|---:|---:|
| 2015 | 52 | 39 | 37 | 47 | 382,337 | 5,590 |
| 2016 | 3,035 | 2,227 | 678 | 954 | 24,527,636 | 1,043,810 |
| 2017 | 3,522 | 2,514 | 740 | 1,041 | 32,396,853 | 1,117,656 |
| 2018 | 3,451 | 2,560 | 771 | 1,025 | 29,901,548 | 836,588 |
| 2019 | 4,213 | 3,012 | 927 | 1,204 | 38,699,990 | 994,363 |
| 2020 | 3,809 | 2,844 | 875 | 1,029 | 34,165,873 | 870,166 |
| 2021 | 4,355 | 3,140 | 956 | 1,163 | 41,477,829 | 1,111,711 |
| 2022 | 4,067 | 3,026 | 910 | 1,012 | 38,032,674 | 1,390,208 |
| 2023 | 4,638 | 3,356 | 1,011 | 1,214 | 47,468,210 | 1,461,326 |
| 2024 | 4,393 | 3,157 | 976 | 1,140 | 44,641,279 | 1,104,270 |
| 2025 | 4,839 | 3,440 | 1,065 | 1,249 | 53,136,977 | 1,570,783 |
| 2026 | 3,291 | 2,383 | 929 | 1,001 | 36,372,483 | 798,760 |

## Itemized expenses

`or_lobby_items_2016-2026.csv`: one row per line of a report's "Itemized Expenses": `expense_date`, `paid_to`,
`public_official`, `purpose`, `expense_amount` and, on lobbyist reports, `estimated_expense`. `filer_type` says
whose report: Client (1,375 rows; `client_filer_id`, `client_name`, client address) or Lobbyist (62 rows;
`lobbyist_filer_id`, `lobbyist_name` = the report's filer, lobbyist address). 1,437 rows.

- `public_official` is as published; 500 rows say "N/A", "NA", "n/a" or "na".
- 47 expense dates fall outside the report's quarter; five are dated 1919, 2001, 2005 and 2029 (as published).
- `year` is the year of `expense_date`.
- `na_flag` (no payee, date or amount): 0. `dupe_flag`: 4.

| year | rows | amount ($) |
|---:|---:|---:|
| 1919 | 1 | 18 |
| 2001 | 2 | 200 |
| 2005 | 1 | 184 |
| 2015 | 2 | 2,151 |
| 2016 | 181 | 108,891 |
| 2017 | 178 | 86,332 |
| 2018 | 256 | 115,849 |
| 2019 | 201 | 83,424 |
| 2020 | 102 | 107,495 |
| 2021 | 119 | 19,942 |
| 2022 | 85 | 79,766 |
| 2023 | 41 | 22,481 |
| 2024 | 108 | 126,148 |
| 2025 | 60 | 87,794 |
| 2026 | 99 | 118,477 |
| 2029 | 1 | 111 |

## Reimbursements

`or_lobby_reimb_2016-2026.csv`: one row per line of a lobbyist report's "Reimbursed Expenses": the lobbyist
(`lobbyist_filer_id`, `lobbyist_name` = the report's filer), the client it came from (`received_from`, as
published) and `reimbursed_amount`. 1,057 rows. `year` is the report year. `na_flag` (no client or amount): 0.
`dupe_flag`: 16.

| year | rows | lobbyists | amount ($) |
|---:|---:|---:|---:|
| 2015 | 6 | 6 | 544 |
| 2016 | 157 | 56 | 35,638 |
| 2017 | 134 | 63 | 42,387 |
| 2018 | 138 | 63 | 42,986 |
| 2019 | 140 | 73 | 55,674 |
| 2020 | 54 | 35 | 17,566 |
| 2021 | 23 | 18 | 5,515 |
| 2022 | 53 | 36 | 7,763 |
| 2023 | 68 | 37 | 18,125 |
| 2024 | 92 | 41 | 23,399 |
| 2025 | 111 | 54 | 118,256 |
| 2026 | 81 | 40 | 22,193 |

Additional contributors (251 names on 138 reports) and the legislators listed on profiles (137) are in
`data/raw/efs_2026-12-15/` and not in these files.

## Result

In `data/clean/`, UTF-8:

| file | rows | columns |
|---|---:|---:|
| `or_lobby_comp_2016-2026.csv` | 43,665 | 31 |
| `or_lobby_items_2016-2026.csv` | 1,437 | 44 |
| `or_lobby_reimb_2016-2026.csv` | 1,057 | 26 |

Code: [`code/or_lobby_exp.R`](../code/or_lobby_exp.R), with [`code/or_lobby_common.R`](../code/or_lobby_common.R); run
after [`code/or_lobby_reg.R`](../code/or_lobby_reg.R). Pages: [`code/scrape_or_lobby.py`](../code/scrape_or_lobby.py),
[`code/parse_or_lobby.py`](../code/parse_or_lobby.py).
