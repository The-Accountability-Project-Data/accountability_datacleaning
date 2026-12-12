# Connecticut lobbyist compensation 2009-2026 (TAP dataset 272), December 2026.
#   Rscript state/ct/lobby/code/ct_lobby_comp.R   (from the accountability_datacleaning root)
# OSE's "Communicator Detail Compensation" for each two-year period: one row per communicator (an individual lobbyist
# or a business organization) x client x type of lobbying (Administrative / Legislative), with compensation, sales
# tax, reimbursed expenses and total for the period. The report has no date. "ClientTotal" rows (each communicator x
# client's subtotal) are dropped. `session` is the period; `year` is its first year.
# Joined, by period: the client's address from All Registrants - Client (by client name); an individual lobbyist's
# address from the Communicator Lobbyist List, by "FIRST LAST" where that name is listed once in the period.
source(here::here("state", "ct", "lobby", "code", "ct_lobby_common.R"))

x <- read_report("comm_detail_comp")
setnames(x, c("Communicator", "Client", "Selected Type", "Comp Amt", "Sales Tax", "Exp Reimb", "Total"),
         c("communicator", "client", "selected_type", "comp_amt", "sales_tax", "exp_reimb", "total"))
cat("rows:", nrow(x), "\n"); print(x[, .N, keyby = selected_type])
x <- x[selected_type != "ClientTotal" | is.na(selected_type)]
cat("rows after dropping ClientTotal:", nrow(x), "\n")
for (j in c("comp_amt", "sales_tax", "exp_reimb", "total")) set(x, j = j, value = dollars(x[[j]]))
x[, session := period]
x[, year := as.integer(substr(period, 1, 4))]
x[, rid := .I]

cl <- clients()
x[, k := key(client)]
cc <- c("client_address_1", "client_address_2", "client_city", "client_state", "client_zip", "client_phone",
        "client_email", "client_year", "client_address_clean", "client_city_clean", "client_state_clean", "client_zip_clean")
x <- merge(x, cl[, c("period", "k", cc), with = FALSE], by = c("period", "k"), all.x = TRUE, sort = FALSE)

cm <- communicators()
cm[, k_full := key(paste(lobbyist_first_name, lobbyist_last_name))]
once <- cm[, if (.N == 1) .SD, by = .(period, k_full)]
lc <- c("lobbyist_year", "lobbyist_address_clean", "lobbyist_city_clean", "lobbyist_state", "lobbyist_zip",
        "lobbyist_email", "lobbyist_state_clean", "lobbyist_zip_clean")
x[, k_full := key(communicator)]
x <- merge(x, once[, c("period", "k_full", lc), with = FALSE], by = c("period", "k_full"), all.x = TRUE, sort = FALSE)
cat("rows with a lobbyist address:", sum(!is.na(x$lobbyist_address_clean) | !is.na(x$lobbyist_city_clean)),
    " with a client address:", sum(!is.na(x$client_address_clean) | !is.na(x$client_city_clean)), "\n")
stopifnot(!anyDuplicated(x$rid))

d <- setdiff(names(x), c("rid"))
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
x[, na_flag := is.na(communicator) | is.na(client) | is.na(total)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

COLS <- c(  # the 2023 file's columns, in order, then new ones
  "communicator", "client", "selected_type", "comp_amt", "sales_tax", "exp_reimb", "total", "session", "client_year",
  "lobbyist_year", "client_address_clean", "client_phone", "client_city_clean", "client_email", "client_zip",
  "client_state", "lobbyist_city_clean", "lobbyist_address_clean", "lobbyist_state", "lobbyist_zip", "lobbyist_email",
  "dupe_flag",
  "year", "client_address_1", "client_address_2", "client_city", "client_state_clean", "client_zip_clean",
  "lobbyist_state_clean", "lobbyist_zip_clean", "na_flag")
stopifnot(all(COLS %in% names(x)))
setorder(x, rid)
f <- path(out_dir, sprintf("ct_lobby_comp_%d-%d.csv", min(x$year), max(as.integer(substr(x$session, 6, 9)))))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(rows = .N, total = sum(total, na.rm = TRUE)), keyby = session])
