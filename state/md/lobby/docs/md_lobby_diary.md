# Maryland lobbying

December 2026.

Four files built from the Maryland State Ethics Commission's lobbying registration system: registrations, activity
reports, lobbyists' political contributions, and gifts, meals and events for officials. The older diaries in this
folder (`md_lob_reg`, `md_lob_exp_diary`, 2020) read the Commission's current-lobbyist list and an older registration
file; neither became a published file.

## Source

The Commission's [public access portal](https://lobby-ethics.maryland.gov/public_access) lists each report type by
lobbying year (Nov. 1 through Oct. 31), and each search has an Export link that returns a CSV. The portal offers
lobbying years 2022-23 through 2027-28. On Dec. 12, 2026, one export was taken for each of
eight report types and each lobbying year 2022-23 through 2026-27 (40 files, `data/raw/msec_2026-12-12/`,
`md_<kind>_<first year>.csv`):

| report type | kind | 2022-23 | 2023-24 | 2024-25 | 2025-26 | 2026-27 |
|---|---|---:|---:|---:|---:|---:|
| Lobbying Registrations | reg | 4,110 | 4,334 | 4,142 | 4,140 | 3,098 |
| Activity Reports | ar | 7,839 | 8,179 | 7,868 | 7,722 | 15 |
| Political Contributions | pc | 2,684 | 2,703 | 2,839 | 3,552 | 0 |
| Event Reports | er | 240 | 288 | 259 | 277 | 13 |
| Gift Reports - Employer Gifts over $75 | eg | 68 | 35 | 34 | 9 | 0 |
| Gift Reports - Employer Meals with Officials | em | 10 | 3 | 2 | 0 | 0 |
| Gift Reports - Personal Gifts over $75 | pg | 1 | 0 | 0 | 0 | 0 |
| Gift Reports - Personal Meals with Officials | pm | 0 | 0 | 0 | 2 | 0 |

No form ID appears in more than one lobbying year's file. The exports have no addresses.

## Reading

Every file is UTF-8 with a header row; every file of a kind has the same columns, and every row has the header's
field count. Every column was read as text and trimmed, and blanks are missing; values are otherwise as published.
Column names were put in snake case (`Lobbyist/Registrant` -> `lobbyist`, `Organization/Firm` -> `firm`).

- Registration and reporting periods ("11/01/24-10/31/25", "05/01/25 - 10/31/25") were split into `period_start`
  and `period_end`, written YYYY-MM-DD.
- Activity report amounts ("$1,234.56") were read as numbers; 3 amounts given as a bare "$" are blank.
- Event dates (MM/DD/YY) were written YYYY-MM-DD; gift and meal dates are already in that form.

## Rows and cleaning

Each file has `lobbying_year` (the export's lobbying year, "2022-23"), `year`, `na_flag` and `dupe_flag`.
`dupe_flag` marks every copy of a row identical in all published columns, form ID included. Dates outside the
lobbying year are as published.

### Registrations

One row per registration: a lobbyist, the firm, and the employer (the client) for a registration period. 19,824 rows;
1,336 lobbyists, 2,799 employers, 917 firms. `year` is the year of `period_start`. Four registrations have period
starts in 2002 or 2027 ("11/15/02-10/31/23", "03/06/02-10/31/26", "01/01/27-10/31/27", "01/14/27-01/14/27").
`na_flag` (no lobbyist or employer): 0. `dupe_flag`: 0.

| year | rows |
|---:|---:|
| 2002 | 2 |
| 2022 | 3,095 |
| 2023 | 4,284 |
| 2024 | 4,272 |
| 2025 | 4,111 |
| 2026 | 4,058 |
| 2027 | 2 |

### Activity reports

One row per activity report: a lobbyist's report for one employer for a half-year (Nov. 1 - Apr. 30, May 1 -
Oct. 31). Columns: `lobbyist_compensation`, 12 expense categories (staff, office, research, communications, witness
fees, other operating, sponsored events, tickets to events, meals and beverages at meetings, for speaking and for
officials, gifts) and `total_expenses`. 31,623 rows. `year` is the year of `period_start`. `na_flag` (no lobbyist,
employer or compensation): 0. `dupe_flag`: 0.

| year | reports | compensation ($) | total expenses ($) |
|---:|---:|---:|---:|
| 2022 | 3,092 | 38,018,067 | 41,743,534 |
| 2023 | 8,016 | 74,411,763 | 82,862,457 |
| 2024 | 8,116 | 78,067,758 | 87,430,761 |
| 2025 | 7,840 | 82,823,516 | 94,431,091 |
| 2026 | 4,559 | 39,840,796 | 45,354,971 |

### Political contributions

One row per contribution a lobbyist reported: the lobbyist, the recipient (a candidate or committee), the amount and
the half-year reporting period. The reports give no contribution dates; `year` is the year of `period_start`. 11,778
rows; 384 lobbyists, 2,035 recipients. `na_flag` (no lobbyist, recipient or amount): 11, all with no recipient and
an amount of 0. `dupe_flag`: 297 rows, repeated lines within a report.

| year | rows | amount ($) |
|---:|---:|---:|
| 2022 | 1,127 | 415,270 |
| 2023 | 3,127 | 1,248,113 |
| 2024 | 2,531 | 955,867 |
| 2025 | 3,209 | 1,287,683 |
| 2026 | 1,784 | 847,752 |

### Gifts, meals and events

The four gift reports and the event reports in one file. `report_type` says which: "Employer gift over $75",
"Employer meal with officials", "Personal gift over $75", "Personal meal with officials", "Event".

- Gifts and meals: the lobbyist, the recipient, the value, the date, the nature of the gift (gifts only), the
  recipient's role, the relationship, and the official's name and title.
- Events: the lobbyist, firm and employer, the event date, the total cost (in `value`), the groups invited (in
  `recipient`) and the sponsors.
- ";" between names in `recipient` (287 rows) and `sponsors` (267 rows) is written " ; ".

`year` is the year of the date. 1,241 rows. `na_flag` (no lobbyist, recipient, value or date): 3 (two events with no
groups invited; one employer gift with no recipient, date or value). `dupe_flag`: 0. One event is dated 2002-01-10.

| report type | rows | value ($) |
|---|---:|---:|
| Employer gift over $75 | 146 | 51,251 |
| Employer meal with officials | 15 | 1,041 |
| Personal gift over $75 | 1 | 250 |
| Personal meal with officials | 2 | 2,000 |
| Event | 1,077 | 10,899,156 |

## Result

In `data/clean/`, UTF-8:

| file | rows | columns |
|---|---:|---:|
| `md_lobby_reg_2022-2026.csv` | 19,824 | 11 |
| `md_lobby_activity_2022-2026.csv` | 31,623 | 25 |
| `md_lobby_contribs_2022-2026.csv` | 11,778 | 11 |
| `md_lobby_gifts_2022-2026.csv` | 1,241 | 18 |

Code: [`code/md_lobby.R`](../code/md_lobby.R).
