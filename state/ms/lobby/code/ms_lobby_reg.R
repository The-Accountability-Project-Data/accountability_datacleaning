# Mississippi lobbyist registrations, 2011-2027 (TAP dataset 231), December 2026.
#   Rscript state/ms/lobby/code/ms_lobby_reg.R > state/ms/lobby/code/ms_lobby_reg.log 2>&1   (from the repo root)
# Source: Mississippi Secretary of State, lobbyist directory exports by year (lobbying.sos.ms.gov handlers
# ExportLobbyistDirectoryToExcel.ashx and ExportClientDirectoryToExcel.ashx), downloaded 2026-12-08 to
# data/raw/sos_2026-12-08/ms_lobby_<lb|cl>_<year>.xls (HTML tables). 2010 has one registration.
# - One row per row of the lobbyist export (a lobbyist on a certification, in a registration year). The client's
#   phone, fax, address, registration date and description come from the client export by certification number in
#   the same year; where the client export has several rows for the certification, the row whose description
#   ("Lobbyist: ... ; Client: ...") names the lobbyist, else the first.
# - Values as published (the 2023 file was uppercased). year = the registration year of the export (a registration
#   filed in December for the next year belongs to the next year); date = the registration date.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(xml2) })
ms <- here("state", "ms", "lobby")
raw_dir <- path(ms, "data", "raw", "sos_2026-12-08")
out_dir <- dir_create(path(ms, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

read_tb <- function(f) {
  h <- read_html(f, encoding = "UTF-8")
  tr <- xml_find_all(h, "//table//tr")
  cells <- lapply(tr, function(r) xml_text(xml_find_all(r, "./td|./th")))
  hd <- cells[[1]]
  d <- as.data.table(do.call(rbind, lapply(cells[-1], function(z) { length(z) <- length(hd); z })))
  if (!nrow(d)) return(NULL)
  setnames(d, str_to_lower(str_replace_all(hd, "[^A-Za-z0-9]+", "_")))
  for (j in names(d)) set(d, j = j, value = na_blank(d[[j]]))
  d[, registration_year := as.integer(str_match(path_file(f), "_(\\d{4})\\.xls$")[, 2])]
  d
}
lb <- rbindlist(lapply(dir_ls(raw_dir, regexp = "ms_lobby_lb_\\d{4}\\.xls$"), read_tb))
cl <- rbindlist(lapply(dir_ls(raw_dir, regexp = "ms_lobby_cl_\\d{4}\\.xls$"), read_tb))
print(names(lb)); print(names(cl))
stopifnot(identical(setdiff(names(lb), "registration_year"), c("first_name", "last_name", "registration_date",
  "certification_number", "client_name", "addressline1", "addressline2", "city", "state", "postal_code", "telephone")),
  identical(setdiff(names(cl), "registration_year"), c("client_name", "telephone", "fax", "addressline1", "addressline2",
  "city", "state", "postal_code", "registration_date", "certification_number", "description")))
cat("lobbyist rows", nrow(lb), " client rows", nrow(cl), "\n")
print(merge(lb[, .(lobbyist_file = .N), keyby = registration_year], cl[, .(client_file = .N), keyby = registration_year]))

k <- c("registration_year", "certification_number")
cat("certification numbers repeated within a year: lobbyist file", sum(duplicated(lb, by = k)), " client file",
    sum(duplicated(cl, by = k)), "\n")
setnames(cl, c("telephone", "fax", "addressline1", "addressline2", "city", "state", "postal_code", "registration_date",
               "description"),
         c("client_telephone", "client_fax", "client_address_line1", "client_address_line2", "client_city", "client_state",
           "client_postal_code", "client_registration_date", "client_description"))
setnames(lb, c("addressline1", "addressline2", "client_name"), c("address_line1", "address_line2", "lobbyist_client_name"))
cl[, `:=`(cid = .I, client_rows = .N), by = k]
lb[, lid := .I]
cl[, cid := .I]
x <- merge(lb, cl, by = k, all.x = TRUE, sort = FALSE, allow.cartesian = TRUE)
desc_lob <- str_to_upper(str_match(x$client_description, "(?i)^Lobbyist:\\s*(.*?)\\s*;\\s*Client:")[, 2])
x[, name_in_desc := str_detect(fcoalesce(desc_lob, ""), fixed(str_to_upper(fcoalesce(last_name, "@@"))))]
setorder(x, lid, -name_in_desc, cid)
cat("lobbyist rows whose certification has several client rows:", x[client_rows > 1, uniqueN(lid)],
    "; client row chosen by the lobbyist's name in the description:", x[client_rows > 1 & name_in_desc, uniqueN(lid)], "\n")
x <- x[!duplicated(lid)]
stopifnot(nrow(x) == nrow(lb))
cat("client rows not used (certification's other lobbyists' rows, or no lobbyist row):", sum(!cl$cid %in% x$cid), "\n")
cat("client certifications with no lobbyist row:", nrow(fsetdiff(unique(cl[, ..k]), unique(lb[, ..k]))), "\n")
x[, client_match := fifelse(is.na(cid), "no client row", "certification number")]
cat("lobbyist rows with no client row:", sum(is.na(x$cid)), "\n")
cat("client name differs between the two files:", x[!is.na(client_name) & client_name != lobbyist_client_name, .N], "\n")
x[is.na(client_name), client_name := lobbyist_client_name]
x[, c("cid", "lid", "client_rows", "name_in_desc") := NULL]

pdate <- function(v) format(as.IDate(as.POSIXct(str_squish(v), format = "%b %d %Y %I:%M%p", tz = "UTC")))
x[, `:=`(client_date = pdate(client_registration_date), date = pdate(registration_date))]
cat("unparsed dates: client", sum(!is.na(x$client_registration_date) & is.na(x$client_date)), " lobbyist",
    sum(!is.na(x$registration_date) & is.na(x$date)), "\n")
x[, year := registration_year]
cat("registration date in the year before the registration year:", x[substr(fcoalesce(date, client_date), 1, 4) ==
    as.character(year - 1L), .N], "\n")

# ---- normalized columns (names as in the 2023 file) ----
zc <- as.data.table(zipcodes)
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
norm_city <- memo(function(v) normal_city(v, abbs = usps_city, states = c("MS", "DC", "MISSISSIPPI"), na = invalid_city,
                                          na_rep = TRUE))
x[, `:=`(client_telephone_norm = normal_phone(client_telephone), telephone_norm = normal_phone(telephone),
         client_address_norm = norm_addr(paste_na(client_address_line1, client_address_line2)),
         address_norm = norm_addr(paste_na(address_line1, address_line2)),
         client_zip5 = normal_zip(client_postal_code, na_rep = TRUE), zip5 = normal_zip(postal_code, na_rep = TRUE),
         client_state_clean = normal_state(client_state, abbreviate = TRUE, na_rep = TRUE),
         state_clean = normal_state(state, abbreviate = TRUE, na_rep = TRUE))]
x[, client_city_clean := city_swap(norm_city(client_city), client_state_clean, client_zip5)]
x[, city_clean := city_swap(norm_city(city), state_clean, zip5)]
for (p in c("client_", "")) {
  z <- x[[if (p == "") "zip5" else "client_zip5"]]; cc <- x[[paste0(p, "city_clean")]]; s <- x[[paste0(p, "state_clean")]]
  cat(p, "zip valid:", round(mean(na.omit(z) %in% valid_zip), 4), " city valid:",
      round(mean(na.omit(cc) %in% c(valid_city, extra_city)), 4), " state valid:", round(mean(na.omit(s) %in% valid_state), 4), "\n")
}

SRC <- c(k, "client_name", "client_telephone", "client_fax", "client_address_line1", "client_address_line2",
         "client_city", "client_state", "client_postal_code", "client_registration_date", "client_description",
         "first_name", "last_name", "registration_date", "lobbyist_client_name", "address_line1", "address_line2",
         "city", "state", "postal_code", "telephone")
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(client_name) | is.na(last_name)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

OLD <- c("client_name", "client_telephone", "client_fax", "client_address_line1", "client_address_line2", "client_city",
  "client_state", "client_postal_code", "client_registration_date", "certification_number", "client_description",
  "client_date", "year", "client_telephone_norm", "client_address_norm", "client_zip5", "client_city_clean",
  "first_name", "last_name", "registration_date", "address_line1", "address_line2", "city", "state", "postal_code",
  "telephone", "date", "telephone_norm", "address_norm", "zip5", "city_clean")
NEW <- c("registration_year", "lobbyist_client_name", "client_state_clean", "state_clean", "client_match", "na_flag",
         "dupe_flag")
old <- fread(path(ms, "data", "prev", "ms_lobby_reg_clean.csv"), colClasses = "character", na.strings = "")
stopifnot(identical(names(old), OLD))
cmp <- merge(old[, .(file_2023 = .N), keyby = .(year = as.integer(year))], x[, .(sos_2026 = .N), keyby = year], all = TRUE)
print(cmp)
oc <- unique(old$certification_number); cat("2023-file certification numbers in the new build:",
                                             sum(oc %in% x$certification_number), "of", length(oc), "\n")

setorder(x, year, client_name, last_name, first_name, na.last = TRUE)
f <- path(out_dir, sprintf("ms_lobby_reg_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, c(OLD, NEW), with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(c(OLD, NEW)), "columns\n")
print(x[, .(rows = .N, clients = uniqueN(client_name), lobbyists = uniqueN(paste(first_name, last_name))), keyby = year])
