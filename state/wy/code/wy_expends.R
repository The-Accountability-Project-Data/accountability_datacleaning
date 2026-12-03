# Wyoming campaign expenditures (TAP dataset 124), November 2026: every expenditure in the WYCFIS public search,
# 2008 to November 2026. Columns keep the 2023 build's names. See wy_common.R.
#   Rscript state/wy/code/wy_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "wy", "code", "wy_common.R"))
out_dir <- dir_create(here("state", "wy", "expends", "data", "clean"))
x <- read_raw("exp")
src <- c("filer_type", "filer_name", "payee", "purpose", "date", "city_state_zip", "filing_status", "amount")
stopifnot(setequal(setdiff(names(x), "raw_file"), src))
print(x[, .N, keyby = filing_status]); print(x[, .N, keyby = filer_type])
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
x[, date := to_date(date)]; x[, amount := to_amount(amount)]
x[, na_flag := is.na(date) | is.na(amount) | is.na(payee) | is.na(filer_name)]
cat("no payee:", sum(is.na(x$payee)), " no filer:", sum(is.na(x$filer_name)), "\n")
x[, year := year(date)]
clean_csz(x, "city_state_zip")
LAYOUT <- c(src, "na_flag", "dupe_flag", "year", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "wy_expends", out_dir, "date")
