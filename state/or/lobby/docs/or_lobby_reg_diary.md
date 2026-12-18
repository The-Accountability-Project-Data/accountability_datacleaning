# Oregon lobbyist registrations

December 2026.

One file of lobbyist registrations from the Oregon Government Ethics Commission's Electronic Filing System (EFS),
registration periods 2014-2015 through 2026-2027. The older diary in this folder (`or_lobby_diary`, 2020) read a
student download of the registration list; it did not become a published file.

## Source

The EFS [Records page](https://apps.oregon.gov/OGEC/EFS/Records) searches registrations by period. One search was
made for each two-year registration period 2014-2015 through 2026-2027 (report type Registrations, filer type
Lobbyist, no name), and each search's "Export to CSV" was saved on Dec. 14, 2026: 7 files,
`data/raw/ogec_2026-12-14/or_reg_<period>.csv`. Each file's row count equals the count the search reported.

| registration period | rows |
|---|---:|
| 2014-2015 | 18 |
| 2016-2017 | 3,243 |
| 2018-2019 | 3,603 |
| 2020-2021 | 4,488 |
| 2022-2023 | 4,651 |
| 2024-2025 | 5,173 |
| 2026-2027 | 3,688 |

The same page's Expenditures search lists every lobbyist and every client (employer) that filed an expenditure
report, by year, with its EFS filer ID. Those lists, for lobbyists and for clients, each year 2014-2026, were saved
the same day (`or_lobby_filers_20261214.json`): 2,228 lobbyist filer IDs and 2,131 client filer IDs.

The export has no addresses and no filer IDs. Each filer's EFS profile page (`Records/GetUserProfile`) gives its
address, and a client's contact name and title. All 4,359 profiles were fetched Dec. 14-15, 2026, with the
expenditure reports ([`or_lobby_exp_diary`](or_lobby_exp_diary.md)). They were read into
`data/raw/efs_2026-12-15/lobbyist_profiles.csv` and `client_profiles.csv` by
[`code/scrape_or_lobby.py`](../code/scrape_or_lobby.py) and [`code/parse_or_lobby.py`](../code/parse_or_lobby.py).

## Reading

Every file is UTF-8 with the same six columns: Registration Period, Last Name, First Name, Business Name,
Registration Status, Registration Date. Every column was read as text and trimmed; blanks are missing; values are
otherwise as published. Column names were put in snake case. `registration_date` (M/D/YYYY) was written YYYY-MM-DD.

## Rows

One row per registration as exported: a lobbyist, the client (`business_name`) and the registration period, with
the registration's status. 24,864 rows; 2,340 lobbyist names and 3,043 client names. No rows were dropped.

| period | Active | Cancelled | Declined | Expired | Pending | Terminated | Unconfirmed |
|---|---:|---:|---:|---:|---:|---:|---:|
| 2014-2015 | 0 | 0 | 2 | 10 | 0 | 4 | 2 |
| 2016-2017 | 0 | 238 | 30 | 1,976 | 0 | 764 | 235 |
| 2018-2019 | 0 | 219 | 13 | 2,443 | 0 | 788 | 140 |
| 2020-2021 | 0 | 168 | 21 | 2,534 | 0 | 1,050 | 715 |
| 2022-2023 | 1 | 172 | 23 | 2,796 | 0 | 1,024 | 635 |
| 2024-2025 | 1 | 154 | 30 | 2,939 | 0 | 1,319 | 730 |
| 2026-2027 | 2,702 | 88 | 14 | 0 | 21 | 421 | 442 |

4,027 registrations have no registration date: 2,899 Unconfirmed, 1,039 Cancelled, 68 Terminated and 21 Pending.
597 dated registrations fall outside their registration period, 557 of them 2016-2017 registrations dated in 2015;
one 2024-2025 registration is dated in 2028. The dates are as published.

## Cleaning

- `lobbyist_name`: first name and last name joined.
- `lobbyist_filer_id`: the EFS filer ID from the lobbyist list where the registration's last and first name (case
  ignored) belong to one filer ID (24,279 rows), or, where they belong to several, to the one filer ID listed in a
  year of the registration period (158 rows). 202 rows have a name not in the list and 225 a name with several filer
  IDs; they have none. 24,437 of 24,864 rows have one.
- `client_filer_id`: the same, by `business_name` (case and spacing ignored) and the client list: 23,073 by name,
  150 by name and period; 1,598 rows have a name not in the list and 43 a name with several filer IDs. 23,223 of
  24,864 rows have one.
- `lobbyist_profile_url`, `client_profile_url`: the EFS profile page of that filer ID.
- Addresses from the profile page of `lobbyist_filer_id` and `client_filer_id`: street (`*_address`), and the
  profile's "City, State, Zip Code" split into `*_city`, `*_state` and `*_zip` (2,226 of 2,228 lobbyist and 2,128 of
  2,131 client values parsed; the others stay whole in `*_city`; a blank ZIP extension "-____" is dropped). `*_clean`
  versions: street normalized, ZIP to five digits, state abbreviated, city normalized and checked against the ZIP.
  24,430 rows have a lobbyist address and 23,216 a client address. The client's contact name and title are in
  `client_contact_name` and `client_contact_title`.
- `year`: the year of `registration_date`; with no date, the first year of the registration period.
- `na_flag`: no lobbyist last name or no client name. 6 rows, all with no client name.
- `dupe_flag`: every copy of a row identical in all six published columns. 281 rows.

| year | rows | lobbyists | clients |
|---:|---:|---:|---:|
| 2014 | 13 | 12 | 13 |
| 2015 | 562 | 230 | 334 |
| 2016 | 2,040 | 481 | 876 |
| 2017 | 639 | 253 | 392 |
| 2018 | 2,874 | 830 | 1,166 |
| 2019 | 727 | 338 | 415 |
| 2020 | 3,647 | 1,026 | 1,323 |
| 2021 | 835 | 343 | 470 |
| 2022 | 3,799 | 1,012 | 1,340 |
| 2023 | 852 | 410 | 452 |
| 2024 | 4,330 | 1,082 | 1,402 |
| 2025 | 848 | 414 | 481 |
| 2026 | 3,697 | 1,026 | 1,317 |
| 2028 | 1 | 1 | 1 |

## Result

`data/clean/or_lobby_reg_2015-2026.csv`: 24,864 rows, 32 columns, UTF-8.

| column | definition |
|---|---|
| `registration_period` | the two-year registration period |
| `last_name`, `first_name` | the lobbyist |
| `business_name` | the client (employer) |
| `registration_status` | Active, Cancelled, Declined, Expired, Pending, Terminated or Unconfirmed |
| `registration_date` | the registration date |
| `lobbyist_name` | first and last name |
| `lobbyist_filer_id`, `client_filer_id` | EFS filer IDs |
| `lobbyist_profile_url`, `client_profile_url` | EFS profile pages |
| `lobbyist_address` .. `lobbyist_zip_clean` | the lobbyist's profile address, as published and clean |
| `client_contact_name`, `client_contact_title` | the client profile's contact |
| `client_address` .. `client_zip_clean` | the client's profile address, as published and clean |
| `year` | the year of the registration date, else of the period's start |
| `na_flag`, `dupe_flag` | see Cleaning |

Code: [`code/or_lobby_reg.R`](../code/or_lobby_reg.R), with [`code/or_lobby_common.R`](../code/or_lobby_common.R).
