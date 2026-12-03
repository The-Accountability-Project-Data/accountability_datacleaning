# West Virginia campaign contributions (TAP dataset 409), November 2026: every contribution in the CFRS yearly
# Contributions files (2016-2026) and every loan and loan forgiveness in its Loans files (2016-2026; loan payments go
# to the expenditures, wv_expends.R). Contributions with no contributor name are left out: a blank name, or one that
# only says the contributors are not named ("Unitemized Receipts", "Various Individuals", "Anonymous" ...; the list
# is printed). Loans have no employer. See wv_common.R.
#   Rscript state/wv/code/wv_contribs.R   (from the accountability_datacleaning root)
source(here::here("state", "wv", "code", "wv_common.R"))
out_dir <- dir_create(here("state", "wv", "contribs", "data", "clean"))
x <- read_parsed("wv_contribs.csv"); src <- setdiff(names(x), c("rejoined", "source"))
l <- read_parsed("wv_loans.csv")
setnames(l, c("lender_type", "lender_name", "lender_address"),
         c("contributor_payee_type", "contributor_payee_name", "contributor_address"))
cat("contributions:", nrow(x), " loans file:", nrow(l), "\n"); print(l[, .N, keyby = transaction_category])
l <- l[is.na(transaction_category) | transaction_category != "Loan Payment"]
x <- rbind(x, l, fill = TRUE)

# Unnamed: starts with one of these words, or has the word "unitemized" / "various individuals ..." ...
UNNAMED <- regex(paste0("^\\W*(unitemi[sz]ed|non-?itemi[sz]ed|not itemi[sz]ed|various|anonymous|cash|misc\\.?|",
                        "miscellaneous)\\b|\\bvarious (individuals|contributors|donors|people|persons|unknown)\\b|",
                        "\\bunitemi[sz]ed\\b"), ignore_case = TRUE)
# ... or is nothing but generic words ("Unknown Unknown", "Unknown Person", "NA NA NA"); "UNKNOWN MILLER" is named.
GENERIC <- c("unknown", "person", "persons", "donor", "donors", "donar", "donator", "contributor", "contributors",
             "individual", "individuals", "na", "n", "a", "none", "various", "anonymous", "turn", "over", "to", "state")
only_generic <- function(v) vapply(str_split(tolower(fcoalesce(v, "")), "[^a-z]+"), function(w) {
  w <- w[w != ""]; length(w) > 0 && all(w %in% GENERIC) }, logical(1))
noname <- is.na(x$contributor_payee_name) | str_detect(x$contributor_payee_name, UNNAMED) |
  only_generic(x$contributor_payee_name)
cat("no contributor name, left out:", sum(noname), "(blank", sum(is.na(x$contributor_payee_name)), ")\n")
print(x[noname & !is.na(contributor_payee_name), .N, by = contributor_payee_name][order(-N)], nrows = 300)
x <- x[!noname]

x[, transaction_date := parse_date(transaction_date)]; x[, transaction_amount := parse_amount(transaction_amount)]
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
clean_party(x, "contributor_address", "contributor")
x[, na_flag := is.na(transaction_date) | is.na(transaction_amount) | is.na(contributor_payee_name) |
    (is.na(committee_name) & is.na(candidate_name))]
x[, year := year(transaction_date)]
print(x[, .N, keyby = .(transaction_type, transaction_category)])
LAYOUT <- c(src, "contributor_street", "contributor_city", "contributor_state", "contributor_zip", "rejoined",
            "na_flag", "dupe_flag", "year", "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "wv_contribs", out_dir)
