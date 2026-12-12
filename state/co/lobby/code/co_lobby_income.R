# Colorado lobbyist income from clients, fiscal years 1995-96 to 2026-27 (new TAP dataset), December 2026.
#   Rscript state/co/lobby/code/co_lobby_income.R > state/co/lobby/code/co_lobby_income.log 2>&1   (from the repo root)
# One output row per row of the Professional Lobbyist Income table (an amount a client paid a lobbyist, reported in
# the lobbyist's monthly disclosure), as published.
# - The table has the client's name and ZIP only. The client's address is taken from the clients table where exactly
#   one address is listed for the same annual registration ID and client name (client_address_source "clients
#   table"). The lobbyist's address comes from the directory, by primary lobbyist ID.
# - year = year of the report due date (as for dataset 245); date_income_received kept as published, ISO.
# - fiscal_year as published ("2015-2016").
source(here::here("state", "co", "lobby", "code", "co_lobby_common.R"))

IN_HEAD <- c("lobbyistName", "lobbyistLastName", "lobbyistFirstName", "lobbyistFirmName", "lobbyistZip",
  "primaryLobbyistID", "annualLobbyistRegistrationID", "clientName", "clientZip", "businessType", "industryTradeType",
  "incomeAmount", "dateIncomeReceived", "reportMonth", "reportDueDate", "fiscalYear", "runDate")
x <- read_co("co_lobby_income.csv", IN_HEAD)
stopifnot(all(str_detect(x$fiscalYear, "^\\d{4}-\\d{4}$")))
SRC <- setdiff(IN_HEAD, "runDate")
x[, dupe_flag := flag_dupes(x, SRC)]
x <- name_cols(x)
x[, `:=`(lobbyist_name = lobbyistName, lobbyist_firm_name = lobbyistFirmName, lobbyist_zip_income = lobbyistZip,
         primary_lobbyist_id = primaryLobbyistID, annual_lobbyist_registration_id = annualLobbyistRegistrationID,
         client_name = clientName, client_zip_income = clientZip, business_type = businessType,
         industry_trade_type = industryTradeType, income_amount = as.numeric(incomeAmount),
         date_income_received = iso(dateIncomeReceived), report_month = reportMonth,
         report_due_date = iso(reportDueDate), fiscal_year = fiscalYear)]
cat("amount not numeric:", sum(is.na(x$income_amount) & !is.na(x$incomeAmount)), " amount missing:",
    sum(is.na(x$incomeAmount)), " zero:", sum(x$income_amount == 0, na.rm = TRUE), "\n")
stopifnot(sum(is.na(x$income_amount)) == sum(is.na(x$incomeAmount)),
          sum(is.na(x$date_income_received)) == sum(is.na(x$dateIncomeReceived)))
cat("no report due date:", sum(is.na(x$report_due_date)), "\n")
x[, year := as.integer(substr(report_due_date, 1, 4))]
dy <- as.integer(substr(x$date_income_received, 1, 4))
cat("date received outside the fiscal year's two calendar years:",
    sum(!is.na(dy) & (dy < fy_start(x$fiscal_year) | dy > fy_end(x$fiscal_year))), " no date:", sum(is.na(dy)), "\n")

# client address from the clients table
CL_HEAD <- c("lobbyistName", "lobbyistLastName", "lobbyistFirstName", "lobbyistFirmName", "lobbyistZip",
  "primaryLobbyistID", "annualLobbyistRegistrationID", "clientName", "clientAddress", "clientCity", "clientState",
  "clientZip", "clientPhone", "industryTradeType", "businessType", "clientBeginDate", "clientEndDate", "clientStatus",
  "ceoNames", "fiscalYear", "runDate")
cl <- read_co("co_lobby_clients.csv", CL_HEAD)
ca <- unique(cl[!is.na(clientName), .(annual_lobbyist_registration_id = annualLobbyistRegistrationID,
  client_name = clientName, client_address1 = clientAddress, client_city = clientCity, client_state = clientState,
  client_zip = clientZip)])
ca <- ca[, if (.N == 1L) .SD, by = .(annual_lobbyist_registration_id, client_name)]
x <- merge(x, ca, by = c("annual_lobbyist_registration_id", "client_name"), all.x = TRUE, sort = FALSE)
x[, client_address_source := fifelse(is.na(client_address1) & is.na(client_city) & is.na(client_zip), NA_character_,
                                     "clients table")]
cat("client address from the clients table:", sum(!is.na(x$client_address_source)), "of", nrow(x),
    " ZIP agrees with income ZIP:", round(mean(x$client_zip == x$client_zip_income, na.rm = TRUE), 4), "\n")

d <- directory()
cat("primary lobbyist IDs not in the directory:", sum(!unique(x$primary_lobbyist_id) %in% d$primary_lobbyist_id), "\n")
x <- merge(x, d, by = "primary_lobbyist_id", all.x = TRUE, sort = FALSE)
x <- clean_addr(x, "lobbyist")
x <- clean_addr(x, "client")
x[, client_zip5 := fcoalesce(client_zip5, normal_zip(client_zip_income, na_rep = TRUE))]
x[, na_flag := is.na(lobbyist_name) | is.na(client_name) | is.na(income_amount) | is.na(date_income_received)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

COLS <- c("fiscal_year", "report_month", "report_due_date", "year", "date_income_received", "income_amount",
  "client_name", "business_type", "industry_trade_type", "client_zip_income", "client_address1", "client_city",
  "client_state", "client_zip", "client_address_source", "lobbyist_name", "lobbyist_last_name", "lobbyist_first_name",
  "lobbyist_middle_name", "lobbyist_suffix", "lobbyist_firm_name", "lobbyist_zip_income", "primary_lobbyist_id",
  "annual_lobbyist_registration_id", "lobbyist_address1", "lobbyist_city", "lobbyist_state", "lobbyist_zip",
  "lobbyist_phone", "client_address_norm", "client_city_clean", "client_state_clean", "client_zip5",
  "lobbyist_address_norm", "lobbyist_city_clean", "lobbyist_state_clean", "lobbyist_zip5", "na_flag", "dupe_flag")
stopifnot(all(COLS %in% names(x)))
setorder(x, report_due_date, primary_lobbyist_id, client_name, na.last = TRUE)
f <- write_out(x, "co_lobby_income", COLS, min(x$year, na.rm = TRUE))
print(x[, .(rows = .N, amount = sum(income_amount, na.rm = TRUE), lobbyists = uniqueN(primary_lobbyist_id),
            clients = uniqueN(client_name)), keyby = year])
