# Shared reading and cleaning for the Oregon lobbying builds (or_lobby_reg.R, or_lobby_exp.R), December 2026.
# Source: the Oregon Government Ethics Commission's Electronic Filing System (EFS), https://apps.oregon.gov/OGEC/EFS.
#   data/raw/ogec_2026-12-14/  registration exports and the Expenditures filer lists (Dec. 14, 2026)
#   data/raw/efs_2026-12-15/   tables parsed from the EFS profile and report pages (scrape_or_lobby.py, Dec. 14-15,
#                              2026; parse_or_lobby.py), text as published, each row with its page URL
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
or_dir <- here("state", "or", "lobby")
efs_dir <- path(or_dir, "data", "raw", "efs_2026-12-15")
out_dir <- dir_create(path(or_dir, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

read_efs <- function(f, head) {
  x <- fread(path(efs_dir, f), colClasses = "character", na.strings = NULL, encoding = "UTF-8")
  stopifnot(identical(names(x), head))
  for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))
  cat(f, nrow(x), "rows\n")
  x
}
# "$1,234.56" -> 1234.56; "($12.00)" -> -12
money <- function(s) {
  neg <- grepl("^\\(.*\\)$", s)
  t <- gsub("[$,()]", "", s); t[!is.na(t) & t == ""] <- NA
  n <- suppressWarnings(as.numeric(t)); stopifnot(all(is.na(t) | !is.na(n)))
  fifelse(neg, -n, n)
}
mdy <- function(s) { d <- as.IDate(s, format = "%m/%d/%Y"); stopifnot(all(is.na(s) | !is.na(d))); fifelse(is.na(d), NA_character_, format(d)) }
quarter_start <- function(y, q) sprintf("%d-%02d-01", y, 3L * q - 2L)
quarter_end <- function(y, q) format(as.IDate(sprintf("%d-%02d-01", y + (q == 4L), (3L * q) %% 12L + 1L)) - 1L)

# "Portland OR, 97204", "Portland, OR, 972041625", "Canby OR, 97013-____" -> city, state, ZIP (as published, the
# blank "-____" extension dropped). Values that don't parse stay in city.
split_csz <- function(v) {
  m <- str_match(v, "^(.*?),?\\s+([A-Za-z]{2}),?\\s+(\\d{5}(?:-?\\d{4})?)(?:-_+)?$")
  ok <- !is.na(m[, 1])
  cat("  city/state/ZIP parsed:", sum(ok), "of", sum(!is.na(v)), "\n")
  list(city = fifelse(ok, m[, 2], v), state = fifelse(ok, m[, 3], NA_character_), zip = fifelse(ok, m[, 4], NA_character_))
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
norm_city <- memo(function(v) normal_city(v, abbs = usps_city, states = c("OR", "DC", "OREGON"), na = invalid_city,
                                          na_rep = TRUE))
norm_state <- memo(function(v) normal_state(v, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))

# Profiles -> one row per filer ID: <p>_address, <p>_city, <p>_state, <p>_zip (as published, split) and
# <p>_address_clean, <p>_city_clean, <p>_state_clean, <p>_zip_clean.
clean_addr <- function(x, p) {
  g <- function(s) x[[paste0(p, "_", s)]]
  set(x, j = paste0(p, "_address_clean"), value = norm_addr(g("address")))
  set(x, j = paste0(p, "_zip_clean"), value = normal_zip(g("zip"), na_rep = TRUE))
  set(x, j = paste0(p, "_state_clean"), value = norm_state(g("state")))
  set(x, j = paste0(p, "_city_clean"), value = city_swap(norm_city(g("city")), g("state_clean"), g("zip_clean")))
  cat(" ", p, "zip valid:", round(mean(g("zip_clean") %in% valid_zip), 4),
      "| state valid:", round(mean(g("state_clean") %in% valid_state), 4),
      "| city valid:", round(mean(g("city_clean") %in% c(valid_city, extra_city)), 4), "\n")
  x
}
client_profiles <- function() {
  x <- read_efs("client_profiles.csv", c("filer_id", "Client / Employer Name", "Title", "Name", "Address",
                                          "City, State, Zip Code", "Legislative Interests", "Total Expended", "profile_url"))
  stopifnot(!anyDuplicated(x$filer_id))
  csz <- split_csz(x[["City, State, Zip Code"]])
  x <- x[, .(client_filer_id = filer_id, client_profile_name = `Client / Employer Name`, client_contact_name = Name,
             client_contact_title = Title, client_address = Address, client_city = csz$city, client_state = csz$state,
             client_zip = csz$zip, client_legislative_interests = `Legislative Interests`, client_profile_url = profile_url)]
  clean_addr(x, "client")
}
lobbyist_profiles <- function() {
  x <- read_efs("lobbyist_profiles.csv", c("filer_id", "Name", "Address", "City, State, Zip Code", "Total Expended",
                                            "Total Reimbursed", "Net Expenditures", "profile_url"))
  stopifnot(!anyDuplicated(x$filer_id))
  csz <- split_csz(x[["City, State, Zip Code"]])
  x <- x[, .(lobbyist_filer_id = filer_id, lobbyist_profile_name = Name, lobbyist_address = Address,
             lobbyist_city = csz$city, lobbyist_state = csz$state, lobbyist_zip = csz$zip,
             lobbyist_profile_url = profile_url)]
  clean_addr(x, "lobbyist")
}
ADDR <- function(p) paste0(p, c("_address", "_city", "_state", "_zip", "_address_clean", "_city_clean", "_state_clean",
                                "_zip_clean"))
flag_dupes <- function(x, by) duplicated(x, by = by) | duplicated(x, by = by, fromLast = TRUE)
# File name years: first and last years with >= min_rows rows (all years when none has that many).
write_out <- function(x, stem, min_rows = 100) {
  n <- x[!is.na(year), .N, keyby = year]; big <- n[N >= min_rows, year]; if (!length(big)) big <- n$year
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, min(big), max(big)))
  fwrite(x, f, na = "")
  cat("wrote", f, nrow(x), "rows,", ncol(x), "columns,", file.size(f), "bytes\n\n")
  invisible(f)
}
