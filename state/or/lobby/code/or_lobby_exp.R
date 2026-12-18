# Oregon lobbying expenditure reports -- Oregon Government Ethics Commission, Electronic Filing System (EFS),
# December 2026. From the repo root, after or_lobby_reg.R:
#   Rscript state/or/lobby/code/or_lobby_exp.R > state/or/lobby/code/or_lobby_exp.log 2>&1
# Input: state/or/lobby/data/raw/efs_2026-12-15/ (parse_or_lobby.py, from the EFS profile and report pages fetched
#   Dec. 14-15, 2026 by scrape_or_lobby.py: every client and lobbyist profile, and every quarterly report whose profile
#   row shows money spent); state/or/lobby/data/clean/or_lobby_reg_*.csv (registrations, for payee filer IDs).
# Output (state/or/lobby/data/clean/), UTF-8; file names carry the first and last years with >= 100 rows (comp) or
# >= 10 rows (items, reimb):
#   or_lobby_comp_<years>.csv      client quarterly reports: one row per "Lobbyist/Organization paid for Lobbying" line
#                                  (client -> lobbyist or firm: compensation and reimbursement)
#   or_lobby_items_<years>.csv     client and lobbyist quarterly reports: one row per "Itemized Expenses" line
#   or_lobby_reimb_<years>.csv     lobbyist quarterly reports: one row per "Reimbursed Expenses" line (received from)
#
# - Values as published (text trimmed, blank -> missing). Amounts "$1,234.56" -> numbers, "($12.00)" -> -12.
#   Dates M/D/YYYY -> YYYY-MM-DD.
# - Each row carries its report's period (report_year, report_quarter, period_start, period_end), the report's
#   heading fields (filed_by, on_behalf_of), total, amendment flag, date filed and filing status, and the filer's
#   profile address; report_url and *_profile_url are the pages each part came from.
# - EFS lists one report per filer per quarter; a report marked "Amended" is shown as amended. All are kept.
# - comp: paid_to_filer_id = the lobbyist filer ID of a lobbyist registered for that client in the report year's
#   registration period whose name (first + last, case and spacing ignored) equals paid_to, when exactly one does.
# - year: comp and reimb, the report year; items, the expense date's year (the report year when undated).
# - na_flag: comp, no payee or no amount; items, no payee, date or amount; reimb, no client or amount.
#   dupe_flag: every copy of a row identical in all published columns, report ID included.
here::i_am("state/or/lobby/code/or_lobby_exp.R")
source(here::here("state", "or", "lobby", "code", "or_lobby_common.R"))

## Reports
H <- c("kind", "report_id", "filer_id", "heading", "year", "quarter", "filed_by", "on_behalf_of", "total_expended",
       "is_amendment", "estimated_expense", "total_reimbursed", "net_expenditures", "report_url")
hd <- read_efs("report_headers.csv", H)
stopifnot(!anyDuplicated(hd, by = c("kind", "report_id")), !anyNA(hd$year), !anyNA(hd$quarter))
listed <- read_efs("reports.csv", c("kind", "filer_id", "year", "quarter", "total_expended", "total_reimbursed",
                                    "net_expenditures", "date_filed", "filing_status", "report_id", "fetched",
                                    "report_url", "profile_url"))
cat("reports listed on the profiles:\n"); print(listed[, .N, keyby = .(kind, fetched)])
cat("filing status of fetched reports:\n"); print(listed[fetched == "yes", .N, keyby = .(kind, filing_status)])
hd <- merge(hd, listed[, .(kind, report_id, date_filed = mdy(date_filed), filing_status)], by = c("kind", "report_id"), all.x = TRUE)
stopifnot(!anyNA(hd$filing_status))
hd[, `:=`(report_year = as.integer(year), report_quarter = as.integer(quarter))]
hd[, `:=`(period_start = quarter_start(report_year, report_quarter), period_end = quarter_end(report_year, report_quarter))]
hd[, `:=`(report_total_expended = money(total_expended), is_amendment = is_amendment == "True")]
cat("fetched reports by kind and year:\n"); print(dcast(hd[, .N, by = .(kind, report_year)], report_year ~ kind, value.var = "N", fill = 0))
cat("amendment flag x filing status:\n"); print(hd[, .N, keyby = .(kind, is_amendment, filing_status)])
REP <- c("report_id", "report_year", "report_quarter", "period_start", "period_end", "filed_by", "on_behalf_of",
         "report_total_expended", "is_amendment", "date_filed", "filing_status")

cat("\nprofiles\n")
cp <- client_profiles(); lp <- lobbyist_profiles()

## Compensation (client reports)
cat("\n== compensation\n")
cm <- read_efs("client_report_paid.csv", c("kind", "report_id", "filer_id", "paid_to", "compensation_total",
                                           "reimbursed_total", "report_url"))
stopifnot(all(cm$kind == "client"))
cm[, `:=`(compensation_total = money(compensation_total), reimbursed_total = money(reimbursed_total))]
cm <- merge(cm, hd[kind == "client", c("kind", REP), with = FALSE], by = c("kind", "report_id"), all.x = TRUE, sort = FALSE)
stopifnot(!anyNA(cm$report_year))
setnames(cm, c("filer_id", "on_behalf_of"), c("client_filer_id", "client_name"))
# payee -> lobbyist filer ID through the client's registrations
reg <- fread(Sys.glob(path(out_dir, "or_lobby_reg_*.csv")), colClasses = "character")
rk <- unique(reg[!is.na(lobbyist_filer_id) & lobbyist_filer_id != "" & client_filer_id != "",
                 .(client_filer_id, p1 = as.integer(substr(registration_period, 1, 4)),
                   p2 = as.integer(substr(registration_period, 6, 9)), k = str_to_lower(str_squish(lobbyist_name)),
                   lobbyist_filer_id)])
cm[, `:=`(row = .I, k = str_to_lower(str_squish(paid_to)))]
pm <- rk[cm[, .(row, client_filer_id, k, report_year)], on = .(client_filer_id, k, p1 <= report_year, p2 >= report_year),
         nomatch = 0L, .(row, lobbyist_filer_id)]
pm <- unique(pm)[, .(n = .N, id = lobbyist_filer_id[1]), by = row]
cm[pm[n == 1], on = "row", paid_to_filer_id := i.id]
cat("paid_to matched to a registered lobbyist's filer ID:", sum(!is.na(cm$paid_to_filer_id)), "of", nrow(cm),
    "| several IDs:", sum(pm$n > 1), "\n")
cm[, `:=`(row = NULL, k = NULL, kind = NULL)]
cm[!is.na(paid_to_filer_id), paid_to_profile_url := sprintf(
  "https://apps.oregon.gov/OGEC/EFS/Records/GetUserProfile?filerID=%s&reportType=Expenditures&filerType=Lobbyist", paid_to_filer_id)]
cm <- merge(cm, cp[, c("client_filer_id", "client_profile_name", ADDR("client"), "client_profile_url"), with = FALSE],
            by = "client_filer_id", all.x = TRUE, sort = FALSE)
cm[, year := report_year]
pubc <- c("report_id", "client_filer_id", "paid_to", "compensation_total", "reimbursed_total")
cm[, na_flag := is.na(paid_to) | (is.na(compensation_total) & is.na(reimbursed_total))]
cm[, dupe_flag := flag_dupes(cm, pubc)]
cat("na_flag:", sum(cm$na_flag), "| dupe_flag:", sum(cm$dupe_flag), "| negative amounts:",
    sum(cm$compensation_total < 0 | cm$reimbursed_total < 0, na.rm = TRUE), "\n")
print(cm[, .(rows = .N, reports = uniqueN(report_id), clients = uniqueN(client_filer_id), payees = uniqueN(paid_to),
             compensation = round(sum(compensation_total, na.rm = TRUE)),
             reimbursed = round(sum(reimbursed_total, na.rm = TRUE))), keyby = year])
chk <- merge(cm[, .(paid = sum(compensation_total, reimbursed_total, na.rm = TRUE)), by = report_id],
             hd[kind == "client", .(report_id, report_total_expended)], by = "report_id")
cat("client reports: paid lines sum to the report total", chk[abs(paid - report_total_expended) < 0.01, .N],
    "| less than the total", chk[paid < report_total_expended - 0.01, .N], "| more", chk[paid > report_total_expended + 0.01, .N], "\n")
cat("top payees:\n"); print(head(cm[, .(rows = .N, compensation = round(sum(compensation_total, na.rm = TRUE))), by = paid_to][order(-compensation)], 10))
setcolorder(cm, c("client_filer_id", "client_name", "paid_to", "paid_to_filer_id", "compensation_total",
                  "reimbursed_total", REP[REP != "on_behalf_of"], "client_profile_name", ADDR("client"),
                  "report_url", "client_profile_url", "paid_to_profile_url", "year", "na_flag", "dupe_flag"))
setorder(cm, period_start, client_name, paid_to, na.last = TRUE)
write_out(cm, "or_lobby_comp")

## Itemized expenses (client and lobbyist reports)
cat("== itemized expenses\n")
it <- read_efs("report_itemized.csv", c("kind", "report_id", "filer_id", "expense_date", "paid_to", "public_official",
                                        "purpose", "expense_amount", "estimated_expense", "report_url"))
it[, `:=`(expense_date = mdy(expense_date), expense_amount = money(expense_amount))]
it <- merge(it, hd[, c("kind", REP), with = FALSE], by = c("kind", "report_id"), all.x = TRUE, sort = FALSE)
stopifnot(!anyNA(it$report_year))
it[, filer_type := fifelse(kind == "client", "Client", "Lobbyist")]
it[kind == "client", `:=`(client_filer_id = filer_id, client_name = on_behalf_of)]
it[kind == "lobbyist", `:=`(lobbyist_filer_id = filer_id, lobbyist_name = filed_by)]
it <- merge(it, cp[, c("client_filer_id", ADDR("client"), "client_profile_url"), with = FALSE], by = "client_filer_id", all.x = TRUE, sort = FALSE)
it <- merge(it, lp[, c("lobbyist_filer_id", ADDR("lobbyist"), "lobbyist_profile_url"), with = FALSE], by = "lobbyist_filer_id", all.x = TRUE, sort = FALSE)
it[, year := fcoalesce(as.integer(substr(expense_date, 1, 4)), report_year)]
cat("expense dates outside the report quarter:", sum(it$expense_date < it$period_start | it$expense_date > it$period_end, na.rm = TRUE), "\n")
pubi <- c("kind", "report_id", "expense_date", "paid_to", "public_official", "purpose", "expense_amount", "estimated_expense")
it[, na_flag := is.na(paid_to) | is.na(expense_date) | is.na(expense_amount)]
it[, dupe_flag := flag_dupes(it, pubi)]
cat("na_flag:", sum(it$na_flag), "| dupe_flag:", sum(it$dupe_flag), "\n")
print(it[, .N, keyby = filer_type])
print(it[, .(rows = .N, reports = uniqueN(paste(kind, report_id)), amount = round(sum(expense_amount, na.rm = TRUE))), keyby = year])
cat("public_official values:", uniqueN(it$public_official), "| top:\n"); print(head(it[, .N, by = public_official][order(-N)], 8))
setcolorder(it, c("filer_type", "client_filer_id", "client_name", "lobbyist_filer_id", "lobbyist_name", "expense_date",
                  "paid_to", "public_official", "purpose", "expense_amount", "estimated_expense", REP,
                  ADDR("client"), ADDR("lobbyist"), "report_url", "client_profile_url", "lobbyist_profile_url", "year",
                  "na_flag", "dupe_flag"))
it[, `:=`(kind = NULL, filer_id = NULL)]
setorder(it, expense_date, na.last = TRUE)
write_out(it, "or_lobby_items", min_rows = 10)

## Reimbursements received (lobbyist reports)
cat("== reimbursements\n")
rb <- read_efs("lobbyist_reimbursed.csv", c("kind", "report_id", "filer_id", "received_from", "reimbursed_amount", "report_url"))
stopifnot(all(rb$kind == "lobbyist"))
rb[, reimbursed_amount := money(reimbursed_amount)]
rb <- merge(rb, hd[kind == "lobbyist", c("kind", REP), with = FALSE], by = c("kind", "report_id"), all.x = TRUE, sort = FALSE)
stopifnot(!anyNA(rb$report_year))
setnames(rb, c("filer_id", "filed_by"), c("lobbyist_filer_id", "lobbyist_name"))
rb[, `:=`(kind = NULL, on_behalf_of = NULL)]
rb <- merge(rb, lp[, c("lobbyist_filer_id", ADDR("lobbyist"), "lobbyist_profile_url"), with = FALSE], by = "lobbyist_filer_id", all.x = TRUE, sort = FALSE)
rb[, year := report_year]
rb[, na_flag := is.na(received_from) | is.na(reimbursed_amount)]
rb[, dupe_flag := flag_dupes(rb, c("report_id", "received_from", "reimbursed_amount"))]
cat("na_flag:", sum(rb$na_flag), "| dupe_flag:", sum(rb$dupe_flag), "\n")
print(rb[, .(rows = .N, reports = uniqueN(report_id), lobbyists = uniqueN(lobbyist_filer_id), amount = round(sum(reimbursed_amount, na.rm = TRUE))), keyby = year])
setcolorder(rb, c("lobbyist_filer_id", "lobbyist_name", "received_from", "reimbursed_amount", REP[REP != "on_behalf_of" & REP != "filed_by"],
                  ADDR("lobbyist"), "report_url", "lobbyist_profile_url", "year", "na_flag", "dupe_flag"))
setorder(rb, period_start, lobbyist_name, na.last = TRUE)
write_out(rb, "or_lobby_reimb", min_rows = 10)
