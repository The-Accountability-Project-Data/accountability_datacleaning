# Shared code for the Connecticut lobbying builds (ct_lobby_reg.R, ct_lobby_comp.R), December 2026.
# Source: Office of State Ethics (OSE), Lobbyist Registration Portal, Additional Reports,
# https://www.oseapps.ct.gov/NewLobbyist/PublicReports/AdditionalReports.aspx : each report's "Export to CSV" for each
# two-year registration period, 2009-2010 to 2025-2026, saved 2026-12-03 as
# state/ct/lobby/data/raw/ose/<report>_<period>.csv.
# Address cleaning as in the campaign finance builds: campfin normal_address / normal_zip / normal_state /
# normal_city, then a city swap against campfin's zipcodes where the normalized city is an abbreviation of, or one
# letter from, the ZIP code's city.
suppressPackageStartupMessages({
  library(data.table); library(campfin); library(stringr); library(fs); library(here)
})
raw_dir <- here("state", "ct", "lobby", "data", "raw", "ose")
out_dir <- dir_create(here("state", "ct", "lobby", "data", "clean"))
PERIODS <- sprintf("%d-%d", seq(2009, 2025, 2), seq(2010, 2026, 2))

# Values as published, trimmed; empty strings and the source's placeholders ("-" and "1" where a column has no value)
# become missing.
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v %in% c("", "-")] <- NA_character_; v }
read_report <- function(report) {
  rbindlist(lapply(PERIODS, function(p) {
    f <- path(raw_dir, sprintf("%s_%s.csv", report, p))
    x <- fread(f, colClasses = "character", encoding = "UTF-8", na.strings = NULL)
    for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))
    x[, period := p]
  }))
}
mdy_date <- function(v) as.IDate(as.Date(str_extract(v, "^\\d{1,2}/\\d{1,2}/\\d{4}"), format = "%m/%d/%Y"))
dollars <- function(x) as.numeric(str_remove_all(x, "[$,\\s]"))
key <- function(v) str_squish(str_to_upper(v))

zc <- as.data.table(zipcodes)
cache <- new.env()
memo <- function(name, keys, fun) {
  tab <- cache[[name]]
  u <- unique(keys); u <- u[!is.na(u)]
  new <- if (is.null(tab)) u else setdiff(u, tab$k)
  if (length(new)) { tab <- rbind(tab, data.table(k = new, val = fun(new))); setkey(tab, k); cache[[name]] <- tab }
  if (is.null(tab)) return(rep(NA_character_, length(keys)))
  tab[J(keys), val, on = "k"]
}
norm_address <- function(a) memo("addr", a, function(u) normal_address(u, abbs = usps_street, na_rep = TRUE))
norm_zip <- function(z) memo("zip", z, function(u) normal_zip(u, na_rep = TRUE))
norm_state <- function(s) memo("state", s, function(u) normal_state(u, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("CT", "DC", "CONNECTICUT"),
                                                                 na = invalid_city, na_rep = TRUE))
city_swap <- function(city_norm, state_norm, zip_norm) {
  q <- data.table(city_norm, state_norm, zip_norm)
  k <- unique(q)[!is.na(city_norm)]
  k <- merge(k, zc[, .(state_norm = state, zip_norm = zip, city_match = city)], by = c("state_norm", "zip_norm"),
             all.x = TRUE, allow.cartesian = TRUE)
  k[, swap := fifelse(!is.na(city_match) & (is_abbrev(city_norm, city_match) | str_dist(city_norm, city_match) == 1),
                      city_match, city_norm)]
  k <- k[, .(swap = swap[1]), by = .(city_norm, state_norm, zip_norm)]
  k[q, swap, on = c("city_norm", "state_norm", "zip_norm")]
}
# <prefix>_address_clean, _city_clean, _state_clean, _zip_clean from the street columns, city, state and ZIP
clean_addr <- function(x, prefix, streets, city, state, zip) {
  street <- do.call(paste, c(lapply(streets, function(s) fcoalesce(x[[s]], "")), sep = " "))
  set(x, j = paste0(prefix, "_address_clean"), value = norm_address(na_blank(street)))
  z <- norm_zip(x[[zip]]); s <- norm_state(x[[state]])
  set(x, j = paste0(prefix, "_zip_clean"), value = z)
  set(x, j = paste0(prefix, "_state_clean"), value = s)
  set(x, j = paste0(prefix, "_city_clean"), value = city_swap(norm_city(x[[city]]), s, z))
  invisible(x)
}

# Lookup tables, one row per key and period.
# Clients (All Registrants - Client): by client name; a name listed more than once in a period keeps its latest
# registration.
clients <- function() {
  cl <- read_report("all_registrants_client")
  setnames(cl, c("Client Name", "Address 1", "Address 2", "City", "State", "ZIP", "Phone", "Email", "Registration Date",
                 "Term Date", "Communicator Type"),
           c("client_name", "client_address_1", "client_address_2", "client_city", "client_state", "client_zip",
             "client_phone", "client_email", "client_registration_date", "client_term_date", "client_communicator_type"))
  cl[, client_registration_date := mdy_date(client_registration_date)]
  cl[, client_term_date := mdy_date(client_term_date)]
  cl[, k := key(client_name)]
  setorder(cl, period, k, -client_registration_date)
  cat("client list rows:", nrow(cl), " names listed twice or more in a period:", sum(duplicated(cl, by = c("period", "k"))), "\n")
  cl <- unique(cl, by = c("period", "k"))
  cl[, client_year := year(client_registration_date)]
  cl[, client_phone_norm := normal_phone(client_phone)]
  clean_addr(cl, "client", c("client_address_1", "client_address_2"), "client_city", "client_state", "client_zip")
  cl
}
# Communicators (Communicator Lobbyist List): individual lobbyists with their organization (the business organization
# for its members, the client for in-house lobbyists).
communicators <- function() {
  cm <- read_report("communicator_list")
  setnames(cm, c("Last Name", "First Name", "Street Address 1", "Street Address 2", "City", "State", "ZIP", "Email",
                 "Registration Date", "Member Type", "Status", "Organisation Name"),
           c("lobbyist_last_name", "lobbyist_first_name", "lobbyist_street_address_1", "lobbyist_street_address_2",
             "lobbyist_city", "lobbyist_state", "lobbyist_zip", "lobbyist_email", "lobbyist_registration_date",
             "lobbyist_member_type", "lobbyist_status", "lobbyist_organisation_name"))
  cm[, lobbyist_registration_date := mdy_date(lobbyist_registration_date)]
  cm[, lobbyist_year := year(lobbyist_registration_date)]
  cm[, `:=`(k_last = key(lobbyist_last_name), k_first = key(lobbyist_first_name), k_org = key(lobbyist_organisation_name))]
  setorder(cm, period, k_last, k_first, k_org, -lobbyist_registration_date)
  clean_addr(cm, "lobbyist", c("lobbyist_street_address_1", "lobbyist_street_address_2"), "lobbyist_city",
             "lobbyist_state", "lobbyist_zip")
  cm
}
