# Rhode Island campaign contributions (TAP dataset 455), December 2026: every row of the Board of Elections'
# contributions report, 2002 to 2026-12-01, except contributions with no contributor name (below). The report also
# lists refunds of contributions and loan repayments (trans_type "Expenditure", negative amounts); they are kept.
# Columns keep the earlier build's names. See ri_common.R.
#   Rscript state/ri/code/ri_contribs.R   (from the accountability_datacleaning root)
source(here::here("state", "ri", "code", "ri_common.R"))
out_dir <- dir_create(here("state", "ri", "contribs", "data", "clean"))
src <- c("contribution_id", "cont_desc", "incomplete_desc", "organization_name", "view_incomplete", "receipt_date",
         "deposit_date", "amount", "contrib_explanation", "mpfmatch_amount", "first_name", "last_name", "full_name",
         "address", "city_st_zip", "employer_name", "emp_address", "emp_city_st_zip", "receipt_desc", "begin_date",
         "end_date", "trans_type")
x <- read_raw("con", src)
setnames(x, "mpfmatch_amount", "mpf_match_amount"); src[src == "mpfmatch_amount"] <- "mpf_match_amount"
x[, incomplete_desc := na_blank(str_remove(gsub("\\s*<br>\\s*", "; ", incomplete_desc, ignore.case = TRUE), ";\\s*$"))]
for (j in c("receipt_date", "deposit_date", "begin_date", "end_date")) set(x, j = j, value = to_date(x[[j]]))
for (j in c("amount", "mpf_match_amount")) set(x, j = j, value = to_amount(x[[j]]))
cat("contribution_id values repeated:", sum(duplicated(x$contribution_id)), "(rows kept as published)\n")
print(x[, .N, keyby = .(trans_type, cont_desc)], nrows = 100)
# Contributions with no contributor name are left out: no letters in the name, a name that starts with "Anonymous",
# "Unitemized" or "Non-itemized", or a name made only of words like "aggregate", "various", "unknown" ("AGGREGATE,
# AGGREGATE", "various, Various", "Unknown, Unknown"). The list is printed.
UNNAMED <- regex("^\\W*(anonymous|unitemi[sz]ed|non-?itemi[sz]ed)\\b", ignore_case = TRUE)
GENERIC <- c("unknown", "unkown", "u", "various", "aggregate", "aggregated", "anonymous", "anon", "contribution",
             "contributions", "in", "kind", "expenditure", "individual", "individuals", "na", "none", "misc", "other")
only_generic <- function(v) vapply(str_split(tolower(fcoalesce(v, "")), "[^a-z]+"), function(w) {
  w <- w[w != ""]; length(w) > 0 && all(w %in% GENERIC) }, logical(1))
x[, name := fcoalesce(full_name, last_name, first_name)]
x[, noname := !grepl("[A-Za-z]", fcoalesce(name, "")) | str_detect(fcoalesce(name, ""), UNNAMED) | only_generic(name)]
cat("no contributor name, left out:", sum(x$noname), "\n")
print(x[noname == TRUE, .N, keyby = cont_desc])
print(x[noname == TRUE, .N, by = name][order(-N)], nrows = 300)
x <- x[noname == FALSE][, c("noname", "name") := NULL]
d <- setdiff(src, "contribution_id")
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
x[, na_flag := is.na(receipt_date) | is.na(amount) | is.na(organization_name)]
x[, receipt_year := year(receipt_date)]
clean_address(x, "address", "city_st_zip")
LAYOUT <- c(src, "na_flag", "dupe_flag", "receipt_year", "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "ri_contribs", out_dir, "receipt_date", "receipt_year")
