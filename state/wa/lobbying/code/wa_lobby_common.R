# Shared reading and firm-address code for the Washington lobbying builds (TAP 470 and the compensation dataset).
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here)
  library(jsonlite) })
wa <- here("state", "wa", "lobbying")
raw_dir <- path(wa, "data", "raw", "pdc_2026-12-05")
out_dir <- dir_create(path(wa, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
read_pdc <- function(f, head) {
  x <- fread(path(raw_dir, f), colClasses = "character", na.strings = NULL, encoding = "UTF-8")
  stopifnot(identical(names(x), head))
  dq <- sum(vapply(x, function(v) sum(str_detect(v, fixed('""')), na.rm = TRUE), 0))
  cat(f, ": values with doubled quotes left by fread, undone:", dq, "\n")
  for (j in names(x)) set(x, j = j, value = na_blank(str_replace_all(x[[j]], fixed('""'), '"')))
  x
}
# Firm contact details from the Lobbyist Agent Employers table (e7sd-jbuy): one row per filer_id, from its latest
# employment year. Address "street, CITY, ST, ZIP" split at the last three commas.
firm_contacts <- function() {
  a <- read_pdc("wa_lobby_agent_employers.csv", c("id", "filer_id", "lobbyist_firm_name", "lobbyist_phone",
    "lobbyist_email", "lobbyist_address", "employment_registration_id", "employment_registration_title", "employer_id",
    "employer_title", "agent_name", "agent_bio", "agent_pic_url", "employment_year", "lobbyist_firm_url",
    "employment_registration_url", "employer_url", "Training Certified", "agent_id"))
  a[, yr := as.integer(employment_year)]
  f <- a[order(filer_id, -yr)][, .SD[1], by = filer_id, .SDcols = c("lobbyist_address", "lobbyist_phone", "lobbyist_email")]
  m <- str_match(f$lobbyist_address, "^(.*),\\s*([^,]*),\\s*([^,]*),\\s*([^,]*)$")
  f[, `:=`(lobbyist_street = na_blank(m[, 2]), lobbyist_city = na_blank(m[, 3]), lobbyist_state = na_blank(m[, 4]),
           lobbyist_zip = na_blank(m[, 5]))]
  cat("firm addresses:", nrow(f), " not split:", f[!is.na(lobbyist_address) & is.na(lobbyist_street), .N], "\n")
  f[, address_clean := normal_address(lobbyist_street, abbs = usps_street, na_rep = TRUE)]
  f[, zip_clean := normal_zip(lobbyist_zip, na_rep = TRUE)]
  f[, state_clean := normal_state(lobbyist_state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state)]
  f[, city_norm := normal_city(lobbyist_city, abbs = usps_city, states = c("WA", "DC", "WASHINGTON"), na = invalid_city, na_rep = TRUE)]
  zc <- as.data.table(zipcodes)[, .(state_clean = state, zip_clean = zip, m = city)]
  f <- merge(f, zc, by = c("state_clean", "zip_clean"), all.x = TRUE, allow.cartesian = TRUE)
  f[, city_clean := fifelse(!is.na(m) & !is.na(city_norm) & (is_abbrev(city_norm, m) | str_dist(city_norm, m) == 1), m, city_norm)]
  f <- f[, .SD[1], by = filer_id]
  f[, lobbyist_phone_clean := normal_phone(lobbyist_phone)]
  for (v in c("zip_clean", "state_clean")) cat(v, "filled:", round(mean(!is.na(f[[v]])), 3), "\n")
  cat("city_clean valid:", round(mean(f$city_clean %in% c(valid_city, extra_city), na.rm = TRUE), 3), "\n")
  list(firms = f[, .(filer_id, lobbyist_address, lobbyist_phone, lobbyist_email, lobbyist_street, lobbyist_city,
                     lobbyist_state, lobbyist_zip, address_clean, city_clean, state_clean, zip_clean)],
       agents = a)
}
