# District of Columbia lobbying compensation

December 2026.

## Data

The DC Board of Ethics and Government Accountability (BEGA) runs the lobbyist registration and reporting system.
Its public search, [efiler.bega.dc.gov/LRRSearch](https://efiler.bega.dc.gov/LRRSearch), is backed by an API that
returns every record of a kind filed for a year. Two kinds were read for each filing year 2017-2026 on Dec. 9, 2026
(`data/raw/bega_2026-12-09/`): "compensation" (registrant,
client, person compensated, amount, matters, initial date, filing date) and "employee" (the same rows, with that
person's name, email and address). The system starts in 2018; 2017 has one record. Registrations and activity reports
from before mid-2018, and paper filings, are not in the search.

The build is `code/dc_lobby_comp.R` (log `code/dc_lobby_comp.log`).

## Wrangle

- One row per report and person compensated. The registrant is the lobbying firm, or the organization lobbying for
  itself; the API calls it "lobbyist". The person compensated is usually an individual lobbyist; when a registrant
  lists an outside firm's lobbyist, the name is given as "Name/Firm", and the firm is kept in `lobbyist_firm`
  (otherwise `lobbyist_firm` is the registrant).
- Each row keeps the registration, client and report IDs and the report kind (registration or activity report).
- `amount_raw` is the amount as published. `amount` is the number, for amounts written in a standard form; 22 amounts
  such as "22066,500", "40,0000" and "2, 620.01" are kept only in `amount_raw`.
- The lobbyist's address (published for 8,512 rows) was split into street, city, state and ZIP: the city is the
  longest run of one to three words before the comma that is a city of that ZIP code, or the text after the two
  spaces the source usually puts before the city. 70 addresses do not split. Normalized columns (`*_clean`, `zip5`)
  were added with `campfin`.
- Dates are written YYYY-MM-DD. `year` is the filing year.
- `dupe_flag` marks 341 rows identical in every published field.

## Export

`data/clean/dc_lobby_comp_2017-2026.csv`: 23,607 rows, 28 columns, UTF-8.

| year | rows | registrants | clients | lobbyists | rows with an amount | amount ($) |
|---:|---:|---:|---:|---:|---:|---:|
| 2017 | 1 | 1 | 1 | 1 | 0 | 0 |
| 2018 | 595 | 270 | 322 | 346 | 452 | 5,807,176 |
| 2019 | 2,788 | 351 | 402 | 530 | 1,955 | 17,963,928 |
| 2020 | 3,048 | 342 | 410 | 534 | 2,021 | 17,787,338 |
| 2021 | 3,051 | 344 | 420 | 532 | 2,094 | 20,995,766 |
| 2022 | 3,059 | 352 | 432 | 547 | 2,149 | 26,192,428 |
| 2023 | 2,744 | 318 | 395 | 501 | 1,788 | 17,165,050 |
| 2024 | 2,661 | 311 | 378 | 512 | 1,725 | 15,486,971 |
| 2025 | 3,121 | 348 | 407 | 531 | 2,033 | 22,708,266 |
| 2026 | 2,539 | 352 | 428 | 551 | 1,734 | 20,654,536 |
