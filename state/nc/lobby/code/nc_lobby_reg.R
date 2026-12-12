# North Carolina lobbyists and principals 1993-2025 (TAP dataset 234), December 2026.
#   Rscript state/nc/lobby/code/nc_lobby_reg.R > state/nc/lobby/code/nc_lobby_reg.log 2>&1   (from the repo root)
# Source: North Carolina Secretary of State, Lobbying Download (https://www.sosnc.gov/online_services/lobbying/download),
# downloaded 2026-12-04 to data/raw/sosnc_2026-12-04/: "All previous terms (Text)" -> nc_lobby_previous_terms.txt
# (1993-1994 .. 2024) and "2026 (Text)" -> nc_lobby_current_term.txt, which holds term 2025 (the Excel copy,
# nc_lobby_current_term.xlsx, also holds 2025 only). Tab-delimited, UTF-8, CRLF.
# The header names 25 columns; every data line has 27 fields. Each address takes three fields (lines 1-3), and the
# last two fields (always blank, always "False") match no header name and are dropped. Fields are read by position.
# One output row per lobbyist x principal x term, as published. Output columns: the previous file's 35, in order,
# then lobby_address3, prin_address3, year, term_start_year, term_end_year.
# - year = first year of the term ("1993-1994" -> 1993; "2025" -> 2025).
# - Addresses: lines 1-3 joined and normalized with campfin; ZIP to 5 digits; state abbreviated (invalid -> NA in the
#   clean column); city normalized, then swapped for the ZIP code's city where it is an abbreviation of, or one letter
#   from, it. The 2023 build's hand fixes from a geocoding check are not repeated.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
nc <- here("state", "nc", "lobby")
raw_dir <- path(nc, "data", "raw", "sosnc_2026-12-04")
out_dir <- dir_create(path(nc, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

HEAD <- c("Term", "LobbyName", "LobbyPrefix", "LobbyFirst", "LobbyMid", "LobbyLast", "LobbySuffix", "LobbyFirm",
  "LobbyAddress", "LobbyCity", "LobbyState", "LobbyZip", "LobbyPhone", "Principal", "PrinOfficer", "PrinTitle",
  "PrinAddress", "PrinCity", "PrinState", "PrinZip", "PrinPhone", "SqlLogUserId", "SqlLogUserIp", "SqlLogUserName",
  "ReadOnlySearch")
POS <- c("term", "lobby_name", "lobby_prefix", "lobby_first", "lobby_mid", "lobby_last", "lobby_suffix", "lobby_firm",
  "lobby_address1", "lobby_address2", "lobby_address3", "lobby_city", "lobby_state", "lobby_zip", "lobby_phone",
  "principal", "prin_officer", "prin_title", "prin_address1", "prin_address2", "prin_address3", "prin_city",
  "prin_state", "prin_zip", "prin_phone", "x26", "x27")
read_nc <- function(f) {
  l <- readLines(path(raw_dir, f), encoding = "UTF-8", warn = FALSE)
  l <- sub("\r$", "", l)
  stopifnot(identical(strsplit(l[1], "\t")[[1]], HEAD))
  p <- strsplit(l[-1], "\t", fixed = TRUE)
  p <- lapply(p, function(v) { length(v) <- 27L; v })   # strsplit drops trailing empty fields
  stopifnot(all(lengths(strsplit(paste0(l[-1], "\tEND"), "\t", fixed = TRUE)) == 28L))
  x <- as.data.table(do.call(rbind, p)); setnames(x, POS)
  x[, source_file := f]
}
x <- rbind(read_nc("nc_lobby_previous_terms.txt"), read_nc("nc_lobby_current_term.txt"))
for (j in setdiff(names(x), "source_file")) set(x, j = j, value = na_blank(x[[j]]))
stopifnot(all(is.na(x$x26)), all(x$x27 == "False"), all(is.na(x$prin_title)))
x[, c("x26", "x27") := NULL]
cat("rows:", nrow(x), "\n"); print(x[, .N, keyby = .(source_file, term)])
stopifnot(!anyNA(x$term), all(str_detect(x$term, "^\\d{4}(-\\d{4})?$")))
x[, term_start_year := as.integer(substr(term, 1, 4))]
x[, term_end_year := as.integer(str_sub(term, -4))]
x[, year := term_start_year]

# previous file, for comparison by term
old <- fread(path(nc, "data", "prev", "nc_lobby_reg_clean.csv"), colClasses = "character", na.strings = "")
cmp <- merge(old[, .(old_rows = .N), by = term], x[, .(new_rows = .N), by = term], by = "term", all = TRUE)
print(cmp[order(term)])
key <- c("term", "lobby_name", "principal")
cat("old term x lobbyist x principal keys not in new:", nrow(fsetdiff(unique(old[, ..key]), unique(x[, ..key]))),
    " new not in old (terms to 2023):", nrow(fsetdiff(unique(x[term_end_year <= 2023, ..key]), unique(old[, ..key]))), "\n")

# clean columns
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
addr <- function(a, b, c) normal_address(na_blank(paste(fcoalesce(a, ""), fcoalesce(b, ""), fcoalesce(c, ""))),
                                         abbs = usps_street, na_rep = TRUE)
x[, lobby_address_norm := addr(lobby_address1, lobby_address2, lobby_address3)]
x[, prin_addr_norm := addr(prin_address1, prin_address2, prin_address3)]
x[, lobby_phone_norm := normal_phone(lobby_phone)]
x[, prin_phone_norm := normal_phone(prin_phone)]
x[, lobby_zip5 := normal_zip(lobby_zip, na_rep = TRUE)]
x[, prin_zip5 := normal_zip(prin_zip, na_rep = TRUE)]
x[, lobby_state_clean := normal_state(lobby_state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state)]
x[, prin_state_clean := normal_state(prin_state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state)]
nc_city <- function(v) normal_city(v, abbs = usps_city, states = c("NC", "DC", "NORTH CAROLINA"), na = invalid_city, na_rep = TRUE)
x[, lobby_city_clean := city_swap(nc_city(lobby_city), lobby_state_clean, lobby_zip5)]
x[, prin_city_clean := city_swap(nc_city(prin_city), prin_state_clean, prin_zip5)]
for (v in c("lobby_zip5", "prin_zip5")) cat(v, "valid:", round(mean(x[[v]] %in% valid_zip, na.rm = TRUE), 4), "\n")
for (v in c("lobby_state_clean", "prin_state_clean")) cat(v, "filled:", round(mean(!is.na(x[[v]])), 4), "\n")
for (v in c("lobby_city_clean", "prin_city_clean"))
  cat(v, "valid:", round(mean(x[[v]] %in% c(valid_city, extra_city), na.rm = TRUE), 4), "\n")

SRC <- c(POS[1:25][!POS[1:25] %in% c("x26", "x27")])
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(lobby_name) | is.na(lobby_city) | is.na(prin_city)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

COLS <- c(names(old), "lobby_address3", "prin_address3", "year", "term_start_year", "term_end_year")
stopifnot(all(COLS %in% names(x)))
x[, o := .I]; setorder(x, term_start_year, o)
f <- path(out_dir, sprintf("nc_lobby_reg_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(rows = .N, lobbyists = uniqueN(lobby_name), principals = uniqueN(principal)), keyby = .(year, term)])
