# Kentucky campaign expenditures (TAP dataset 490), November 2026: every expenditure in the KREF public search's
# monthly exports, January 2011 to November 2026. Columns keep the 2023 expenditures build's names. The export has
# no payee address. See ky_common.R.
#   Rscript state/ky/code/ky_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "ky", "code", "ky_common.R"))
out_dir <- dir_create(here("state", "ky", "expends", "data", "clean"))
x <- read_raw("exp")
src <- c("recipient_last_name", "recipient_first_name", "organization_name", "purpose", "occupation",
         "disbursement_code", "disbursement_amount", "disbursement_date", "from_candidate_first_name",
         "from_candidate_last_name", "from_organization_name", "statement_type", "office_sought", "election_date",
         "election_type", "is_independent_expenditure")
stopifnot(setequal(setdiff(names(x), "raw_file"), src))
cat("rows repeated in two monthly files:", sum(duplicated(x, by = src) & !duplicated(x, by = c(src, "raw_file"))), "\n")
x[, disbursement_date := to_date(disbursement_date)]; x[, election_date := to_date(election_date)]
x[, disbursement_amount := to_amount(disbursement_amount)]
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
x[, to_any := fcoalesce(organization_name, na_blank(str_squish(paste(fcoalesce(recipient_first_name, ""), fcoalesce(recipient_last_name, "")))))]
x[, from_any := fcoalesce(from_organization_name, na_blank(str_squish(paste(fcoalesce(from_candidate_first_name, ""), fcoalesce(from_candidate_last_name, "")))))]
print(x[, .N, keyby = disbursement_code]); print(x[, .N, keyby = is_independent_expenditure])
x[, na_flag := is.na(disbursement_date) | is.na(disbursement_amount) | is.na(to_any) | is.na(from_any)]
cat("no payee name:", sum(is.na(x$to_any)), " no payer name:", sum(is.na(x$from_any)), "\n")
x[, year := year(disbursement_date)]
LAYOUT <- c(src, "na_flag", "dupe_flag", "year")
write_build(x, LAYOUT, "ky_expends", out_dir, "disbursement_date")
