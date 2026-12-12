# Connecticut lobbyist registrations 2009-2026 (TAP dataset 271), December 2026.
#   Rscript state/ct/lobby/code/ct_lobby_reg.R   (from the accountability_datacleaning root)
# One row per row of OSE's "Registrations by Client, Communicator, Bus Org and Registration Dates" for each two-year
# period: a client's registration of a communicator. A communicator is an individual lobbyist (in-house, or a member
# of a business organization) or, where Comm Type and Communicator Name are "1", the business organization itself.
# Joined, by period, to:
#  - All Registrants - Client, by client name: client address, phone, email, client registration and term dates;
#  - Communicator Lobbyist List, by last name, first name and organization (the business organization, or the client
#    for in-house lobbyists), else by last and first name where that name is listed once in the period: the
#    lobbyist's address, email, member type and status.
source(here::here("state", "ct", "lobby", "code", "ct_lobby_common.R"))

r <- read_report("reg_by_client")
setnames(r, c("Client Name", "Registration Date", "Comm Type", "Communicator Name", "Business Organization", "Client Status"),
         c("client_name", "registration_date", "comm_type", "communicator_name", "business_organization", "client_status"))
cat("registration rows:", nrow(r), "\n"); print(r[, .N, keyby = period])
# "1" = no value (Comm Type and Communicator Name on a business organization's own row; Client Status when active)
for (j in c("comm_type", "communicator_name", "client_status")) set(r, i = which(r[[j]] == "1"), j = j, value = NA_character_)
r[, registration_date := mdy_date(registration_date)]
r[, year := year(registration_date)]
# "LAST,FIRST (Terminated: MM/DD/YYYY)" -> communicator_status "Terminated: ...", last and first name (at the last comma)
r[, communicator_status := str_match(communicator_name, "\\((Terminated:[^)]*)\\)")[, 2]]
r[, communicator_name_clean := na_blank(str_remove(communicator_name, "\\s*\\(Terminated:[^)]*\\)"))]
r[, last_name := na_blank(str_match(communicator_name_clean, "^(.*),([^,]*)$")[, 2])]
r[, first_name := na_blank(str_match(communicator_name_clean, "^(.*),([^,]*)$")[, 3])]
r[is.na(last_name) & !is.na(communicator_name_clean), last_name := communicator_name_clean]
# The "to" party: the individual lobbyist ("FIRST LAST"), or the business organization on its own row.
r[, lobbyist_name := fcoalesce(na_blank(paste(fcoalesce(first_name, ""), fcoalesce(last_name, ""))), business_organization)]
r[, rid := .I]

cl <- clients()
r[, k := key(client_name)]
r <- merge(r, cl[, !c("client_name")], by = c("period", "k"), all.x = TRUE, sort = FALSE)
cat("rows with no client in the client list:", sum(is.na(r$client_registration_date) & is.na(r$client_address_1) & is.na(r$client_city)), "\n")

cm <- communicators()
cm_cols <- setdiff(names(cm), c("period", "k_last", "k_first", "k_org"))
r[, `:=`(k_last = key(last_name), k_first = key(first_name), k_org = key(fcoalesce(business_organization, client_name)))]
by_org <- unique(cm, by = c("period", "k_last", "k_first", "k_org"))
m1 <- by_org[r[!is.na(first_name)], on = c("period", "k_last", "k_first", "k_org"), nomatch = NULL][, c("rid", cm_cols), with = FALSE]
once <- cm[, if (.N == 1) .SD, by = .(period, k_last, k_first)]
m2 <- once[r[!is.na(first_name) & !rid %in% m1$rid], on = c("period", "k_last", "k_first"), nomatch = NULL][, c("rid", cm_cols), with = FALSE]
cat("individual lobbyist rows:", sum(!is.na(r$first_name)), " matched by name + organization:", nrow(m1),
    " by name only:", nrow(m2), "\n")
r <- merge(r, rbind(m1, m2), by = "rid", all.x = TRUE, sort = FALSE)
# Names on every individual row, from the registration (the list's spelling where matched)
r[, lobbyist_last_name := fcoalesce(lobbyist_last_name, last_name)]
r[, lobbyist_first_name := fcoalesce(lobbyist_first_name, first_name)]
stopifnot(nrow(r) == max(r$rid), !anyDuplicated(r$rid))

d <- setdiff(names(r), c("rid"))
r[, dupe_flag := duplicated(r, by = d) | duplicated(r, by = d, fromLast = TRUE)]
r[, na_flag := is.na(client_name) | is.na(lobbyist_name) | is.na(registration_date)]
cat("dupe_flag", sum(r$dupe_flag), " na_flag", sum(r$na_flag), "\n")

COLS <- c(  # the 2023 file's columns, in order, then new ones
  "lobbyist_last_name", "lobbyist_first_name", "lobbyist_street_address_1", "lobbyist_street_address_2", "lobbyist_city",
  "lobbyist_state", "lobbyist_zip", "lobbyist_email", "lobbyist_registration_date", "lobbyist_member_type",
  "lobbyist_status", "lobbyist_organisation_name", "lobbyist_year", "lobbyist_address_clean", "lobbyist_city_clean",
  "client_name", "client_address_1", "client_address_2", "client_city", "client_state", "client_zip", "client_phone",
  "client_email", "client_registration_date", "client_term_date", "client_communicator_type", "client_year",
  "client_phone_norm", "client_address_clean", "client_city_clean", "comm_type", "communicator_name",
  "business_organization", "client_status", "communicator_status", "communicator_name_clean",
  "period", "registration_date", "year", "lobbyist_name", "lobbyist_state_clean", "lobbyist_zip_clean",
  "client_state_clean", "client_zip_clean", "dupe_flag", "na_flag")
stopifnot(all(COLS %in% names(r)))
setorder(r, rid)
f <- path(out_dir, sprintf("ct_lobby_reg_%d-%d.csv", min(r$year, na.rm = TRUE), max(r$year, na.rm = TRUE)))
fwrite(r[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(r), "rows,", length(COLS), "columns\n")
print(r[, .N, keyby = year])
