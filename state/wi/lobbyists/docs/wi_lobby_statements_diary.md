Wisconsin Lobbying Statements
================
December 2026

## Data

Wisconsin principals (the organizations that hire lobbyists) file a Statement of Lobbying Activities and
Expenditures with the Wisconsin Ethics Commission for each six-month period: P1 is January-June of a legislative
session's first year, P2 is July-December, and P3 and P4 are the same for the second year. The statements were
downloaded from the commission's Eye on Lobbying site (lobbying.wi.gov) on 2026-12-06 and 2026-12-07. One PDF
was downloaded per principal per period for every principal in each session's list, 2003-2004 to 2025-2026 (2025-2026
to P3): `data/raw/eol_2026-12-06/<session>/statements/<principal id>_<period>.pdf`, 37,970 statements. The site did
not serve one statement (2013REG, principal 5634, P2).

Code: `code/wi_lobby_common.R`, `code/wi_lobby_statements.R`; log beside them. Text was extracted with
`pdftotext -layout` (`data/text/<session>/`). Every statement was parsed.

| Session | Statements | Certified | Not certified, with amounts | Empty, left out |
|---|---|---|---|---|
| 2003REG | 2,860 | 1,388 | 38 | 1,434 |
| 2005REG | 3,056 | 2,799 | 52 | 205 |
| 2007REG | 3,148 | 2,941 | 38 | 169 |
| 2009REG | 3,144 | 2,973 | 1 | 170 |
| 2011REG | 3,068 | 2,920 | 1 | 147 |
| 2013REG | 2,983 | 2,835 | 1 | 147 |
| 2015REG | 3,164 | 3,018 | 2 | 144 |
| 2017REG | 3,184 | 3,010 | 1 | 173 |
| 2019REG | 3,272 | 3,020 | 9 | 243 |
| 2021REG | 3,424 | 3,191 | 2 | 231 |
| 2023REG | 3,628 | 3,357 | 6 | 265 |
| 2025REG | 3,039 | 2,650 | 8 | 381 |

## Statements

- A statement that is not certified ("This Principal Has Not Yet Certified Their Report") and reports nothing (every
  total zero) is empty and left out: 3,709 statements. Statements not certified that report amounts are kept with
  `certified` FALSE: 159.
- The site has few statements for 2003 P1 and P2. Most 2003REG statements for those periods are empty, so 2003 has
  58 statements. They are kept as published.
- Through 2017REG, a statement lists lobbyists under "Contract Lobbyists" and "In-House Lobbyists". From 2019REG
  there is one "Lobbyists" section. Lobbyists are grouped by firm or employer, and a firm line carries dollars
  reported for the firm rather than for its lobbyists.
- Amounts in parentheses are negative.
- "Payments to Officials" is either one amount or a list of officials, each with an amount. Where the officials are
  listed, each one is a row of the payments file: 489 rows in 159 statements, $89,611.36.
- From 2019REG, the travel line "a) Lobbyist Employees" repeats the lobbyists' dollars and is not part of the
  statement's total. `travel_lobbyist_employees` is blank for those sessions (12,243 statements).
- In every statement, each lobbyist section's lines add up to the section's total, and the statement's total equals
  the sum of its parts.

## Payments file

`data/clean/wi_lobby_payments_2003-2026.csv`: 111,109 rows, 38 columns, UTF-8. There is one row per line of a
statement's lobbyist section, plus one per listed official:

| line_type | lobbyist_section | Rows |
|---|---|---|
| lobbyist | Contract Lobbyists | 30,778 |
| lobbyist | In-House Lobbyists | 17,169 |
| lobbyist | Lobbyists | 26,387 |
| firm | Contract Lobbyists | 19,626 |
| firm | Lobbyists | 16,660 |
| official | Payments to Officials | 489 |

- A lobbyist line has hours spent communicating, other hours and dollars. A firm line or an official's row has
  dollars only. Lines with zero hours and $0 are kept.
- `payee_name` is the lobbyist, the official or, failing both, the firm. `firm` is the firm or employer the
  lobbyist is listed under.
- `lobbyist_id`: matched by name, taking only a unique match, in this order:
  1. the full name among the lobbyists the principal authorized that session (from the lobbyists' pages; see
     `wi_lobby_diary.md`);
  2. first and last name among those lobbyists;
  3. the full name in the session's lobbyist list;
  4. first and last name in the session's lobbyist list.

  `lobbyist_id_match` records the step. 841 of 74,334 lobbyist lines have no ID.
- The principal's address comes from the session's Principals export, by principal ID. 984 statements' principals
  are not in the export and have no address. The lobbyist's address comes from the lobbyist's page.
- `dupe_flag`: 78 rows identical to another row of the same statement, kept.

## Statement totals file

`data/clean/wi_lobby_statement_totals_2003-2026.csv`: 34,261 rows, 53 columns, UTF-8, one row per statement. It
contains:

- hours and dollars for lobbyists, both overall and by section;
- non-lobbyist employees;
- fringe benefits, overhead and payments to officials;
- travel for lobbyist and non-lobbyist employees, other expenses, and the total;
- the allocation of lobbying effort, as percentages for the six categories, and the subjects listed (`subjects`);
- comments, and the certification date.

## Columns added

- `session` ("2025REG"), `session_years` ("2025-2026"), `period` (P1-P4), `period_label` as printed
  ("January-June 2025"), `period_start`, `period_end`.
- `year`: the period's year.
- Addresses are normalized with campfin. Cities are swapped for the ZIP code's city where the name is an abbreviation
  or one letter off.

| year | statements | principals | total dollars |
|---|---|---|---|
| 2003 | 58 | 58 | 1,408,533 |
| 2004 | 1,368 | 695 | 22,287,719 |
| 2005 | 1,370 | 714 | 31,229,261 |
| 2006 | 1,481 | 751 | 26,565,895 |
| 2007 | 1,432 | 745 | 34,364,167 |
| 2008 | 1,547 | 780 | 28,107,338 |
| 2009 | 1,434 | 736 | 35,438,477 |
| 2010 | 1,540 | 777 | 29,206,842 |
| 2011 | 1,429 | 734 | 37,990,961 |
| 2012 | 1,492 | 764 | 24,464,866 |
| 2013 | 1,374 | 709 | 31,543,083 |
| 2014 | 1,462 | 742 | 23,380,506 |
| 2015 | 1,481 | 763 | 32,723,177 |
| 2016 | 1,539 | 782 | 28,545,625 |
| 2017 | 1,441 | 747 | 35,631,192 |
| 2018 | 1,570 | 792 | 32,187,887 |
| 2019 | 1,472 | 755 | 34,069,407 |
| 2020 | 1,557 | 796 | 29,290,420 |
| 2021 | 1,546 | 792 | 34,600,317 |
| 2022 | 1,647 | 834 | 31,875,295 |
| 2023 | 1,625 | 840 | 38,419,784 |
| 2024 | 1,738 | 885 | 35,628,941 |
| 2025 | 1,735 | 906 | 46,988,593 |
| 2026 | 923 | 923 | 22,895,389 |
