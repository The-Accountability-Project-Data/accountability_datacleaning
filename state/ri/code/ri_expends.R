# Rhode Island campaign expenditures (TAP dataset 127), December 2026: every row of the Board of Elections'
# expenditures report, 2002 to 2026-12-01. Columns keep the earlier build's names. See ri_common.R.
#   Rscript state/ri/code/ri_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "ri", "code", "ri_common.R"))
out_dir <- dir_create(here("state", "ri", "expends", "data", "clean"))
src <- c("organization_name", "expenditure_id", "disb_desc", "exp_desc", "exp_pmt_desc", "incomplete_desc",
         "view_incomplete", "exp_date", "pmt_date", "amount", "full_name", "address", "city_st_zip", "receipt_desc",
         "expenditure_code_id", "begin_date", "end_date", "mpfused", "osap", "zeroed_by_cf7", "ricf7_filing_id")
x <- read_raw("exp", src)
setnames(x, c("mpfused", "ricf7_filing_id"), c("mpf_used", "ricf7filing_id"))
src[src == "mpfused"] <- "mpf_used"; src[src == "ricf7_filing_id"] <- "ricf7filing_id"
x[, incomplete_desc := na_blank(str_remove(gsub("\\s*<br>\\s*", "; ", incomplete_desc, ignore.case = TRUE), ";\\s*$"))]
for (j in c("exp_date", "pmt_date", "begin_date", "end_date")) set(x, j = j, value = to_date(x[[j]]))
for (j in c("amount", "osap")) set(x, j = j, value = to_amount(x[[j]]))
cat("expenditure_id values repeated:", sum(duplicated(x$expenditure_id)), "(rows kept as published)\n")
print(x[, .N, keyby = .(disb_desc, zeroed_by_cf7)], nrows = 100)
d <- setdiff(src, "expenditure_id")
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
x[, na_flag := is.na(exp_date) | is.na(amount) | is.na(full_name) | is.na(organization_name)]
x[, exp_year := year(exp_date)]
clean_address(x, "address", "city_st_zip")
LAYOUT <- c(src, "na_flag", "dupe_flag", "exp_year", "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "ri_expends", out_dir, "exp_date", "exp_year")
