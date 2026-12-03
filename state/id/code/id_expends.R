# Idaho campaign expenditures, 2020 to present (TAP dataset 492), December 2026: the records-request file (2020 to
# November 2023) and the current Sunshine system's expenditures download (2023-2026), without the 2023 rows that are
# in both. Replaces id_expends_20200101-20231130.csv. Columns keep that file's names and order; the current system's
# fields with no column there are added at the end. See id_common.R.
#   Rscript state/id/code/id_expends.R   (from the accountability_datacleaning root)
# Current system -> columns: Transaction Id -> id; Transaction Type -> activity_type; Transaction Sub Type ->
# spend_type; Filing Entity Name -> from_name; Registration Type -> from_type; payee first and last name (a person) or
# company name -> to_name; Payee Type -> to_type; address lines 1 and 2 -> to_address; city, state, ZIP -> to_city,
# to_state, to_zip; Report Name, Election Year, Election Type as named. The current system has no report ID, report
# URL or filer address; its purpose (a category with a description) goes in purpose, not spend_codes (letter codes).
source(here::here("state", "id", "code", "id_common.R"))
out_dir <- dir_create(here("state", "id", "expends", "data", "clean"))
old <- read_prev("id_expends_20200101-20231130.csv")
OLD_COLS <- names(old)
old[, source := "records request 2023"]
cat("records-request file:", nrow(old), "rows\n")

n <- read_new("exp")
cat("current system:", nrow(n), "rows\n")
print(n[, .N, keyby = .(transaction_type, transaction_sub_type)])
new <- n[, .(id = transaction_id, date = mdy_iso(transaction_date), activity_type = transaction_type,
             amount = to_amount(transaction_amount), report_name, spend_type = transaction_sub_type,
             election_year, election_type, from_name = filing_entity_name, from_type = registration_type,
             to_name = person(payee_first_name, payee_last_name, payee_company_name), to_type = payee_type,
             to_address = na_blank(str_squish(paste(fcoalesce(payee_address_line_1, ""),
                                                    fcoalesce(payee_address_line_2, "")))),
             to_city = payee_address_city, to_state = payee_address_state, to_zip = payee_address_zip_code,
             source = "Sunshine 2026-12-02", filing_entity_id, campaign_name, purpose,
             description = transaction_description,
             public_distribution_start_date = mdy_iso(public_distribution_start_date),
             public_distribution_end_date = mdy_iso(public_distribution_end_date), candidate_supported_opposed,
             candidate_office_sought, measure_supported_opposed, stance, amount_applied = to_amount(amount_applied),
             amended, timed_report_name, timed_report_date = mdy_iso(timed_report_date),
             report_filed_date = mdy_iso(report_filed_date))]

took <- match_2023(old, new, "to_name", "to_name", "from_name", "from_name")
old <- old[-took]
old[, amount := as.numeric(amount)]
x <- rbind(old, new, fill = TRUE)
rm(old, new, n)

x[, year := as.integer(substr(date, 1, 4))]
x[, na_flag := is.na(date) | is.na(amount) | is.na(from_name) | is.na(to_name)]
d <- setdiff(names(x), c("id", "report_id", "report_url", "source"))
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
clean_side(x, "from"); clean_side(x, "to")
LAYOUT <- c(OLD_COLS, "dupe_flag", "source", "filing_entity_id", "campaign_name", "purpose", "description",
            "public_distribution_start_date", "public_distribution_end_date", "candidate_supported_opposed",
            "candidate_office_sought", "measure_supported_opposed", "stance", "amount_applied", "amended",
            "timed_report_name", "timed_report_date", "report_filed_date")
write_build(x, LAYOUT, "id_expends", out_dir)
