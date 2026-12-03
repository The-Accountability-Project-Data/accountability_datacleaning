# Louisiana campaign expenditures (TAP dataset 326), December 2026: every expenditure in the Board of Ethics'
# expenditures search, from the earliest to 2026-12-01. Columns keep the earlier build's names (prefixes "filer_",
# "report_", "recipient_", "expenditure_", "candidate_" and suffix "_name" dropped). The search notes that an
# expenditure may appear more than once; rows are kept as published. See la_common.R.
#   Rscript state/la/code/la_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "la", "code", "la_common.R"))
out_dir <- dir_create(here("state", "la", "expends", "data", "clean"))
x <- read_raw("exp", 16)
stopifnot(identical(names(x), c("filer_last_name", "filer_first_name", "report_code", "report_type", "report_number",
  "schedule", "recipient_name", "recipient_addr1", "recipient_addr2", "recipient_city", "recipient_state",
  "recipient_zip", "expenditure_description", "candidate_beneficiary", "expenditure_date", "expenditure_amt")))
src <- c("last", "first", "code", "type", "number", "schedule", "recipient", "addr1", "addr2", "city", "state", "zip",
         "description", "beneficiary", "date", "amount")
setnames(x, src)
x[, date := to_date(date)]
x[, amount := to_amount(amount)]
print(x[, .N, keyby = schedule])
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
x[, na_flag := is.na(date) | is.na(amount) | is.na(recipient) | is.na(fcoalesce(last, first))]
x[, year := year(date)]
clean_address(x, c("addr1", "addr2"), "city", "state", "zip")
LAYOUT <- c(src, "na_flag", "dupe_flag", "year", "addr_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "la_expends", out_dir, "date", "year")
