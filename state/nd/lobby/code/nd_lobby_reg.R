# North Dakota lobbyist registrations, registration years 2014-2015 to 2026-2027 (TAP dataset 236), December 2026.
#   Rscript state/nd/lobby/code/nd_lobby_reg.R > state/nd/lobby/code/nd_lobby_reg.log 2>&1   (from the repo root)
# Source: North Dakota Secretary of State, registered lobbyists, one CSV per registration year (July 1 - June 30),
# https://firststop.sos.nd.gov/api/list/csv/<first year>, saved from a browser 2026-12-08 as
# data/raw/sos_2026-12-08/Lobbyists_<YYYY>-<YYYY>.csv. One row per lobbyist x organization represented.
# - Values as published. year = the registration year's first year (as in the 2020 file: "2015" = 2015-2016).
# - The 2020 file's 28 columns come first, in order; new columns follow.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
nd <- here("state", "nd", "lobby")
raw_dir <- path(nd, "data", "raw", "sos_2026-12-08")
out_dir <- dir_create(path(nd, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

fs <- dir_ls(raw_dir, regexp = "Lobbyists_\\d{4}-\\d{4}\\.csv$")
SRC <- c("LAST_NAME", "FIRST_NAME", "MIDDLE_NAME", "REG_NUM", "ADDR1", "ADDR2", "ADDR3", "CITY", "STATE", "POSTAL_CODE",
         "PHONE", "EMAIL", "ORG", "ORG_ADDR1", "ORG_ADDR2", "ORG_ADDR3", "ORG_CITY", "ORG_STATE", "ORG_POSTAL_CODE",
         "ORG_PHONE")
x <- rbindlist(lapply(fs, function(f) {
  d <- fread(f, colClasses = "character", encoding = "UTF-8", na.strings = NULL)
  d <- d[, names(d) != "" & !str_detect(names(d), "^V\\d+$"), with = FALSE]   # trailing comma -> empty last column
  stopifnot(identical(names(d), SRC))
  d[, registration_year := str_match(path_file(f), "(\\d{4}-\\d{4})")[, 2]]
  cat(path_file(f), nrow(d), "rows\n")
  d
}))
setnames(x, SRC, str_to_lower(SRC))
for (j in str_to_lower(SRC)) set(x, j = j, value = na_blank(x[[j]]))
x[, year := as.integer(substr(registration_year, 1, 4))]
stopifnot(!anyNA(x$year), all(x$year == as.integer(substr(x$registration_year, 6, 9)) - 1L))

# ---- normalized columns (as in the 2020 file) ----
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
paste_na <- function(...) na_blank(do.call(paste, c(lapply(list(...), fcoalesce, ""), sep = " ")))
x[, `:=`(postal_code_norm = normal_zip(postal_code, na_rep = TRUE),
         org_postal_code_norm = normal_zip(org_postal_code, na_rep = TRUE),
         full_address_norm = normal_address(paste_na(addr1, addr2, addr3), abbs = usps_street, na_rep = TRUE),
         full_org_address_norm = normal_address(paste_na(org_addr1, org_addr2, org_addr3), abbs = usps_street,
                                                na_rep = TRUE),
         phone_norm = normal_phone(phone), org_phone_norm = normal_phone(org_phone),
         state_clean = normal_state(state, abbreviate = TRUE, na_rep = TRUE),
         org_state_clean = normal_state(org_state, abbreviate = TRUE, na_rep = TRUE))]
ncity <- function(v) normal_city(v, abbs = usps_city, states = c("ND", "DC", "NORTH DAKOTA"), na = invalid_city,
                                 na_rep = TRUE)
x[, city_clean := city_swap(ncity(city), state_clean, postal_code_norm)]
x[, org_city_clean := city_swap(ncity(org_city), org_state_clean, org_postal_code_norm)]
for (q in c("", "org_"))
  cat(q, "zip valid:", round(mean(x[[paste0(q, "postal_code_norm")]] %in% valid_zip, na.rm = TRUE), 4),
      " city valid:", round(mean(x[[paste0(q, "city_clean")]] %in% c(valid_city, extra_city), na.rm = TRUE), 4),
      " state valid:", round(mean(x[[paste0(q, "state_clean")]] %in% valid_state, na.rm = TRUE), 4), "\n")

KEY <- c(str_to_lower(SRC), "registration_year")
x[, dupe_flag := duplicated(x, by = KEY) | duplicated(x, by = KEY, fromLast = TRUE)]
x[, na_flag := is.na(last_name) | is.na(org)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

OLD <- c("last_name", "first_name", "middle_name", "reg_num", "addr1", "addr2", "addr3", "city", "state", "postal_code",
  "phone", "email", "org", "org_addr1", "org_addr2", "org_addr3", "org_city", "org_state", "org_postal_code",
  "org_phone", "year", "dupe_flag", "postal_code_norm", "org_postal_code_norm", "full_address_norm",
  "full_org_address_norm", "phone_norm", "org_phone_norm")
NEW <- c("registration_year", "state_clean", "city_clean", "org_state_clean", "org_city_clean", "na_flag")
old <- fread(path(nd, "data", "prev", "nd_lobby_reg_clean.csv"), colClasses = "character", na.strings = "")
stopifnot(identical(names(old), OLD))

# comparison with the 2020 file (2015-2019)
cmp <- merge(old[, .(file_2020 = .N), keyby = .(year = as.integer(year))], x[, .(sos_2026 = .N), keyby = year], all = TRUE)
print(cmp)
k <- c("year", "reg_num", "org")
o <- unique(old[, .(year = as.integer(year), reg_num, org = str_to_upper(str_squish(org)))])
n <- unique(x[, .(year, reg_num, org = str_to_upper(org))])
cat("2020-file (year, registration number, organization) also in the new files:", nrow(o[n, on = k, nomatch = 0]),
    "of", nrow(o), "\n")

setorder(x, year, last_name, first_name, org, na.last = TRUE)
f <- path(out_dir, sprintf("nd_lobby_reg_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, c(OLD, NEW), with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(c(OLD, NEW)), "columns\n")
print(x[, .(rows = .N, lobbyists = uniqueN(reg_num), organizations = uniqueN(org)), keyby = .(year, registration_year)])
