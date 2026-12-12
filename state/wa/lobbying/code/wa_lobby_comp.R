# Washington lobbyist compensation and expenses by source, 2009-2026 (new TAP dataset), December 2026.
#   Rscript state/wa/lobbying/code/wa_lobby_comp.R > state/wa/lobbying/code/wa_lobby_comp.log 2>&1   (from the repo root)
# Source: Washington Public Disclosure Commission (PDC) on data.wa.gov, downloaded 2026-12-05 to data/raw/pdc_2026-12-05/:
#   Lobbyist Compensation and Expenses by Source (9nnw-c693), monthly L2 reports 2016 on; Pre-2016 Lobbyist
#   Compensation and Expenses by Source (3v2j-kqbi), 2009-2015, an older layout with fewer columns (the columns it
#   lacks are blank). Firm addresses from Lobbyist Agent Employers (e7sd-jbuy), as for dataset 470.
# One row per L2 report x funding source (a client, or the firm itself: type "Lobbyist", "<firm> (Self)"), as
# published, except a firm's own "(Self)" line (type "Lobbyist") when every amount on it is 0 (dropped, user
# 2026-12-05). Client rows where every amount is 0 are kept and marked all_zero. The source holds the current version
# of each report only.
# - period_start = first day of filing_period ("10/2026" -> 2026-10-01); year = its year.
# - payer = employer_name, or funding_source_name where there is no employer (the firm's own expenses).
# - Pre-2016 ids are the old PDC codes; new_filer_id / new_employer_id give the current ids.
source(here::here("state", "wa", "lobbying", "code", "wa_lobby_common.R"))

HN <- c("id", "report_number", "origin", "filer_id", "filer_name", "type", "funding_source_id", "funding_source_name",
  "filing_period", "first_filed_at", "receipt_date", "employer_id", "employer_name", "compensation",
  "sub_lobbyist_compensation", "net_compensation", "personal_expenses", "entertainment", "contributions", "advertising",
  "political_ads", "independent_expenditures_candidate", "independent_expenditures_ballot", "other", "direct_expenses",
  "indirect_expenses", "contributions_total", "total_expenses", "net_total", "employment_registration_id",
  "employment_type", "contractor_id", "contractor_name", "url")
HO <- c("id", "report_number", "origin", "filer_id", "filer_name", "type", "funding_source_id", "funding_source_name",
  "filing_period", "receipt_date", "employer_id", "employer_name", "compensation", "personal_expenses", "entertainment",
  "contributions", "advertising", "political_ads", "other", "new_filer_id", "new_employer_id")
n <- read_pdc("wa_lobby_comp_2016on.csv", HN)
o <- read_pdc("wa_lobby_comp_pre2016.csv", HO)
cat("2016 on:", nrow(n), " pre-2016:", nrow(o), "\n")
n[, `:=`(source_table = "9nnw-c693", filer_id_new = filer_id, employer_id_new = employer_id)]
o[, `:=`(source_table = "3v2j-kqbi", filer_id_new = new_filer_id, employer_id_new = new_employer_id)]
o[, c("new_filer_id", "new_employer_id") := NULL]
x <- rbind(n, o, fill = TRUE)
stopifnot(uniqueN(x$id) == nrow(x))

AMT <- c("compensation", "sub_lobbyist_compensation", "net_compensation", "personal_expenses", "entertainment",
  "contributions", "advertising", "political_ads", "independent_expenditures_candidate", "independent_expenditures_ballot",
  "other", "direct_expenses", "indirect_expenses", "contributions_total", "total_expenses", "net_total")
for (j in AMT) { v <- as.numeric(x[[j]]); stopifnot(sum(is.na(v)) == sum(is.na(x[[j]]))); set(x, j = j, value = v) }
stopifnot(all(str_detect(x$filing_period, "^\\d{2}/\\d{4}$")))
x[, period_start := as.IDate(paste0(substr(filing_period, 4, 7), "-", substr(filing_period, 1, 2), "-01"))]
x[, year := year(period_start)]
for (j in c("receipt_date", "first_filed_at")) set(x, j = j, value = format(as.IDate(x[[j]], format = "%m/%d/%Y")))
x[, payer := fcoalesce(employer_name, funding_source_name)]
x[, all_zero := rowSums(abs(as.matrix(x[, AMT, with = FALSE])), na.rm = TRUE) == 0]
print(x[, .N, keyby = .(source_table, type, all_zero)])
drop <- x[type == "Lobbyist" & all_zero == TRUE]
stopifnot(all(is.na(drop$employer_name)))
cat("dropped: firm's own lines with every amount 0:", nrow(drop), "\n"); print(drop[, .N, keyby = source_table])
x <- x[!(type == "Lobbyist" & all_zero == TRUE)]
cat("reports per filer x period > 1:", x[, uniqueN(report_number), by = .(source_table, filer_id, filing_period)][V1 > 1, .N], "\n")

fc <- firm_contacts()
x <- merge(x, fc$firms, by.x = "filer_id_new", by.y = "filer_id", all.x = TRUE, sort = FALSE)
print(x[, .(rows = .N, with_address = sum(!is.na(lobbyist_address))), keyby = source_table])

x[, na_flag := is.na(filer_name) | is.na(payer) | is.na(period_start)]
cat("na_flag", sum(x$na_flag), "\n")

COLS <- c("source_table", "id", "report_number", "origin", "period_start", "year", "filing_period", "receipt_date",
  "first_filed_at", "type", "filer_id", "filer_id_new", "filer_name", "payer", "funding_source_id", "funding_source_name",
  "employer_id", "employer_id_new", "employer_name", "employment_registration_id", "employment_type", "contractor_id",
  "contractor_name", AMT, "all_zero", "lobbyist_address", "lobbyist_street", "lobbyist_city", "lobbyist_state",
  "lobbyist_zip", "lobbyist_phone", "lobbyist_email", "address_clean", "city_clean", "state_clean", "zip_clean", "url",
  "na_flag")
x[, period_start := format(period_start)]
setorder(x, period_start, filer_name, payer)
f <- path(out_dir, sprintf("wa_lobby_comp_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(rows = .N, not_zero = sum(!all_zero), compensation = round(sum(compensation)), expenses_reported =
            round(sum(personal_expenses + entertainment + contributions + advertising + political_ads + other, na.rm = TRUE)),
            firms = uniqueN(filer_id), payers = uniqueN(payer)), keyby = year])
