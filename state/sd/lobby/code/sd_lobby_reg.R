# South Dakota lobbyist registrations, 2012-2027 (TAP dataset 235), December 2026.
#   Rscript state/sd/lobby/code/sd_lobby_reg.R > state/sd/lobby/code/sd_lobby_reg.log 2>&1   (from the repo root)
# Source: South Dakota Secretary of State, lobbyist search (sosenterprise.sd.gov/BusinessServices/Lobbyist/
# LobbyistSearch.aspx), scraped 2026-12-08 to data/raw/sos_scrape_2026-12-08/:
# - search_rows.jsonl: "All Years" searches by last-name substring (each under the site's 1,000-row cap); one row per
#   registration: year, registration number, status, lobbyist "Last, First", lobbyist "City, ST ZIP", phone and email,
#   employer, employer address and "City, ST ZIP".
# - details.jsonl: each registration's detail page (LobbyistRegistrationDetail.aspx): occupation, status, lobbyist
#   type, employment date, residence address, agent, registration date, authorization date, subject of legislation.
# One output row per registration (registration number x year). Values as published; dates as YYYY-MM-DD.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(jsonlite) })
sd <- here("state", "sd", "lobby")
raw <- path(sd, "data", "raw", "sos_scrape_2026-12-08")
out_dir <- dir_create(path(sd, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
read_jl <- function(f) rbindlist(lapply(readLines(f, encoding = "UTF-8"), fromJSON), fill = TRUE)

s <- read_jl(path(raw, "search_rows.jsonl"))
cat("search rows", nrow(s), "\n")
s[, c("q", "detail") := NULL]
s <- unique(s)
stopifnot(!anyDuplicated(s, by = c("registration_number", "year")))
d <- read_jl(path(raw, "details.jsonl"))
d[, c("registration_number", "year") := tstrsplit(key, "_")]
stopifnot(!anyDuplicated(d, by = c("registration_number", "year")))
cat("registrations", nrow(s), " detail pages", nrow(d), "\n")
for (j in names(s)) set(s, j = j, value = na_blank(s[[j]]))
for (j in names(d)) set(d, j = j, value = na_blank(d[[j]]))
x <- merge(s, d, by = c("registration_number", "year"), all.x = TRUE)
stopifnot(nrow(x) == nrow(s), !anyNA(x$key))

# ---- split combined cells ----
csz <- function(v) {
  m <- str_match(v, "^(.*?),?\\s*([A-Z]{2})\\s+([0-9-]{5,10})$")
  data.table(city = na_blank(str_remove(m[, 2], ",\\s*$")), state = m[, 3], zip = m[, 4])
}
l <- csz(x$lobbyist_city_state_zip); e <- csz(x$employer_city_state_zip)
x[, `:=`(lobbyist_city = l$city, lobbyist_state = l$state, lobbyist_zip = l$zip,
         employer_city = e$city, employer_state = e$state, employer_zip = e$zip)]
cat("city/state/zip not split: lobbyist", x[!is.na(lobbyist_city_state_zip) & is.na(lobbyist_state), .N],
    " employer", x[!is.na(employer_city_state_zip) & is.na(employer_state), .N], "\n")
print(head(x[!is.na(lobbyist_city_state_zip) & is.na(lobbyist_state), lobbyist_city_state_zip], 10))
print(head(x[!is.na(employer_city_state_zip) & is.na(employer_state), employer_city_state_zip], 10))
pe <- str_split(fcoalesce(x$lobbyist_phone_email, ""), "\n")
x[, `:=`(lobbyist_phone = na_blank(vapply(pe, function(z) paste(z[!str_detect(z, "@")], collapse = " "), "")),
         lobbyist_email = na_blank(vapply(pe, function(z) paste(z[str_detect(z, "@")], collapse = " "), "")))]
x[, lobbyist_phone_email := na_blank(str_replace_all(lobbyist_phone_email, "\\s*\n\\s*", " "))]

mdy <- function(v) format(as.IDate(v, format = "%m/%d/%Y"))
x[, `:=`(employment_date = mdy(txtEmploymentDate), employer_registration_date = mdy(txtRegistrationDate),
         authorization_date = mdy(txtAuthorizationDate))]
cat("unparsed dates:", sum(!is.na(x$txtEmploymentDate) & is.na(x$employment_date)),
    sum(!is.na(x$txtRegistrationDate) & is.na(x$employer_registration_date)),
    sum(!is.na(x$txtAuthorizationDate) & is.na(x$authorization_date)), "\n")
setnames(x, c("txtOccupation", "txtStatus", "txtSubject", "txtType", "txtAgentName", "txtLobbyistName",
              "txtResidenceAddress", "txtEmployerName", "txtEmployerAddress", "txtRegistrationStatus", "txtPhone",
              "txtEmail"),
         c("occupation", "status", "legislation_subject", "lobbyist_type", "agent_name", "detail_lobbyist_name",
           "detail_residence_address", "detail_employer_name", "detail_employer_address", "detail_registration_status",
           "detail_phone", "detail_email"))
cat("detail employer name differs from search row:", x[detail_employer_name != employer, .N],
    "; registration status differs:", x[str_to_upper(detail_registration_status) != str_to_upper(registration_status), .N], "\n")
print(x[, .N, keyby = .(registration_status)]); print(x[, .N, keyby = .(lobbyist_type)])

# ---- normalized columns (names as in the 2020 file) ----
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
memo <- function(f) function(v) { u <- unique(v); f(u)[match(v, u)] }
norm_city <- memo(function(v) normal_city(v, abbs = usps_city, states = c("SD", "DC", "SOUTH DAKOTA"),
                                          na = invalid_city, na_rep = TRUE))
x[, `:=`(lobbyist_zip5 = normal_zip(lobbyist_zip, na_rep = TRUE), employer_zip5 = normal_zip(employer_zip, na_rep = TRUE),
         lobbyist_state_clean = normal_state(lobbyist_state, abbreviate = TRUE, na_rep = TRUE),
         employer_state_clean = normal_state(employer_state, abbreviate = TRUE, na_rep = TRUE),
         employer_address_clean = memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))(employer_address))]
x[, lobbyist_city_clean := city_swap(norm_city(lobbyist_city), lobbyist_state_clean, lobbyist_zip5)]
x[, employer_city_clean := city_swap(norm_city(employer_city), employer_state_clean, employer_zip5)]
for (p in c("lobbyist_", "employer_")) {
  z <- x[[paste0(p, "zip5")]]; cc <- x[[paste0(p, "city_clean")]]; st <- x[[paste0(p, "state_clean")]]
  cat(p, "zip valid:", round(mean(na.omit(z) %in% valid_zip), 4), " city valid:",
      round(mean(na.omit(cc) %in% c(valid_city, extra_city)), 4), " state valid:", round(mean(na.omit(st) %in% valid_state), 4), "\n")
}
x[, year := as.integer(year)]
x[, na_flag := is.na(lobbyist) | is.na(employer) | is.na(authorization_date)]
cat("na_flag", sum(x$na_flag), " (no authorization date:", sum(is.na(x$authorization_date)), ")\n")
SRC <- setdiff(names(s), c("registration_number"))
x[, dupe_flag := duplicated(x, by = c(SRC, "employment_date")) | duplicated(x, by = c(SRC, "employment_date"), fromLast = TRUE)]
cat("dupe_flag", sum(x$dupe_flag), "\n")

OLD <- c("year", "registration_number", "registration_status", "lobbyist", "lobbyist_city_state_zip", "lobbyist_city",
  "lobbyist_state", "lobbyist_zip", "lobbyist_phone_email", "employer", "employer_address", "employer_city_state_zip",
  "employer_city", "employer_state", "employer_zip", "employment_date", "occupation", "status",
  "employer_registration_date", "authorization_date", "legislation_subject", "na_flag", "lobbyist_email",
  "lobbyist_phone", "lobbyist_zip5", "employer_zip5", "lobbyist_city_clean", "employer_city_clean",
  "employer_address_clean")
NEW <- c("lobbyist_type", "agent_name", "detail_registration_status", "lobbyist_state_clean", "employer_state_clean",
         "dupe_flag")
old <- fread(path(sd, "data", "prev", "sd_lob_reg_clean.csv"), colClasses = "character", na.strings = "")
stopifnot(identical(names(old), OLD))
print(merge(old[, .(file_2020 = .N), keyby = .(year = as.integer(year))], x[, .(sos_2026 = .N), keyby = year], all = TRUE))
ko <- unique(old[, .(r = as.integer(registration_number), y = as.integer(year))])
cat("2020-file registration numbers (by year) in the new build:",
    nrow(ko[x[, .(r = as.integer(registration_number), y = year)], on = c("r", "y"), nomatch = 0]), "of", nrow(ko), "\n")

setorder(x, year, employer, lobbyist, na.last = TRUE)
f <- path(out_dir, sprintf("sd_lobby_reg_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, c(OLD, NEW), with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(c(OLD, NEW)), "columns\n")
print(x[, .(rows = .N, employers = uniqueN(employer), lobbyists = uniqueN(lobbyist)), keyby = year])
