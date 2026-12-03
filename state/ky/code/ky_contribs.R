# Kentucky campaign contributions (TAP dataset 54), November 2026: every contribution in the KREF public search's
# monthly exports, January 2011 to November 2026, except contributions with no contributor name (below). Columns
# keep the earlier build's names. See ky_common.R.
#   Rscript state/ky/code/ky_contribs.R   (from the accountability_datacleaning root)
source(here::here("state", "ky", "code", "ky_common.R"))
out_dir <- dir_create(here("state", "ky", "contribs", "data", "clean"))
x <- read_raw("con")
src <- c("to_organization", "from_organization_name", "contributor_last_name", "contributor_first_name",
         "recipient_last_name", "recipient_first_name", "office_sought", "location", "election_date", "election_type",
         "exemption_status", "othertext", "address_1", "address_2", "city", "state", "zip", "amount",
         "contribution_type", "contribution_mode", "occupation", "other_occupation", "employer", "spouse_prefix",
         "spouse_last_name", "spouse_first_name", "spouse_middle_initial", "spouse_suffix", "spouse_occupation",
         "spouse_employer", "number_of_contributors", "in_kind_description", "receipt_date", "statement_type")
stopifnot(setequal(setdiff(names(x), "raw_file"), src))
# the earlier build's names
setnames(x, c("othertext", "address_1", "address_2", "in_kind_description"), c("other_text", "address1", "address2", "inkind_description"))
src <- names(x)[names(x) != "raw_file"]
cat("rows repeated in two monthly files:", sum(duplicated(x, by = src) & duplicated(x, by = c(src, "raw_file")) == FALSE), "\n")
x[, receipt_date := to_date(receipt_date)]; x[, election_date := to_date(election_date)]
x[, amount := to_amount(amount)]
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
x[, from_any := fcoalesce(from_organization_name, na_blank(str_squish(paste(fcoalesce(contributor_first_name, ""), fcoalesce(contributor_last_name, "")))))]
x[, to_any := fcoalesce(to_organization, na_blank(str_squish(paste(fcoalesce(recipient_first_name, ""), fcoalesce(recipient_last_name, "")))))]
print(x[, .N, keyby = contribution_type])
# Contributions with no contributor name are left out (user 2026-11-28): a blank name, a report total ("TOTAL",
# "TOTAL RECEIPTS" ...), or a name that only says the contributors are not named ("Unitemized ...", "Various ...",
# "Anonymous", "Unknown Unknown" ...), EXCEPT the candidate's own money (CANDIDATE, CANDIDATE_DEBT_ASSUMPTION), where
# the giver is the named recipient. The list is printed.
UNNAMED <- regex(paste0("^\\W*(total|unitemi[sz]ed|non-?itemi[sz]ed|not itemi[sz]ed|various|anonymous|misc\\.?|",
                        "miscellaneous)\\b|\\bvarious (individuals|contributors|donors|people|persons|unknown)\\b|",
                        "\\bunitemi[sz]ed\\b"), ignore_case = TRUE)
GENERIC <- c("unknown", "person", "persons", "donor", "donors", "contributor", "contributors", "individual",
             "individuals", "na", "n", "a", "none", "various", "anonymous")
only_generic <- function(v) vapply(str_split(tolower(fcoalesce(v, "")), "[^a-z]+"), function(w) {
  w <- w[w != ""]; length(w) > 0 && all(w %in% GENERIC) }, logical(1))
OWN <- c("CANDIDATE", "CANDIDATE_DEBT_ASSUMPTION")
x[, noname := (is.na(from_any) | str_detect(fcoalesce(from_any, ""), UNNAMED) | only_generic(from_any)) &
    !(contribution_type %chin% OWN)]
cat("no contributor name, left out:", sum(x$noname), " kept (candidate's own money, no contributor name):",
    sum(is.na(x$from_any) & x$contribution_type %chin% OWN), "\n")
print(x[noname == TRUE, .N, keyby = contribution_type])
print(x[noname == TRUE & !is.na(from_any), .N, by = from_any][order(-N)], nrows = 300)
x <- x[noname == FALSE][, noname := NULL]
x[, na_flag := is.na(receipt_date) | is.na(amount) | is.na(from_any) | is.na(to_any)]
x[, year := year(receipt_date)]
clean_address(x, c("address1", "address2"), "city", "state", "zip")
LAYOUT <- c(src, "na_flag", "dupe_flag", "year", "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "ky_contribs", out_dir, "receipt_date")
