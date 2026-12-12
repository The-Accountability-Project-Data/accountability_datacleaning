# Nevada Lobbyist Registrations

## Update: December 2026

### Source
The Nevada Legislature's Legislative Counsel Bureau publishes lobbyist registrations by session at
<https://www.leg.state.nv.us/Lobbyist/Report>. Pages were saved on 2026-12-10:

- "Lobbyist and Clients" for each session: every registered lobbyist (ID, name, address, status, email and phone,
  date ceased lobbying, revoked) with the clients represented (name, street, city and ZIP).
- "Clients" for each regular and special session: each client's address and phone. It gives the client's state for
  2017, 2019, 2025 and 2027.

Each page carries its full table as JSON, which was saved as published. Sessions with lobbyists listed: the 79th
(2017) through 84th (2027) regular sessions, the 33rd (2021) and 36th (2025) special sessions, and the 2023 and 2025
interims. The 2015 session and the 30th, 31st, 32nd, 34th and 35th special sessions list none. The 2021 interim page
returned a server error.

The site's lobbyist expenditure pages report "No Expenditures Reported" or "Report Not Submitted" for every lobbyist
and month, and the monthly totals page has category totals only, so no expenditures are included.

### Rows
One row per session, lobbyist and client: 27,608 rows. 240 lobbyists list no client; they are kept with `na_flag`.

| Year | Session | Rows | Lobbyists | Clients |
|---|---|---:|---:|---:|
| 2017 | 79th regular | 3,534 | 1,048 | 1,283 |
| 2019 | 80th regular | 4,273 | 1,204 | 1,324 |
| 2021 | 33rd special | 263 | 70 | 126 |
| 2021 | 81st regular | 3,341 | 705 | 984 |
| 2023 | 82nd regular | 4,912 | 1,103 | 1,275 |
| 2023 | 2023 interim | 2,093 | 590 | 781 |
| 2025 | 36th special | 1,119 | 227 | 437 |
| 2025 | 83rd regular | 4,903 | 1,151 | 1,371 |
| 2025 | 2025 interim | 3,043 | 608 | 1,069 |
| 2027 | 84th regular | 127 | 77 | 108 |

### Reading
- The lobbyist's address block was split into street, city, state and ZIP; some give no state, and a few give only
  the ZIP.
- Each client entry ("Client, street, City ZIP") was split at its last comma. Clients marked "previously represented"
  are flagged in `previously_represented`.
- The client's state and phone come from the session's Clients page, matched by session, client name and ZIP. The
  2021 and 2023 Clients pages and the interims give no state.
- An interim page's own session is used for `session` (its records name the preceding regular session).
- HTML entities were decoded. Values are otherwise as published.

### Cleaning
- `year` is the session's year; for an interim, its first year.
- `session_type`: Regular, Special or Interim.
- Addresses were normalized with campfin into `*_address_clean`, `*_city_clean`, `*_state_clean` and `*_zip_clean`.
- `dupe_flag` marks 2 rows identical in every published column. `na_flag` marks 240 rows with no client.

### Result
`nv_lobby_reg_2017-2027.csv`: 27,608 rows, 33 columns, UTF-8. Code: `state/nv/lobby/code/nv_lobby_reg.R` (log
`nv_lobby_reg.log`).
