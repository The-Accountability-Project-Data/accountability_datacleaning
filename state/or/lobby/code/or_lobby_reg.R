# Oregon lobbyist registrations -- Oregon Government Ethics Commission, Electronic Filing System (EFS), December 2026.
# From the repo root:
#   Rscript state/or/lobby/code/or_lobby_reg.R > state/or/lobby/code/or_lobby_reg.log 2>&1
# Input: state/or/lobby/data/raw/ogec_2026-12-14/
#   or_reg_<period>.csv  EFS Records page (https://apps.oregon.gov/OGEC/EFS/Records), report type Registrations,
#                        filer type Lobbyist, each registration period 2014-2015 .. 2026-2027, "Export to CSV",
#                        downloaded Dec. 14, 2026 (files.tsv: bytes, rows, md5).
#   or_lobby_filers_20261214.json  the same page's Expenditures grids for lobbyists and for clients, each year
#                        2014-2026 (FilerID, names, quarterly totals), downloaded Dec. 14, 2026.
#   state/or/lobby/data/raw/efs_2026-12-15/{lobbyist,client}_profiles.csv  the EFS profile page of each filer ID
#                        (address, client contact), from parse_or_lobby.py.
# Output: state/or/lobby/data/clean/or_lobby_reg_<first>-<last>.csv (first and last years with >= 100 rows), UTF-8, one row per registration
#   (lobbyist x client x registration period, as exported).
#
# - Every column read as text and trimmed; blank -> missing; values otherwise as published.
# - registration_date M/D/YYYY -> YYYY-MM-DD.
# - lobbyist_name = first name + last name.
# - lobbyist_filer_id: the lobbyist grid's FilerID where the registration's last + first name (case ignored)
#   belongs to one FilerID, or, where it belongs to several, to the one FilerID with a grid year inside the
#   registration period. client_filer_id: the same with business_name (case and spacing ignored) and the client grid.
#   *_profile_url: the EFS profile page of that FilerID.
# - Addresses from that profile page (or_lobby_common.R): lobbyist_* and client_* address, city, state, ZIP as
#   published (city/state/ZIP split) and *_clean; the client profile's contact name and title.
# - year: the year of registration_date; with no date, the first year of the registration period.
# - na_flag: no lobbyist last name or no business name. dupe_flag: every copy of a row identical in all published
#   columns.
suppressMessages({library(here); library(jsonlite)})
here::i_am("state/or/lobby/code/or_lobby_reg.R")
source(here("state", "or", "lobby", "code", "or_lobby_common.R"))
raw_dir <- here("state", "or", "lobby", "data", "raw", "ogec_2026-12-14")
PROFILE <- "https://apps.oregon.gov/OGEC/EFS/Records/GetUserProfile?filerID=%s&reportType=Expenditures&filerType=%s"
HEADER <- c("Registration Period", "Last Name", "First Name", "Business Name", "Registration Status",
            "Registration Date")

## Read
files <- sort(list.files(raw_dir, "^or_reg_\\d{4}-\\d{4}\\.csv$", full.names = TRUE))
tsv <- grep("^or_reg_", readLines(file.path(raw_dir, "files.tsv")), value = TRUE)
expect <- fread(text = tsv, header = FALSE, sep = "\t", col.names = c("file", "bytes", "rows", "md5", "periods", "no_date"))
reg <- rbindlist(lapply(files, function(f) {
  d <- fread(f, colClasses = "character", encoding = "UTF-8", na.strings = NULL, strip.white = FALSE)
  stopifnot(identical(names(d), HEADER))
  n_exp <- expect[file == basename(f), rows]
  cat(sprintf("  %s: %5d rows (files.tsv %d)\n", basename(f), nrow(d), n_exp))
  stopifnot(nrow(d) == n_exp)
  d
}))
setnames(reg, c("registration_period", "last_name", "first_name", "business_name", "registration_status",
                "registration_date"))
for (v in names(reg)) set(reg, j = v, value = { s <- str_trim(reg[[v]]); s[s == ""] <- NA_character_; s })
cat("rows read:", nrow(reg), "\n")
stopifnot(all(grepl("^\\d{4}-\\d{4}$", reg$registration_period)))

## Dates and year
d <- as.IDate(reg$registration_date, format = "%m/%d/%Y")
stopifnot(all(is.na(reg$registration_date) | !is.na(d)))
reg[, registration_date := format(d)]
reg[registration_date == "NA", registration_date := NA_character_]
reg[, year := as.integer(substr(registration_date, 1, 4))]
cat("rows with no registration_date:", sum(is.na(reg$year)), "\n")
print(reg[is.na(year), .N, keyby = registration_status])
reg[is.na(year), year := as.integer(substr(registration_period, 1, 4))]
p1 <- as.integer(substr(reg$registration_period, 1, 4)); p2 <- as.integer(substr(reg$registration_period, 6, 9))
cat("dated rows whose year is outside the registration period:", sum(!is.na(reg$registration_date) & (reg$year < p1 | reg$year > p2)), "\n")
print(reg[!is.na(registration_date) & (year < p1 | year > p2), .N, keyby = .(registration_period, year)])

## Names
reg[, lobbyist_name := str_squish(paste(fcoalesce(first_name, ""), fcoalesce(last_name, "")))]
reg[lobbyist_name == "", lobbyist_name := NA_character_]

## Filer IDs from the Expenditures grids
g <- fromJSON(file.path(raw_dir, "or_lobby_filers_20261214.json"))$data
grid <- rbindlist(lapply(names(g), function(k) {
  r <- as.data.table(g[[k]]$rows)
  if (!nrow(r)) return(NULL)
  r[, .(kind = sub("_\\d{4}$", "", k), FilerID = as.character(FilerID), Year = as.integer(Year), LastName,
        FirstName, BusinessName)]
}))
key <- function(...) str_squish(str_to_lower(paste(...)))
reg[, `:=`(row = .I, p1 = as.integer(substr(registration_period, 1, 4)), p2 = as.integer(substr(registration_period, 6, 9)))]
# One FilerID for the name -> it ("name"); several -> the one with a grid year inside the registration period, when
# exactly one has ("name + period"); otherwise none.
match_ids <- function(rk, cand, what) {
  cand <- unique(cand)
  ids <- cand[, .(n_ids = uniqueN(FilerID), only = FilerID[1]), by = k]
  x <- merge(rk, ids, by = "k", all.x = TRUE)
  x[n_ids == 1, `:=`(id = only, how = "name")]
  amb <- x[n_ids > 1, .(row, k, p1, p2)]
  inp <- cand[amb, on = .(k, Year >= p1, Year <= p2), nomatch = 0L, .(row, FilerID)]
  inp <- unique(inp)[, .(n = .N, id1 = FilerID[1]), by = row][n == 1]
  x[inp, on = "row", `:=`(id = i.id1, how = "name + period")]
  x[is.na(n_ids), how := "name not in grid"]
  x[n_ids > 1 & is.na(id), how := "several FilerIDs"]
  cat(what, "matches:\n"); print(x[, .N, keyby = how])
  x[order(row), id]
}
reg[, lobbyist_filer_id := match_ids(reg[, .(row, k = key(last_name, "|", first_name), p1, p2)],
                                     grid[kind == "Lobbyist", .(k = key(LastName, "|", FirstName), FilerID, Year)],
                                     "lobbyist_filer_id")]
reg[, client_filer_id := match_ids(reg[, .(row, k = key(business_name), p1, p2)],
                                   grid[kind == "LobbyistClient", .(k = key(BusinessName), FilerID, Year)],
                                   "client_filer_id")]
cat("grid lobbyists:", uniqueN(grid[kind == "Lobbyist"]$FilerID), "| grid clients:",
    uniqueN(grid[kind == "LobbyistClient"]$FilerID), "\n")
cat(sprintf("lobbyist_filer_id: %d of %d rows; client_filer_id: %d of %d rows\n", sum(!is.na(reg$lobbyist_filer_id)),
            nrow(reg), sum(!is.na(reg$client_filer_id)), nrow(reg)))
cat("rows matched, by status:\n")
print(reg[, .(rows = .N, lobbyist_id = sum(!is.na(lobbyist_filer_id)), client_id = sum(!is.na(client_filer_id))),
          keyby = registration_status])
reg[, `:=`(row = NULL, p1 = NULL, p2 = NULL)]
reg[!is.na(lobbyist_filer_id), lobbyist_profile_url := sprintf(PROFILE, lobbyist_filer_id, "Lobbyist")]
reg[!is.na(client_filer_id), client_profile_url := sprintf(PROFILE, client_filer_id, "Lobbyist%20Client")]

## Flags
pub <- c("registration_period", "last_name", "first_name", "business_name", "registration_status", "registration_date")
reg[, na_flag := is.na(last_name) | is.na(business_name)]
reg[, dupe_flag := duplicated(reg, by = pub) | duplicated(reg, by = pub, fromLast = TRUE)]
cat("na_flag:", sum(reg$na_flag), "| dupe_flag:", sum(reg$dupe_flag), "\n")

## Summary
cat("\nrows by registration period and status:\n")
print(dcast(reg[, .N, by = .(registration_period, registration_status)], registration_period ~ registration_status,
            value.var = "N", fill = 0))
cat("\nrows by year:\n"); print(reg[, .(rows = .N, lobbyists = uniqueN(lobbyist_name), clients = uniqueN(business_name)), keyby = year])
cat("lobbyists (names):", uniqueN(reg$lobbyist_name), "| clients (business names):", uniqueN(reg$business_name), "\n")

## Addresses from the profiles
cat("\nprofiles\n")
lp <- lobbyist_profiles(); cp <- client_profiles()
n0 <- nrow(reg)
reg <- merge(reg, lp[, c("lobbyist_filer_id", ADDR("lobbyist")), with = FALSE], by = "lobbyist_filer_id", all.x = TRUE, sort = FALSE)
reg <- merge(reg, cp[, c("client_filer_id", "client_contact_name", "client_contact_title", ADDR("client")), with = FALSE],
             by = "client_filer_id", all.x = TRUE, sort = FALSE)
stopifnot(nrow(reg) == n0)
cat("rows with a lobbyist address:", sum(!is.na(reg$lobbyist_address)), "| with a client address:",
    sum(!is.na(reg$client_address)), "of", nrow(reg), "\n")

## Write
setcolorder(reg, c(pub, "lobbyist_name", "lobbyist_filer_id", "client_filer_id", "lobbyist_profile_url",
                   "client_profile_url", ADDR("lobbyist"), "client_contact_name", "client_contact_title", ADDR("client"),
                   "year", "na_flag", "dupe_flag"))
setorder(reg, registration_date, registration_period, last_name, first_name, business_name, na.last = TRUE)
write_out(reg, "or_lobby_reg")
