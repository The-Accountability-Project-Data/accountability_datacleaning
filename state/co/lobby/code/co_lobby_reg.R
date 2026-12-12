# Colorado lobbyists and clients, fiscal years 1995-96 to 2026-27 (TAP dataset 244), December 2026.
#   Rscript state/co/lobby/code/co_lobby_reg.R > state/co/lobby/code/co_lobby_reg.log 2>&1   (from the repo root)
# One output row per row of the Professional Lobbyist Clients table (lobbyist x client x fiscal year), as published.
# - The clients table has only the lobbyist's ZIP; the lobbyist's address, phone, type and status come from the
#   directory, by primary lobbyist ID (the address the directory has now).
# - year = first year of the fiscal year (July-June): "2015-2016" -> 2015. first_year = first four digits of the
#   primary lobbyist ID, as in the 2023 build.
# - Column names of the 2023 file are kept, in order; new columns follow.
source(here::here("state", "co", "lobby", "code", "co_lobby_common.R"))

CL_HEAD <- c("lobbyistName", "lobbyistLastName", "lobbyistFirstName", "lobbyistFirmName", "lobbyistZip",
  "primaryLobbyistID", "annualLobbyistRegistrationID", "clientName", "clientAddress", "clientCity", "clientState",
  "clientZip", "clientPhone", "industryTradeType", "businessType", "clientBeginDate", "clientEndDate", "clientStatus",
  "ceoNames", "fiscalYear", "runDate")
x <- read_co("co_lobby_clients.csv", CL_HEAD)
stopifnot(all(str_detect(x$fiscalYear, "^\\d{4}-\\d{4}$")), fy_end(x$fiscalYear) == fy_start(x$fiscalYear) + 1)
SRC <- setdiff(CL_HEAD, "runDate")
x[, dupe_flag := flag_dupes(x, SRC)]
cat("rows repeated in the source (every column equal; all copies flagged):", sum(x$dupe_flag),
    " extra copies:", sum(duplicated(x, by = SRC)), "\n")

x <- name_cols(x)
x[, `:=`(lobbyist_name = lobbyistName, lobbyist_firm_name = lobbyistFirmName, lobbyist_zip_clients = lobbyistZip,
         primary_lobbyist_id = primaryLobbyistID, annual_lobbyist_registration_id = annualLobbyistRegistrationID,
         client_name = clientName, client_address1 = clientAddress, client_address2 = NA_character_,
         client_city = clientCity, client_state = clientState, client_zip = clientZip, client_phone = clientPhone,
         industry_trade_type = industryTradeType, business_type = businessType,
         client_begin_date = iso(clientBeginDate), client_end_date = iso(clientEndDate), client_status = clientStatus,
         ceo_names = ceoNames, fiscal_year = fiscalYear)]
stopifnot(sum(is.na(x$client_begin_date)) == sum(is.na(x$clientBeginDate)),
          sum(is.na(x$client_end_date)) == sum(is.na(x$clientEndDate)))
x[, year := fy_start(fiscal_year)]
x[, first_year := as.integer(substr(primary_lobbyist_id, 1, 4))]

d <- directory()
stopifnot(all(x$primary_lobbyist_id %in% d$primary_lobbyist_id))
x <- merge(x, d, by = "primary_lobbyist_id", all.x = TRUE, sort = FALSE)
cat("lobbyist ZIP in clients table = directory ZIP:", round(mean(x$lobbyist_zip_clients == x$lobbyist_zip, na.rm = TRUE), 4), "\n")

x <- clean_addr(x, "lobbyist")
x <- clean_addr(x, "client")
x[, client_state_norm := client_state_clean]   # 2023 name
x[, na_flag := is.na(lobbyist_name) | is.na(client_name)]
cat("na_flag", sum(x$na_flag), " (no client name:", sum(is.na(x$client_name)), ")\n")
print(x[, .N, keyby = client_status])

# previous file, for comparison
old <- fread(path(co, "data", "prev", "co_lob_reg_clean.csv"), colClasses = "character", na.strings = "")
cat("previous file:", nrow(old), "rows\n")
k_old <- unique(old[, .(a = annual_lobbyist_registration_id, c = str_to_upper(str_squish(client_name)))])
k_new <- unique(x[, .(a = annual_lobbyist_registration_id, c = str_to_upper(client_name))])
cat("previous registration id x client pairs:", nrow(k_old), " found in new:", nrow(fintersect(k_old, k_new)),
    " previous registration ids not in new:", sum(!unique(old$annual_lobbyist_registration_id) %in% x$annual_lobbyist_registration_id), "\n")
cmp <- merge(old[, .(old_rows = .N), keyby = .(year = as.integer(year))], x[, .(new_rows = .N), keyby = year],
             by = "year", all = TRUE)
print(cmp)

OLD_COLS <- names(old)
COLS <- c(OLD_COLS, "lobbyist_name", "lobbyist_middle_name", "lobbyist_suffix", "lobbyist_firm_name",
  "lobbyist_zip_clients", "lobbyist_phone", "lobbyist_type", "lobbyist_designation", "lobbyist_status",
  "lobbyist_registration_end_date", "client_phone", "industry_trade_type", "business_type", "client_begin_date",
  "client_end_date", "client_status", "ceo_names", "fiscal_year", "lobbyist_state_clean", "client_state_clean")
stopifnot(all(COLS %in% names(x)), !anyDuplicated(COLS))
x[, o := .I]; setorder(x, year, o)
f <- write_out(x, "co_lobby_reg", COLS, min(x$year))
print(x[, .(rows = .N, lobbyists = uniqueN(primary_lobbyist_id), clients = uniqueN(client_name)), keyby = .(year, fiscal_year)])
