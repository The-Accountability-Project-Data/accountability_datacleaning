# Colorado lobbyist expenditures, fiscal years 1995-96 to 2026-27 (TAP dataset 245), December 2026.
#   Rscript state/co/lobby/code/co_lobby_exp.R > state/co/lobby/code/co_lobby_exp.log 2>&1   (from the repo root)
# The Professional Lobbyist Expenditures table starts with fiscal year 2015-16. Rows of the 2023 file
# (data/prev/co_lob_exp_clean.csv, from the retired table eqsm-7ah7) for fiscal years to 2014-15 (its fiscal_year
# column, the year the fiscal year ends, <= 2015) are kept as they were; the new table supplies fiscal year 2015-16
# on. The 2023 file's rows with no fiscal year are kept.
# - New rows: one per row of the table, as published. Lobbyist address from the directory, by primary lobbyist ID.
#   fiscal_year = the year the fiscal year ends, as in the 2023 file; year = year of the report due date, as in the
#   2023 file. Dates ISO.
# - source: "2023 file" or "data.colorado.gov 2026-12-05".
source(here::here("state", "co", "lobby", "code", "co_lobby_common.R"))

EX_HEAD <- c("lobbyistName", "lobbyistLastName", "lobbyistFirstName", "lobbyistFirmName", "lobbyistZip",
  "primaryLobbyistID", "annualLobbyistRegistrationID", "expenditureName", "expenditureAmount", "expenditureDate",
  "expenditurePurpose", "expenditureForMediaFlag", "reportMonth", "reportDueDate", "fiscalYear", "runDate")
x <- read_co("co_lobby_expenditures.csv", EX_HEAD)
stopifnot(all(str_detect(x$fiscalYear, "^\\d{4}-\\d{4}$")), min(fy_start(x$fiscalYear)) == 2015L)
SRC <- setdiff(EX_HEAD, "runDate")
x[, dupe_flag := flag_dupes(x, SRC)]
x <- name_cols(x)
x[, `:=`(lobbyist_name = lobbyistName, lobbyist_firm_name = lobbyistFirmName, lobbyist_zip_expenditures = lobbyistZip,
         primary_lobbyist_id = primaryLobbyistID, annual_lobbyist_registration_id = annualLobbyistRegistrationID,
         expenditure_name = expenditureName, expenditure_amount = expenditureAmount,
         expenditure_receipt_date = iso(expenditureDate), expenditure_purpose = expenditurePurpose,
         expenditure_for_media_flag = expenditureForMediaFlag, report_month = reportMonth,
         report_due_date = iso(reportDueDate), fiscal_year = as.character(fy_end(fiscalYear)),
         fiscal_year_label = fiscalYear, source = "data.colorado.gov 2026-12-05")]
stopifnot(!anyNA(as.numeric(x$expenditure_amount)),
          sum(is.na(x$expenditure_receipt_date)) == sum(is.na(x$expenditureDate)), !anyNA(x$report_due_date))
x[, year := as.integer(substr(report_due_date, 1, 4))]
d <- directory()
stopifnot(all(x$primary_lobbyist_id %in% d$primary_lobbyist_id))
x <- merge(x, d, by = "primary_lobbyist_id", all.x = TRUE, sort = FALSE)
x <- clean_addr(x, "lobbyist")
x[, na_flag := is.na(lobbyist_name) | is.na(expenditure_name) | is.na(expenditure_receipt_date)]
cat("new rows:", nrow(x), " dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag),
    " (no payee", sum(is.na(x$expenditure_name)), ", no date", sum(is.na(x$expenditure_receipt_date)), ")\n")
print(x[, .N, keyby = expenditure_for_media_flag])

old <- fread(path(co, "data", "prev", "co_lob_exp_clean.csv"), colClasses = "character", na.strings = "")
cat("2023 file:", nrow(old), "rows\n"); print(old[, .N, keyby = fiscal_year])
# overlap check: 2023 file vs new table for fiscal years 2016-2023 (ending year)
ko <- old[as.integer(fiscal_year) >= 2016, .(fiscal_year, primary_lobbyist_id, expenditure_receipt_date,
                                            a = as.numeric(expenditure_amount))]
kn <- x[as.integer(fiscal_year) <= 2023, .(fiscal_year, primary_lobbyist_id, expenditure_receipt_date,
                                          a = as.numeric(expenditure_amount))]
cat("2023 file rows FY 2016-2023:", nrow(ko), " new rows same FYs:", nrow(kn),
    " 2023-file rows matched in new (FY, lobbyist ID, date, amount):", nrow(ko[kn, on = names(ko), nomatch = 0, mult = "first"]), "\n")
print(merge(ko[, .(old = .N), by = fiscal_year], kn[, .(new = .N), by = fiscal_year], all = TRUE))

keep <- old[is.na(fiscal_year) | as.integer(fiscal_year) <= 2015]
keep[, source := "2023 file"]
cat("2023 file rows kept:", nrow(keep), " (no fiscal year:", sum(is.na(keep$fiscal_year)), ")\n")
for (v in c("na_flag", "dupe_flag")) set(keep, j = v, value = as.logical(keep[[v]]))
keep[, year := as.integer(year)]
x[, lobbyist_state_clean := NULL]   # not in the 2023 file
y <- rbind(keep, x, fill = TRUE)

OLD_COLS <- names(old)
COLS <- c(OLD_COLS, "source", "lobbyist_name", "lobbyist_firm_name", "lobbyist_middle_name", "lobbyist_suffix",
  "lobbyist_phone", "lobbyist_zip_expenditures", "fiscal_year_label")
stopifnot(all(COLS %in% names(y)), !anyDuplicated(COLS))
y[, o := .I]; setorder(y, year, o, na.last = TRUE)
f <- write_out(y, "co_lobby_exp", COLS, 1995L)
print(y[, .(rows = .N, amount = sum(as.numeric(expenditure_amount), na.rm = TRUE)), keyby = .(source, fiscal_year)])
print(y[, .N, keyby = year])
