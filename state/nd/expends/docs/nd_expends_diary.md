North Dakota Expenditures
================
December 2026

## Project

The Accountability Project is an effort to cut across data silos and give journalists, policy professionals,
activists, and the public at large a simple way to search across huge volumes of public data about people and
organizations.

## Source

North Dakota Secretary of State, Campaign Finance Reporting System (CFRS), <https://cfrs.sos.nd.gov>, Access Reports >
Data Downloads: one Expenditures file per transaction year, downloaded December 1, 2026
(`Expenditure_2025_<stamp>.csv`, `Expenditure_2026_<stamp>.csv`). CFRS holds reports from the 2025 year-end reports
on. Reports filed in 2024 and earlier are in the Secretary of State's older Campaign Finance Archive
(<https://cf.sos.nd.gov/search/cfsearch.aspx>), which offers no bulk download; they are not included. The state plans
to move five years of earlier data into CFRS by January 2028.

## Reading

The files have 12 columns and a header row; values are not quoted. Fourteen lines have a 13th field: each has a comma
inside the recipient address ("1515 Burnt Burnt Boat Drive Suite C, Box 112 Bismarck ND 58503"), and the two address
pieces are joined back with a comma; these rows have `rejoined` TRUE. Every column is read as text, and an empty value
is read as missing. Letter case and everything else are kept as published. Column names are in snake case.
`transaction_amount` becomes a number; `transaction_date` and `filed_date` are YYYY-MM-DD.

## Rows

2,918 rows, all transaction type "Expenditures": 1,097 dated 2025 and 1,821 dated 2026 (to September 24, 2026).
Expenditure type: Itemized - greater than \$200 2,013; Monetary 562; Lumpsum - \$200 or less 201; Itemized - greater
than \$100 102; Lumpsum - \$100 or less 40.

832 rows have no recipient: the 562 Monetary rows (dated December 31, with a purpose -- Miscellaneous, Operations,
Advertising, Travel, Campaign Loan Repayment -- and no recipient), the 241 Lumpsum rows, and 29 itemized rows to a
recipient of type Federal PAC with no name. All rows are kept.

## Cleaning

`recipient_address` ("street   City ST ZIP  ") is kept and split into `recipient_street`, `recipient_city`,
`recipient_state` and `recipient_zip`: state and ZIP code from its end; the city is what follows the last run of two
or more spaces before them, or, where there is none, the ZIP code's city when the address ends with it. These are
normalized into `address_clean`, `city_clean`, `state_clean` and `zip_clean`. 1,987 rows have an address; all split.
`na_flag` on `transaction_date`, `transaction_amount`, `recipient_name` and the committee or candidate name.
`dupe_flag` on every published column, all copies flagged. `year` is the year of `transaction_date`. The code is in
`state/nd/code/`: `nd_common.R`, `nd_expends.R`.

## Result

`nd_expends_2025-2026.csv`: 2,918 rows, 24 columns, UTF-8, dated 2025-01-01 to 2026-09-24. `na_flag` 832 rows;
`dupe_flag` 110 rows; `rejoined` 14 rows.
