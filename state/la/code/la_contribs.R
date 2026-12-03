# Louisiana campaign contributions (TAP dataset 406), December 2026: every contribution in the Board of Ethics'
# contributions search, from the earliest (1997) to 2026-12-01, except contributions with no contributor name (below).
# Columns keep the earlier build's names. See la_common.R.
#   Rscript state/la/code/la_contribs.R   (from the accountability_datacleaning root)
source(here::here("state", "la", "code", "la_common.R"))
out_dir <- dir_create(here("state", "la", "contribs", "data", "clean"))
x <- read_raw("con", 17)
src <- c("filer_last_name", "filer_first_name", "report_code", "report_type", "report_number", "contributor_type_code",
         "contributor_name", "contributor_addr1", "contributor_addr2", "contributor_city", "contributor_state",
         "contributor_zip", "contribution_type", "contribution_description", "contribution_date", "contribution_amt",
         "contribution_designated_election_addition_info")
stopifnot(identical(names(x), src))
x[, contribution_date := to_date(contribution_date)]
x[, contribution_amt := to_amount(contribution_amt)]
print(x[, .N, keyby = contribution_type]); print(x[, .N, keyby = contributor_type_code])
# Contributions with no contributor name are left out (user 2026-11-28): a blank name, a name that starts with
# "Anonymous", "Unitemized" or "Non-itemized", or a name made only of words like "unknown", "various", "total",
# "contributions", "misc" ("UNKNOWN CONTRIBUTOR", "VARIOUS INDIVIDUALS", "TOTAL"). The list is printed.
UNNAMED <- regex("^\\W*(anonymous|unitemi[sz]ed|non-?itemi[sz]ed)\\b", ignore_case = TRUE)
GENERIC <- c("unknown", "person", "persons", "donor", "donors", "contributor", "contributors", "individual",
             "individuals", "na", "n", "a", "none", "various", "anonymous", "anon", "total", "totals", "contribution",
             "contributions", "receipt", "receipts", "misc", "miscellaneous", "itemized", "unitemized", "adj", "other")
only_generic <- function(v) vapply(str_split(tolower(fcoalesce(v, "")), "[^a-z]+"), function(w) {
  w <- w[w != ""]; length(w) > 0 && all(w %in% GENERIC) }, logical(1))
x[, noname := is.na(contributor_name) | str_detect(fcoalesce(contributor_name, ""), UNNAMED) | only_generic(contributor_name)]
cat("no contributor name, left out:", sum(x$noname), "\n")
print(x[noname == TRUE, .N, keyby = .(contribution_type, contributor_type_code)])
print(x[noname == TRUE & !is.na(contributor_name), .N, by = contributor_name][order(-N)], nrows = 300)
x <- x[noname == FALSE][, noname := NULL]
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
x[, filer := fcoalesce(filer_last_name, filer_first_name)]
x[, na_flag := is.na(contribution_date) | is.na(contribution_amt) | is.na(contributor_name) | is.na(filer)]
x[, contribution_year := year(contribution_date)]
clean_address(x, c("contributor_addr1", "contributor_addr2"), "contributor_city", "contributor_state", "contributor_zip")
LAYOUT <- c(src, "na_flag", "dupe_flag", "contribution_year", "addr_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "la_contribs", out_dir, "contribution_date", "contribution_year")
