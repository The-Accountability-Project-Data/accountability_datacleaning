# West Virginia campaign expenditures (TAP dataset 154), November 2026: every expenditure in the CFRS yearly
# Expenditures files (2015-2026) and every loan payment in its Loans files (2016-2026), plus the earlier build's
# independent expenditures, payments to workers, debt payments and loan payments (2018-2022). The new system's
# Expenditures files hold transaction type "Expenditures" only; its public search has no independent expenditures
# either. Earlier rows that match a new row (committee, date, amount; case and punctuation ignored) are left out.
# Earlier rows keep their clean address columns, and their support/oppose, candidate, report name and ID columns
# (earlier_*). See wv_common.R.
#   Rscript state/wv/code/wv_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "wv", "code", "wv_common.R"))
out_dir <- dir_create(here("state", "wv", "expends", "data", "clean"))
x <- read_parsed("wv_expends.csv"); cat("new:", nrow(x), "rows\n")
src <- setdiff(names(x), c("rejoined", "source"))
l <- read_parsed("wv_loans.csv")[transaction_category == "Loan Payment"]
l <- l[, .(registrant_id, committee_name, candidate_name, transaction_type, expenditure_type = transaction_category,
           transaction_date, transaction_amount, recipient_type = lender_type, recipient_name = lender_name,
           recipient_address = lender_address, filed_date, rejoined, source)]
cat("loan payments from the Loans files:", nrow(l), "\n")
x <- rbind(x, l, fill = TRUE)
x[, transaction_date := parse_date(transaction_date)]; x[, transaction_amount := parse_amount(transaction_amount)]
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
clean_party(x, "recipient_address", "recipient")

o <- fread(path(OLD, "wv_expends_clean_new.csv"), colClasses = "character", na.strings = "", encoding = "UTF-8")
blank_na(o)
KEEP <- c("Independent Expenditure", "Payment to Worker", "Debt Payment", "Loan Payment")
cat("earlier:", nrow(o), "rows\n"); print(o[expenditure_type %in% KEEP, .N, keyby = expenditure_type])
o <- o[expenditure_type %in% KEEP]
o <- o[, .(committee_name, candidate_name, transaction_type = expenditure_type, expenditure_type = expenditure_type_1,
           expenditure_purpose = purpose, transaction_date = parse_date(expenditure_date),
           transaction_amount = as.numeric(expenditure_amount),
           recipient_name = na_blank(str_squish(paste(fcoalesce(first_name, ""), fcoalesce(middle_name, ""),
                                                      fcoalesce(last_name, ""), fcoalesce(suffix, "")))),
           recipient_address = address_full,
           recipient_street = na_blank(str_squish(paste(fcoalesce(address1, ""), fcoalesce(address2, "")))),
           recipient_city = city_raw, recipient_state = state, recipient_zip = zip,
           filed_date = substr(filed_date, 1, 10),
           earlier_expenditure_id = expenditure_id, earlier_org_id = org_id, earlier_committee_type = committee_type,
           earlier_support_or_oppose = support_or_oppose, earlier_candidate = candidate,
           earlier_report_name = report_name,
           address_clean = address_norm, city_clean, state_clean = state, zip_clean = zip_norm,
           dupe_flag = dupe_flag == "TRUE", source = "earlier")]
k <- function(z) paste(U(z$committee_name), z$transaction_date, round(z$transaction_amount, 2))
hit <- k(o) %chin% k(x)
cat("earlier rows matching a new row (left out):", sum(hit), "; kept:", sum(!hit), "\n")
o[, hit := hit]
print(o[, .(left_out = sum(hit), kept = sum(!hit)), keyby = transaction_type])
o <- o[hit == FALSE][, hit := NULL]

x <- rbind(x, o, fill = TRUE)
x[, na_flag := is.na(transaction_date) | is.na(transaction_amount) | is.na(recipient_name) |
    (is.na(committee_name) & is.na(candidate_name))]
x[, year := year(transaction_date)]
LAYOUT <- c(src, "recipient_street", "recipient_city", "recipient_state", "recipient_zip", "rejoined",
            "earlier_expenditure_id", "earlier_org_id", "earlier_committee_type", "earlier_support_or_oppose",
            "earlier_candidate", "earlier_report_name", "source", "na_flag", "dupe_flag", "year",
            "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "wv_expends", out_dir)
