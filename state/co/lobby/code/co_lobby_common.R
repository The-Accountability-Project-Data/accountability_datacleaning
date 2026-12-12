# Shared reading and cleaning for the Colorado lobbying builds (TAP datasets 244, 245 and the income dataset),
# December 2026. Source: Colorado Secretary of State "Professional Lobbyist" tables on data.colorado.gov (Socrata),
# downloaded 2026-12-05 to data/raw/cosos_2026-12-05/ (rows.csv exports; row counts equal the API counts):
#   co_lobby_clients.csv      vp65-spyn  Professional Lobbyist Clients
#   co_lobby_directory.csv    yk7f-aegj  Professional Lobbyist Directory
#   co_lobby_expenditures.csv synw-se9p  Professional Lobbyist Expenditures
#   co_lobby_income.csv       dxfk-9ifj  Professional Lobbyist Income
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
co <- here("state", "co", "lobby")
raw_dir <- path(co, "data", "raw", "cosos_2026-12-05")
out_dir <- dir_create(path(co, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

read_co <- function(f, head) {
  x <- fread(path(raw_dir, f), colClasses = "character", na.strings = NULL, encoding = "UTF-8")
  stopifnot(identical(names(x), head))
  for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))
  cat(f, nrow(x), "rows\n")
  x
}
iso <- function(v) format(as.IDate(substr(v, 1, 10), format = "%m/%d/%Y"))
# "2015-2016" -> 2015 (start) or 2016 (end)
fy_start <- function(v) as.integer(substr(v, 1, 4))
fy_end <- function(v) as.integer(substr(v, 6, 9))

DIR_HEAD <- c("lobbyistName", "lobbyistLastName", "lobbyistFirstName", "lobbyistMiddleName", "lobbyistSuffix",
  "lobbyistFirmName", "lobbyistAddress", "lobbyistCity", "lobbyistState", "lobbyistZip", "primaryLobbyistID",
  "lobbyistPhone", "fiscalYearsRegistered", "registrationEndDate", "lobbyistType", "lobbyistDesignation", "status",
  "runDate")
# One row per primary lobbyist ID: the lobbyist's address as the directory has it now.
directory <- function() {
  d <- read_co("co_lobby_directory.csv", DIR_HEAD)
  stopifnot(!anyDuplicated(d$primaryLobbyistID), !anyNA(d$primaryLobbyistID))
  d[, .(primary_lobbyist_id = primaryLobbyistID, lobbyist_middle_name = lobbyistMiddleName,
        lobbyist_suffix = lobbyistSuffix, lobbyist_address1 = lobbyistAddress, lobbyist_address2 = NA_character_,
        lobbyist_city = lobbyistCity, lobbyist_state = lobbyistState, lobbyist_zip = lobbyistZip,
        lobbyist_phone = lobbyistPhone, lobbyist_type = lobbyistType, lobbyist_designation = lobbyistDesignation,
        lobbyist_status = status, lobbyist_registration_end_date = iso(registrationEndDate))]
}

# Name columns kept from the 2023 build: lobbyist_last_name / lobbyist_first_name. Firms have no name parts in the
# source; as in the 2023 files, their name (lobbyistName) goes in lobbyist_last_name.
name_cols <- function(x) {
  x[, lobbyist_last_name := fifelse(is.na(lobbyistLastName) & is.na(lobbyistFirstName), lobbyistName, lobbyistLastName)]
  x[, lobbyist_first_name := lobbyistFirstName]
  x
}

zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
memo <- function(f) function(v) { u <- unique(v); f(u)[match(v, u)] }
norm_addr <- memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))
norm_city <- memo(function(v) normal_city(v, abbs = usps_city, states = c("CO", "DC", "COLORADO"), na = invalid_city,
                                          na_rep = TRUE))
norm_state <- memo(function(v) normal_state(v, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))
# Adds <p>_address_norm, <p>_zip5, <p>_state_clean, <p>_city_norm, <p>_city_clean (2023 names) from <p>_address1,
# <p>_city, <p>_state, <p>_zip.
clean_addr <- function(x, p) {
  g <- function(s) x[[paste0(p, "_", s)]]
  set(x, j = paste0(p, "_address_norm"), value = norm_addr(g("address1")))
  set(x, j = paste0(p, "_zip5"), value = normal_zip(g("zip"), na_rep = TRUE))
  set(x, j = paste0(p, "_state_clean"), value = norm_state(g("state")))
  set(x, j = paste0(p, "_city_norm"), value = norm_city(g("city")))
  set(x, j = paste0(p, "_city_clean"), value = city_swap(g("city_norm"), g("state_clean"), g("zip5")))
  cat(p, "zip5 valid:", round(mean(g("zip5") %in% valid_zip, na.rm = TRUE), 4),
      " state filled:", round(mean(!is.na(g("state_clean"))), 4),
      " city valid:", round(mean(g("city_clean") %in% c(valid_city, extra_city), na.rm = TRUE), 4), "\n")
  x
}
flag_dupes <- function(x, by) duplicated(x, by = by) | duplicated(x, by = by, fromLast = TRUE)
write_out <- function(x, stem, cols, first) {
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, first, max(x$year, na.rm = TRUE)))
  fwrite(x[, cols, with = FALSE], f, na = "")
  cat("wrote", f, nrow(x), "rows,", length(cols), "columns\n")
  f
}
