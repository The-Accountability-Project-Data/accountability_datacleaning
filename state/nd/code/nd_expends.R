# North Dakota campaign expenditures (new TAP dataset), December 2026: every expenditure in the CFRS yearly
# Expenditure files, 2025-2026 (the reports CFRS holds: 2025 year-end reports on). Earlier years are not included.
# See nd_common.R.
#   Rscript state/nd/code/nd_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "nd", "code", "nd_common.R"))
out_dir <- dir_create(here("state", "nd", "expends", "data", "clean"))
HEAD <- c("RegistrantID", "CommitteeName", "CandidateName", "TransactionType", "ExpenditureType", "ExpenditurePurpose",
          "TransactionDate", "TransactionAmount", "RecipientType", "RecipientName", "RecipientAddress", "FiledDate")
# Values are not quoted, so a comma inside a value splits it. Every line with more than 12 fields has the extra comma
# in the address (checked: "1515 Burnt Burnt Boat Drive Suite C, Box 112 Bismarck ND 58503"); its fields from the
# 11th to the next-to-last are joined back with "," and the row is marked rejoined.
files <- dir_ls(RAW, regexp = "/Expenditure_\\d{4}_\\d+\\.csv$")
x <- rbindlist(lapply(files, function(f) {
  l <- sub("\r$", "", readLines(f, encoding = "UTF-8", warn = FALSE)); l <- l[l != ""]
  p <- str_split(l, fixed(","))
  stopifnot(identical(p[[1]], HEAD))
  p <- p[-1]
  n <- lengths(p)
  stopifnot(all(n >= 12))
  rows <- lapply(p, function(v) if (length(v) == 12) v else c(v[1:10], paste(v[11:(length(v) - 1)], collapse = ","), v[length(v)]))
  d <- as.data.table(do.call(rbind, rows)); setnames(d, HEAD)
  d[, rejoined := n > 12]
  d
}))
setnames(x, c("registrant_id", "committee_name", "candidate_name", "transaction_type", "expenditure_type",
              "expenditure_purpose", "transaction_date", "transaction_amount", "recipient_type", "recipient_name",
              "recipient_address", "filed_date", "rejoined"))
src <- setdiff(names(x), "rejoined")
blank_na(x)
cat("rows", nrow(x), "from", length(files), "files; rejoined", sum(x$rejoined), "\n")
stopifnot(all(grepl("^\\d{4}-\\d\\d-\\d\\d$", x$transaction_date)), all(grepl("^\\d{4}-\\d\\d-\\d\\d$", x$filed_date)))
x[, transaction_date := parse_date(transaction_date)]; x[, transaction_amount := parse_amount(transaction_amount)]
print(x[, .N, keyby = transaction_type]); print(x[, .N, keyby = expenditure_type]); print(x[, .N, keyby = recipient_type])
cat("no recipient name:", sum(is.na(x$recipient_name)), "\n"); print(x[is.na(recipient_name), .N, keyby = expenditure_type])
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
clean_party(x, "recipient_address", "recipient")
x[, na_flag := is.na(transaction_date) | is.na(transaction_amount) | is.na(recipient_name) |
    (is.na(committee_name) & is.na(candidate_name))]
x[, year := year(transaction_date)]
LAYOUT <- c(src, "recipient_street", "recipient_city", "recipient_state", "recipient_zip", "rejoined", "na_flag",
            "dupe_flag", "year", "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "nd_expends", out_dir)
