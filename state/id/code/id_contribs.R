# Idaho campaign contributions, 2020 to present (TAP dataset 491), December 2026: the records-request file (2020 to
# November 2023) and the current Sunshine system's contributions download (2023-2026), without the 2023 rows that are
# in both, and without contributions with no contributor name. Replaces id_contribs_20200101-20231203.csv. Columns
# keep that file's names and order; the current system's fields with no column there are added at the end. See
# id_common.R.
#   Rscript state/id/code/id_contribs.R   (from the accountability_datacleaning root)
# Current system -> columns: Transaction Id -> id; Transaction Type -> activity_type; Transaction Sub Type ->
# donate_type; contributor first and last name (a person) or company name -> from_name; Contributor Type -> from_type;
# address lines 1 and 2 -> from_address; city, state, ZIP -> from_city, from_state, from_zip; Filing Entity Name ->
# to_name; Registration Type -> to_type; Report Name, Election Year, Election Type as named. The current system has
# no report ID, report URL, contributor employer or filer address.
source(here::here("state", "id", "code", "id_common.R"))
out_dir <- dir_create(here("state", "id", "contribs", "data", "clean"))
old <- read_prev("id_contribs_20200101-20231203.csv")
OLD_COLS <- names(old)
old[, source := "records request 2023"]
cat("records-request file:", nrow(old), "rows\n")

n <- read_new("con")
cat("current system:", nrow(n), "rows\n")
print(n[, .N, keyby = .(transaction_type, transaction_sub_type)])
new <- n[, .(id = transaction_id, date = mdy_iso(transaction_date), activity_type = transaction_type,
             amount = to_amount(transaction_amount), report_name, donate_type = transaction_sub_type,
             election_year, election_type,
             from_name = person(contributor_first_name, contributor_last_name, contributor_company_name),
             from_type = contributor_type,
             from_address = na_blank(str_squish(paste(fcoalesce(contributor_address_line_1, ""),
                                                      fcoalesce(contributor_address_line_2, "")))),
             from_city = contributor_address_city, from_state = contributor_address_state,
             from_zip = contributor_address_zip_code, to_name = filing_entity_name, to_type = registration_type,
             source = "Sunshine 2026-12-02", filing_entity_id, campaign_name, description = transaction_description,
             loan_interest_amount = to_amount(loan_interest_amount), total_loan_amount = to_amount(total_loan_amount),
             amended, timed_report_name, timed_report_date = mdy_iso(timed_report_date),
             report_filed_date = mdy_iso(report_filed_date))]

took <- match_2023(old, new, "from_name", "from_name", "to_name", "to_name")
old <- old[-took]
old[, amount := as.numeric(amount)]
x <- rbind(old, new, fill = TRUE)
rm(old, new, n)

# contributions with no contributor name
UNNAMED <- regex("^\\W*(anonymous|unitemi[sz]ed|non-?itemi[sz]ed)\\b", ignore_case = TRUE)
GENERIC <- c("unknown", "unkown", "u", "various", "aggregate", "aggregated", "anonymous", "anon", "contribution",
             "contributions", "in", "kind", "individual", "individuals", "na", "none", "misc", "other")
only_generic <- function(v) vapply(str_split(tolower(fcoalesce(v, "")), "[^a-z]+"), function(w) {
  w <- w[w != ""]; length(w) > 0 && all(w %in% GENERIC) }, logical(1))
x[, noname := !grepl("[A-Za-z]", fcoalesce(from_name, "")) | str_detect(fcoalesce(from_name, ""), UNNAMED) |
    only_generic(from_name)]
cat("no contributor name, left out:", sum(x$noname), "\n")
print(x[noname == TRUE, .N, keyby = .(source, donate_type)])
print(x[noname == TRUE & !is.na(from_name), .N, by = from_name][order(-N)][1:20])
x <- x[noname == FALSE][, noname := NULL]

x[, year := as.integer(substr(date, 1, 4))]
x[, date_flag := is.na(date) | date < "2020-01-01" | date > "2026-12-02"]
x[, na_flag := is.na(date) | is.na(amount) | is.na(from_name) | is.na(to_name)]
d <- setdiff(names(x), c("id", "report_id", "report_url", "source"))
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
clean_side(x, "from"); clean_side(x, "to")
LAYOUT <- c(OLD_COLS, "dupe_flag", "source", "filing_entity_id", "campaign_name", "description",
            "loan_interest_amount", "total_loan_amount", "amended", "timed_report_name", "timed_report_date",
            "report_filed_date")
write_build(x, LAYOUT, "id_contribs", out_dir)
