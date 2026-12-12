# Georgia lobbyist registrations, 2001-2026 (TAP dataset 344), December 2026.
#   Rscript state/ga/lobby/code/ga_lobby_reg.R > state/ga/lobby/code/ga_lobby_reg.log 2>&1   (from the repo root)
# Sources (Georgia Government Transparency and Campaign Finance Commission, three systems):
# - 2001-2003 and 2006-2021: the rows of the 2023 build (data/prev/ga_lobby_reg_clean_2001_2003.csv and
#   ga_lobby_reg_clean_2006_2022.csv, from media.ethics.ga.gov rosters), values as published there. 2004-2005 rosters
#   are empty. The 2022 rows are replaced by the 2022 roster downloaded again.
# - 2022-2023: legacy site rosters (media.ethics.ga.gov), downloaded 2026-12-04 to data/raw/ga_2026-12-04/:
#   ga_legacy_LR_<year>.xls (lobbyist roster: lobbyist x association x lobbying level) and ga_legacy_LGR_<year>.xls
#   (group roster), HTML tables. The group roster's address is joined as grp_* by association, filer ID,
#   registration date and year, as in the 2023 build.
# - 2024-2025: EFile (recordsearch.ethics.ga.gov). Lobbyist list and each lobbyist registration's client list from
#   the site's public API, 2026-12-09 (data/raw/efile_clients_2026-12-09/); client addresses from the client export
#   of 2026-12-04 (ga_efile_clients.csv), matched by client name and year where the name is unique in that year.
# - 2026: PeachFile (peachfile.ethics.ga.gov) lobbyist index export, 2026-12-04 (ga_peachfile_lobbyist_index_2026.csv):
#   lobbyist x client ("on behalf of"), no lobbyist state and no client address.
# One row per lobbyist x association (client) x lobbying level (legacy) or lobbyist x client x year (EFile,
# PeachFile; lobbying_level = the lobbyist's lobbying types). Filer IDs as published: legacy "L2005...." IDs, EFile and
# PeachFile filing entity IDs (numbers). year = roster or lobbying year.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(xml2); library(jsonlite) })
ga <- here("state", "ga", "lobby")
raw <- path(ga, "data", "raw", "ga_2026-12-04")
api <- path(ga, "data", "raw", "efile_clients_2026-12-09")
out_dir <- dir_create(path(ga, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
blank_all <- function(d) { for (j in names(d)) set(d, j = j, value = na_blank(as.character(d[[j]]))); d }

# ---- old build (2001-2003, 2006-2021) ----
old <- fread(path(ga, "data", "prev", "ga_lobby_reg_clean_2006_2022.csv"), colClasses = "character", na.strings = "")
early <- fread(path(ga, "data", "prev", "ga_lobby_reg_clean_2001_2003.csv"), colClasses = "character", na.strings = "")
OLD <- names(old)
cat("2023 build: 2006-2022", nrow(old), " 2001-2003", nrow(early), "\n")
setnames(early, c("address", "address_1", "level"), c("address1", "address2", "lobbying_level"))
early[, phone_clean := NULL]
keep_old <- rbind(early, old[year <= "2021"], fill = TRUE)
keep_old[, source := fifelse(year <= "2003", "2023 build (Ros_2003_2001.xls)", "2023 build (legacy rosters)")]

# ---- 2022-2023 legacy rosters ----
read_tb <- function(f) {
  h <- read_html(f, encoding = "UTF-8")
  tr <- xml_find_all(h, "//table//tr")
  cells <- lapply(tr, function(r) xml_text(xml_find_all(r, "./td|./th")))
  d <- as.data.table(do.call(rbind, lapply(cells[-1], function(z) { length(z) <- length(cells[[1]]); z })))
  setnames(d, cells[[1]]); blank_all(d)
}
snake <- function(v) str_to_lower(str_replace_all(str_replace_all(v, "([a-z])([A-Z])", "\\1_\\2"), "[^A-Za-z0-9]+", "_"))
mdy_hms <- function(v) format(as.IDate(as.POSIXct(v, format = "%m/%d/%Y %I:%M:%S %p", tz = "UTC")))
leg <- rbindlist(lapply(2022:2023, function(y) {
  lr <- read_tb(path(raw, sprintf("ga_legacy_LR_%d.xls", y))); setnames(lr, snake(names(lr)))
  lg <- read_tb(path(raw, sprintf("ga_legacy_LGR_%d.xls", y))); setnames(lg, snake(names(lg)))
  lr[, year := as.character(y)]; lg[, year := as.character(y)]
  cat(y, "LR", nrow(lr), "LGR", nrow(lg), "\n")
  g <- unique(lg[, .(association, filer_id, grp_address1 = address1, grp_address2 = address2, grp_phone = phone,
                     grp_city = city, grp_state = state, grp_zip = zip, date_registered, year)])
  g <- g[!duplicated(g, by = c("association", "filer_id", "date_registered", "year"))]
  lr[, rid := .I]
  x <- merge(lr, g, by = c("association", "filer_id", "date_registered", "year"), all.x = TRUE, sort = FALSE)
  stopifnot(nrow(x) == nrow(lr))
  setorder(x, rid); x[, rid := NULL]
  x
}))
setnames(leg, "public_email", "public_e_mail")   # the 2023 build's name
leg[, `:=`(date_registered = mdy_hms(date_registered), date_terminated = mdy_hms(date_terminated),
           payment_exceeds = toupper(payment_exceeds), source = "legacy roster 2026-12-04")]
cat("legacy rows with a group roster address:", leg[!is.na(grp_address1), .N], "of", nrow(leg), "\n")

# ---- 2024-2025 EFile ----
grid <- rbindlist(lapply(readLines(path(api, "lobbyists_grid.jsonl")), function(l) as.data.table(fromJSON(l))), fill = TRUE)
cl <- lapply(readLines(path(api, "clients.jsonl")), fromJSON)
items <- rbindlist(lapply(cl, function(z) if (length(z$items)) cbind(guid = z$guid, as.data.table(z$items)) else NULL), fill = TRUE)
items <- merge(items, grid[, .(guid, filingEntityId, gyear = lobbyingYear, lastName, firstName, middleName, addressLine1,
                               addressLine2, city, stateCode, zipCode, lobbyingTypes_l = lobbyingTypes, registeredDate_l = registeredDate)],
               by = "guid")
cat("client-list items", nrow(items), "; for the registration's own year", items[lobbyingYear == gyear, .N], "\n")
ef <- items[lobbyingYear == gyear]
ef <- ef[!duplicated(ef, by = c("filingEntityId", "lobEmployerGuid", "lobbyingYear"))]
ce <- fread(path(raw, "ga_efile_clients.csv"), skip = 1, colClasses = "character", na.strings = "")
setnames(ce, snake(names(ce))); ce <- blank_all(ce)
ce[, k := paste(str_to_upper(client_name), lobbying_year)]
ceu <- ce[, if (.N == 1) .SD, by = k]
ef[, k := paste(str_to_upper(str_squish(employerName)), lobbyingYear)]
ef <- merge(ef, ceu[, .(k, grp_address1 = client_address_line1, grp_address2 = client_address_line2, grp_city = client_city,
                        grp_state = client_state, grp_zip = client_zip_code)], by = "k", all.x = TRUE, sort = FALSE)
cat("EFile pairs", nrow(ef), "; with a client address (unique name match):", ef[!is.na(grp_address1), .N], "\n")
iso <- function(v) substr(v, 1, 10)
efr <- blank_all(ef[, .(filer_id = filingEntityId, last_name = lastName, first_name = firstName, middle_name = middleName,
  address1 = addressLine1, address2 = addressLine2, city, state = stateCode, zip = zipCode, association = employerName,
  payment_exceeds = toupper(as.character(isAmountExceeding)), date_registered = iso(registeredDate),
  date_terminated = iso(terminatedDate), lobbying_level = lobbyingTypes_l, year = as.character(lobbyingYear),
  grp_address1, grp_address2, grp_city, grp_state, grp_zip, business_interest = businessOrOccupation,
  lobbyist_registered = iso(registeredDate_l))])
efr[, source := "EFile API 2026-12-09"]

# ---- 2026 PeachFile ----
pf <- fread(path(raw, "ga_peachfile_lobbyist_index_2026.csv"), skip = 1, colClasses = "character", na.strings = "")
setnames(pf, snake(names(pf))); pf <- blank_all(pf)
print(names(pf))
pf[, lobbyist_zip := str_remove_all(lobbyist_zip, '^="|"$')]
pfr <- pf[, .(filer_id = filing_entity_id, last_name = lobbyist_last_name, first_name = lobbyist_first_name,
  middle_name = lobbyist_middle_name, address1 = lobbyist_address_1, address2 = lobbyist_address_2, city = lobbyist_city,
  zip = lobbyist_zip, phone = lobbyist_public_phone, association = lobbyist_on_behalf_of,
  payment_exceeds = fifelse(agreed_to_pay_10000_or_more == "Yes", "TRUE", fifelse(agreed_to_pay_10000_or_more == "No", "FALSE", NA_character_)),
  date_registered = format(as.IDate(registered_on, format = "%m/%d/%Y")),
  date_terminated = format(as.IDate(terminated_on, format = "%m/%d/%Y")), lobbying_level = lobbying_types, year = "2026")]
pfr[, source := "PeachFile lobbyist index 2026-12-04"]
cat("PeachFile rows", nrow(pfr), "\n")

# ---- combine; normalized columns recomputed for every row ----
x <- rbind(keep_old, leg, efr, pfr, fill = TRUE)
x[, c(grep("_clean$", names(x), value = TRUE), "dupe_flag", "na_flag") := NULL]
zc <- as.data.table(zipcodes)
zip_state <- unique(zc[, .(zip, state)])[, if (.N == 1) .(st = state), by = zip]
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
memo <- function(f) function(v) { u <- unique(v); f(u)[match(v, u)] }
paste_na <- function(a, b) na_blank(paste(fcoalesce(a, ""), fcoalesce(b, "")))
norm_addr <- memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))
norm_city <- memo(function(v) normal_city(v, abbs = usps_city, states = c("GA", "DC", "GEORGIA"), na = invalid_city, na_rep = TRUE))
x[, `:=`(phone_clean = normal_phone(phone), grp_phone_clean = normal_phone(grp_phone),
         address_clean = norm_addr(paste_na(address1, address2)), grp_address_clean = norm_addr(paste_na(grp_address1, grp_address2)),
         zip_clean = normal_zip(zip, na_rep = TRUE), grp_zip_clean = normal_zip(grp_zip, na_rep = TRUE))]
x[, `:=`(state_clean = fcoalesce(normal_state(state, abbreviate = TRUE, na_rep = TRUE), zip_state[x$zip_clean, on = "zip", st]),
         grp_state_clean = fcoalesce(normal_state(grp_state, abbreviate = TRUE, na_rep = TRUE), zip_state[x$grp_zip_clean, on = "zip", st]))]
x[, city_clean := city_swap(norm_city(city), state_clean, zip_clean)]
x[, grp_city_clean := city_swap(norm_city(grp_city), grp_state_clean, grp_zip_clean)]
for (p in c("", "grp_")) {
  z <- x[[paste0(p, "zip_clean")]]; cc <- x[[paste0(p, "city_clean")]]; s <- x[[paste0(p, "state_clean")]]
  cat(p, "zip valid:", round(mean(na.omit(z) %in% valid_zip), 4), " city valid:",
      round(mean(na.omit(cc) %in% c(valid_city, extra_city)), 4), " state valid:", round(mean(na.omit(s) %in% valid_state), 4), "\n")
}
SRC <- setdiff(names(x), c(grep("_clean$", names(x), value = TRUE), "source"))
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(last_name) | is.na(association)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

NEW <- c("docket_year", "business_interest", "lobbyist_registered", "state_clean", "grp_state_clean", "source")
COLS <- c(OLD, NEW)
if (!all(names(x) %in% COLS)) stop("unexpected columns: ", paste(setdiff(names(x), COLS), collapse = ", "))
print(merge(old[, .(build_2023 = .N), keyby = year], x[, .(new = .N), keyby = year], all = TRUE)[
  , .(year, build_2023, new)])
cat("2022: 2023 build", old[year == "2022", .N], "; roster downloaded again", leg[year == "2022", .N], "\n")
setorder(x, year, association, last_name, first_name, na.last = TRUE)
f <- path(out_dir, sprintf("ga_lobby_reg_%s-%s.csv", min(x$year), max(x$year)))
fwrite(x[, ..COLS], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(rows = .N, associations = uniqueN(association), lobbyists = uniqueN(filer_id)), keyby = .(year, source)])
