# South Carolina campaign expenditures (TAP dataset 435), November 2026: every candidate expenditure in the State
# Ethics Commission's public search, 2000-2026, one row per expenditure ID. Columns keep the earlier build's names,
# except that the year is "year" and the normalized columns end in "_clean". See sc_common.R.
#   Rscript state/sc/code/sc_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "sc", "code", "sc_common.R"))
out_dir <- dir_create(here("state", "sc", "expends", "data", "clean"))
x <- read_raw("exp", "expId")
src <- c("candidate_filer_id", "credential_id", "campaign_id", "office", "candidate_name", "exp_date", "exp_id",
         "vendor_name", "amount", "address", "exp_desc")
setnames(x, c("candidateFilerId", "credentialId", "campaignId", "office", "candidateName", "expDate", "expId",
              "vendorName", "amount", "address", "expDesc"), src)
stopifnot(setequal(names(x), src))
x[, exp_date := to_date(exp_date)]
x[, amount := round(as.numeric(amount), 2)]
x[, dupe_flag := duplicated(x, by = setdiff(src, "exp_id")) | duplicated(x, by = setdiff(src, "exp_id"), fromLast = TRUE)]
clean_party(x, "address", "vendor")
x[, na_flag := is.na(exp_date) | is.na(amount) | is.na(vendor_name) | is.na(candidate_name)]
x[, year := year(exp_date)]
LAYOUT <- c(src, "vendor_street", "vendor_city", "vendor_state", "vendor_zip",
            "na_flag", "dupe_flag", "year", "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "sc_expends", out_dir, "exp_date")
