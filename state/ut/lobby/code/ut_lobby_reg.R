# Utah lobbyists and the organizations they represent, 2012-2026 (TAP dataset 232), December 2026.
#   Rscript state/ut/lobby/code/ut_lobby_reg.R > state/ut/lobby/code/ut_lobby_reg.log 2>&1   (from the repo root)
# Source: Utah Lieutenant Governor, lobbyist disclosure site, "Lobbyists by Organization (client)"
# (https://lobbyist.utah.gov/Search/LobbyistByPrincipal, all organization types and statuses), saved 2026-12-08 to
# data/raw/lg_2026-12-08/lobbyist_by_principal.html. One table row per lobbyist x organization link: lobbyist
# ("Last, First", with the license cancellation date if canceled), type (Principal = client, Business = the
# lobbyist's firm or employer), organization name, address ("City, ZIP"; no state), phone, begin and end dates.
# - One output row per Principal link, as in the 2020 file. `business`: the lobbyist's Business organizations whose
#   dates overlap the Principal link's, joined with " ; ".
# - Values as published. year = year of the begin date (as in 2020). The state is not published: state_clean is
#   the state of the ZIP code.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(xml2) })
ut <- here("state", "ut", "lobby")
raw <- path(ut, "data", "raw", "lg_2026-12-08", "lobbyist_by_principal.html")
out_dir <- dir_create(path(ut, "data", "clean"))
na_blank <- function(v) { v <- str_squish(str_replace_all(v, " ", " ")); v[!is.na(v) & v == ""] <- NA_character_; v }

h <- read_html(raw, encoding = "UTF-8")
tb <- xml_find_first(h, "//table[.//th[contains(., 'Lobbyist Name')]]")
tr <- xml_find_all(tb, "./tr[td]")
cat("table rows:", length(tr), "\n")
td <- function(k) xml_find_first(tr, sprintf("./td[%d]", k))
lines_of <- function(n) lapply(n, function(z) na_blank(xml_text(xml_find_all(z, ".//text()"))) |> (\(v) v[!is.na(v)])())
c1 <- lines_of(td(1)); c3 <- lines_of(td(3))
x <- data.table(
  lobbyist_name = vapply(c1, `[`, "", 1),
  license_canceled_date = vapply(c1, function(v) { i <- grep("License canceled on", v); if (length(i)) v[i + 1] else NA_character_ }, ""),
  organization_type = na_blank(xml_text(td(2))),
  organization_name = na_blank(xml_text(xml_find_first(td(3), "./b"))),
  begin_date_raw = na_blank(xml_text(td(4))), end_date_raw = na_blank(xml_text(td(5))))
# organization address lines: name, street line(s), "City, ZIP", phone
addr <- rbindlist(lapply(c3, function(v) {
  v <- v[-1]
  ph <- if (length(v) && str_detect(v[length(v)], "^\\(?\\d{3}\\)?[ .-]?\\d{3}-\\d{4}")) v[length(v)] else NA_character_
  if (!is.na(ph)) v <- v[-length(v)]
  csz_i <- which(str_detect(v, ",\\s*[\\d-]*\\s*$|,\\s*$"))
  csz <- if (length(csz_i)) v[max(csz_i)] else NA_character_
  st <- if (length(csz_i)) v[seq_len(max(csz_i) - 1)] else v
  data.table(address_1 = st[1], address_2 = if (length(st) > 1) paste(st[-1], collapse = " ") else NA_character_,
             city = na_blank(str_remove(csz, ",[^,]*$")), zip = na_blank(str_match(csz, ",\\s*([\\d-]*)\\s*$")[, 2]),
             phone = ph)
}))
x <- cbind(x, addr)
print(x[, .N, by = organization_type])
stopifnot(!anyNA(x$lobbyist_name), !anyNA(x$organization_name), x$organization_type %in% c("Principal", "Business"))
cat("rows with no City, ZIP line:", sum(is.na(x$city) & is.na(x$zip)), "\n")

mdy <- function(v) format(as.IDate(v, format = "%m/%d/%Y"))
x[, `:=`(date_organization_created = mdy(begin_date_raw), date_organization_removed = mdy(end_date_raw),
         license_canceled_date = mdy(license_canceled_date))]
cat("unparsed dates: begin", sum(!is.na(x$begin_date_raw) & is.na(x$date_organization_created)), " end",
    sum(!is.na(x$end_date_raw) & is.na(x$date_organization_removed)), "\n")
x[, `:=`(last_name = na_blank(str_remove(lobbyist_name, ",.*$")), first_name = na_blank(str_match(lobbyist_name, ",(.*)$")[, 2]))]

# ---- business: the lobbyist's Business links overlapping the Principal link's dates ----
p <- x[organization_type == "Principal"]
b <- x[organization_type == "Business", .(lobbyist_name, business = organization_name, b0 = date_organization_created,
                                          b1 = fcoalesce(date_organization_removed, "9999-12-31"))]
p[, pid := .I]
pb <- merge(p[, .(pid, lobbyist_name, p0 = date_organization_created, p1 = fcoalesce(date_organization_removed, "9999-12-31"))],
            b, by = "lobbyist_name", allow.cartesian = TRUE)[b0 <= p1 & b1 >= p0]
pb <- pb[, .(business = paste(sort(unique(business)), collapse = " ; ")), by = pid]
p <- merge(p, pb, by = "pid", all.x = TRUE, sort = FALSE)
cat("Principal links:", nrow(p), "; with a Business link in the same period:", sum(!is.na(p$business)),
    "; with several:", sum(str_detect(fcoalesce(p$business, ""), " ; ")), "\n")
cat("Business links whose organization is also listed as a Principal of the same lobbyist:",
    nrow(merge(unique(b[, .(lobbyist_name, organization_name = business)]),
               unique(p[, .(lobbyist_name, organization_name)]))), "\n")

p[, `:=`(principal = organization_name, year = as.integer(substr(date_organization_created, 1, 4)),
         date = date_organization_created)]
zc <- as.data.table(zipcodes)
zip_state <- unique(zc[, .(zip, state)])[, if (.N == 1) .(st = state), by = zip]
p[, zip5 := normal_zip(zip, na_rep = TRUE)]
p[, state_clean := zip_state[p$zip5, on = "zip", st]]
p[, state := NA_character_]   # not published on the site (the 2020 file from the Lieutenant Governor's office had it)
cat("rows with a ZIP and no state from it:", p[!is.na(zip5) & is.na(state_clean), .N], "\n")
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
p[, `:=`(phone_norm = normal_phone(phone),
         address_clean = normal_address(na_blank(paste(fcoalesce(address_1, ""), fcoalesce(address_2, ""))),
                                        abbs = usps_street, na_rep = TRUE))]
p[, city_clean := city_swap(normal_city(city, abbs = usps_city, states = c("UT", "DC", "UTAH"), na = invalid_city,
                                        na_rep = TRUE), state_clean, zip5)]
cat("zip valid:", round(mean(na.omit(p$zip5) %in% valid_zip), 4), " city valid:",
    round(mean(na.omit(p$city_clean) %in% c(valid_city, extra_city)), 4), "\n")

SRC <- c("lobbyist_name", "license_canceled_date", "organization_name", "address_1", "address_2", "city", "zip", "phone",
         "begin_date_raw", "end_date_raw")
p[, dupe_flag := duplicated(p, by = SRC) | duplicated(p, by = SRC, fromLast = TRUE)]
p[, na_flag := is.na(last_name) | is.na(principal) | is.na(date)]
cat("dupe_flag", sum(p$dupe_flag), " na_flag", sum(p$na_flag), "\n")

OLD <- c("state", "address_1", "address_2", "city", "date_organization_created", "date_organization_removed",
  "principal", "phone", "lobbyist_name", "zip", "year", "date", "first_name", "last_name", "dupe_flag", "na_flag",
  "phone_norm", "address_clean", "zip5", "city_clean", "business")
NEW <- c("license_canceled_date", "state_clean")
old <- fread(path(ut, "data", "prev", "ut_lobby_reg_clean.csv"), colClasses = "character", na.strings = "")
stopifnot(identical(names(old), OLD))
print(merge(old[, .(file_2020 = .N), keyby = .(year = as.integer(year))], p[, .(lg_2026 = .N), keyby = year], all = TRUE))
ko <- unique(old[, .(l = str_to_upper(lobbyist_name), o = str_to_upper(principal), d = substr(date_organization_created, 1, 10))])
kn <- unique(p[, .(l = str_to_upper(lobbyist_name), o = str_to_upper(principal), d = date_organization_created)])
cat("2020-file (lobbyist, principal, begin date) also in the new build:", nrow(ko[kn, on = c("l", "o", "d"), nomatch = 0]),
    "of", nrow(ko), "\n")

setorder(p, year, principal, last_name, first_name, na.last = TRUE)
f <- path(out_dir, sprintf("ut_lobby_reg_%d-%d.csv", min(p$year, na.rm = TRUE), max(p$year, na.rm = TRUE)))
fwrite(p[, c(OLD, NEW), with = FALSE], f, na = "")
cat("wrote", f, nrow(p), "rows,", length(c(OLD, NEW)), "columns\n")
print(p[, .(rows = .N, principals = uniqueN(principal), lobbyists = uniqueN(lobbyist_name),
            open = sum(is.na(date_organization_removed))), keyby = year])
