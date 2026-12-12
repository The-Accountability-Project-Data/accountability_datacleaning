Colorado Lobbyist Income
================
December 2026

## Data

Income Colorado professional lobbyists reported receiving from their clients, from the Colorado Secretary of State's
Professional Lobbyist Income table on data.colorado.gov (Socrata id dxfk-9ifj), downloaded 2026-12-05
(`data/raw/cosos_2026-12-05/co_lobby_income.csv`, 346,585 rows, equal to the API count). Lobbyists report monthly;
each row is an amount a client paid a lobbyist, with the date received, the report month and due date, and the
fiscal year (July to June), 1995-96 to 2026-27.

Also used: the Professional Lobbyist Directory (yk7f-aegj, 5,789 rows) and Clients (vp65-spyn, 104,238 rows) tables,
downloaded the same day. Code: `code/co_lobby_common.R`, `code/co_lobby_income.R`; log beside them.

## Reading

All columns read as text, trimmed, blanks made missing; values as published. `income_amount` numeric (one row has
no amount; 12,812 are 0). `date_income_received` and `report_due_date` ISO. 5,983 rows have no date received; 1,567
have a date outside the fiscal year's two calendar years (as early as 0001 and as late as 3500), kept as published.

## Columns added

- `year`: year of the report due date (as in dataset 245, Colorado lobbying expenditures).
- Lobbyist: `lobbyist_last_name` / `lobbyist_first_name` from the name parts; firms have none, and their name
  (`lobbyistName`) is in `lobbyist_last_name`. Address, phone, middle name and suffix from the directory by primary
  lobbyist ID (the directory's current address).
- Client: the income table has the client's ZIP only (`client_zip_income`). The address is taken from the clients
  table where exactly one address is listed for the same annual registration ID and client name
  (`client_address_source` "clients table"): 344,318 rows. Its ZIP agrees with the income table's ZIP in every row.
- Addresses normalized with campfin into `*_address_norm`, `*_city_clean` (swapped for the ZIP code's city where an
  abbreviation or one letter off), `*_state_clean`, `*_zip5` (the client's from the income table where no address
  was found).
- `na_flag`: 5,985 rows with no lobbyist, client, amount or date received. `dupe_flag`: 2,487 rows identical to
  another in every column, kept.

## Result

`co_lobby_income_1995-2027.csv`: 346,585 rows, 39 columns, UTF-8. Two rows have a report due date in 2027.

| year | rows | amount | lobbyists | clients |
|---|---|---|---|---|
| 1995 | 3,048 | $4,952,386 | 198 | 333 |
| 2000 | 8,628 | $15,275,317 | 621 | 1,112 |
| 2010 | 11,140 | $31,259,834 | 509 | 1,186 |
| 2020 | 13,796 | $52,506,385 | 646 | 1,501 |
| 2025 | 18,900 | $84,186,355 | 879 | 1,877 |
| 2026 | 17,374 | $84,133,724 | 857 | 1,898 |
