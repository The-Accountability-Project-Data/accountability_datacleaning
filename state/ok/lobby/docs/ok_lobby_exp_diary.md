# Oklahoma Lobbyist Expenditures

## Update: December 2026

### Source
The Oklahoma Ethics Commission publishes lobbyist expenditures from its Guardian electronic reporting system as
yearly bulk files at <https://guardian.ok.gov/PublicSite/DataDownload.aspx>: `<year>_LobbyistExpenditures.csv.zip`,
with a file layout (`OKLobbyistExpendituresFileLayout.pdf`). Files for 2014 through 2026 were downloaded on
2026-12-10. The 2014 file has a header only.

Each row is an itemized expenditure by a registered lobbyist for a state officer or employee or a family member: the
lobbyist, the expenditure type and date, the cost, meal type, explanation, the recipient (name, type, title,
agency, relationship), the principal and its share of the cost when given, and the caucus, committee or event
location for event expenditures. The files have no addresses.

### Reading
- The files are windows-1252; they were converted to UTF-8.
- Every year's file has the same 28 columns, and Expenditure ID is unique across all files.
- Dates as YYYY-MM-DD. All dates fall in their file's year.

### Rows
87,931 rows, all kept as published.
- **Offsets**: when a filed item is updated, the system adds a negative row with the explanation "Offset due to update
  of filed item". The offset has its own ID and no link to the item it cancels. 2,830 offsets are kept and flagged
  in `offset` (one has a zero amount).
- 1,768 rows have no recipient name (`na_flag`). 373 rows are identical to another in every published column except
  the ID (`dupe_flag`).

| Year | Rows | Lobbyists | Net amount |
|---|---:|---:|---:|
| 2015 | 7,008 | 223 | $385,351 |
| 2016 | 7,322 | 216 | $414,654 |
| 2017 | 7,774 | 243 | $541,395 |
| 2018 | 6,167 | 231 | $433,463 |
| 2019 | 9,846 | 256 | $618,473 |
| 2020 | 4,292 | 190 | $350,214 |
| 2021 | 7,457 | 208 | $381,728 |
| 2022 | 7,959 | 231 | $477,183 |
| 2023 | 7,961 | 244 | $555,850 |
| 2024 | 7,828 | 255 | $624,037 |
| 2025 | 8,866 | 254 | $622,294 |
| 2026 | 5,451 | 211 | $377,315 |

Expenditure types: meals and other food and beverage (83,057), gifts to state officers or employees (2,358), caucus
events (1,047), plaques or similar gifts (670), events to which all legislators are invited (549), gifts to family
members (88), out-of-state events (84), committee or subcommittee events (78).

### Cleaning
- `lobbyist_name` and `recipient_name` join the name parts.
- `year` is the year of the expenditure date.

### Result
`ok_lobby_exp_2015-2026.csv`: 87,931 rows, 34 columns, UTF-8. Code: `state/ok/lobby/code/ok_lobby_exp.R` (log
`ok_lobby_exp.log`).
