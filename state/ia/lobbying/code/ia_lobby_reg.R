# Iowa lobbyist registrations, 2009-2027 (TAP dataset 207), December 2026.
#   Rscript state/ia/lobbying/code/ia_lobby_reg.R > state/ia/lobbying/code/ia_lobby_reg.log 2>&1   (from the repo root)
# Source: Iowa Legislature, lobbyist reports (www.legis.iowa.gov/lobbyist/reports/searchLobby, "Download Excel"), by
# client and by lobbyist, for each General Assembly session from GA 83 session 1 (2009) to GA 92 session 1 (2027),
# downloaded 2026-12-08 to data/raw/legis_2026-12-08/ia_lobby_<client|lobbyist>_ga<GA>_s<session>.xlsx.
# - One output row per client x lobbyist x session: the client file's "Lobbyists" cell split into one row per
#   lobbyist. Lobbyist address, email and the declarations (governor's office, executive and legislative branch) come
#   from the lobbyist file of the same session, by name, where the name is unique in that file.
# - Values as published (the 2023 file was uppercased). year = cl_year = 1842 + 2 x GA + session (the calendar year;
#   registrations are valid to the end of the calendar year).
# - Duplicates are flagged and kept (the 2023 file dropped them).
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(readxl); library(jsonlite) })
ia <- here("state", "ia", "lobbying")
raw_dir <- path(ia, "data", "raw", "legis_2026-12-08")
out_dir <- dir_create(path(ia, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

man <- fromJSON(path(raw_dir, "manifest.json"))
read_one <- function(f) {
  m <- str_match(f, "ia_lobby_(client|lobbyist)_ga(\\d+)_s(\\d)\\.xlsx$")
  x <- as.data.table(read_excel(path(raw_dir, f), col_types = "text"))
  for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))
  x[, `:=`(ga = as.integer(m[, 3]), session = as.integer(m[, 4]))]
  x
}
files <- names(man)
cl <- rbindlist(lapply(sort(files[str_detect(files, "_client_")]), read_one))
lb <- rbindlist(lapply(sort(files[str_detect(files, "_lobbyist_")]), read_one))
stopifnot(identical(setdiff(names(cl), c("ga", "session")), c("Client", "Address", "Lobbyists")),
          identical(setdiff(names(lb), c("ga", "session")), c("Name", "Address", "Email", "Represent Gov's Office",
                                                              "Executive Branch", "Legislative Branch", "Comments",
                                                              "Clients")))
stopifnot(uniqueN(cl[, .(ga, session)]) == uniqueN(lb[, .(ga, session)]))
cat("client rows", nrow(cl), " lobbyist rows", nrow(lb), " sessions", uniqueN(cl[, .(ga, session)]), "\n")

# "street; City, ST ZIP" (some have two street parts) -> street, city, state, zip
split_addr <- function(a) {
  a <- str_replace_all(a, "\\bnull\\b", "")
  last <- na_blank(str_match(a, ";\\s*([^;]*)$")[, 2])
  street <- na_blank(str_replace_all(str_remove(a, ";\\s*[^;]*$"), "\\s*;\\s*", " "))
  street[is.na(last)] <- na_blank(a[is.na(last)])
  city <- na_blank(str_match(last, "^(.*),")[, 2])
  rest <- str_squish(fifelse(str_detect(last, ","), str_remove(last, "^.*,"), last))
  state <- str_to_upper(str_match(rest, "^([A-Za-z]{2})\\.?(\\s|$)")[, 2])
  zip <- na_blank(str_match(rest, "(\\d[\\d-]*)$")[, 2])
  data.table(street, city, state, zip, ok = is.na(a) | !is.na(city) & !is.na(state))
}

# ---- split the lobbyists cell; a token with no space (Jr., DNP, D.D.) belongs to the name before it ----
split_names <- function(v) {
  t <- str_squish(str_split(v, ",")[[1]])
  t <- t[t != ""]
  out <- character()
  for (w in t) {
    if (length(out) && !str_detect(w, " ")) out[length(out)] <- paste0(out[length(out)], ", ", w) else out <- c(out, w)
  }
  out
}
cl[, row := .I]
x <- cl[, {
  n <- if (is.na(Lobbyists)) NA_character_ else split_names(Lobbyists)
  .(lobbyist = n)
}, by = row]
x <- merge(cl, x, by = "row", sort = FALSE)
cat("client rows with no lobbyist listed:", sum(is.na(x$lobbyist)), "\n")
cat("names with a suffix reattached:", paste(unique(str_subset(x$lobbyist, ", ")), collapse = " | "), "\n")

ca <- split_addr(x$Address)
x[, `:=`(cl_address_raw = Address, cl_address = ca$street, cl_city = ca$city, cl_state = ca$state, cl_zip = ca$zip)]
cat("client addresses without a city and state:", sum(!ca$ok), "\n"); print(head(unique(x$Address[!ca$ok]), 20))

# ---- lobbyist file: one row per name per session where unique ----
la <- split_addr(lb$Address)
lb[, `:=`(lb_address_raw = Address, lb_address = la$street, lb_city = la$city, lb_state = la$state, lb_zip = la$zip)]
cat("lobbyist addresses without a city and state:", sum(!la$ok), "\n"); print(head(unique(lb$Address[!la$ok]), 20))
lb[, n_name := .N, by = .(ga, session, Name)]
cat("lobbyist names listed more than once in a session (no address joined):", lb[n_name > 1, uniqueN(paste(ga, session, Name))], "\n")
print(unique(lb[n_name > 1, .(ga, session, Name)]))
lbu <- lb[n_name == 1, .(ga, session, lobbyist = Name, lb_address_raw, lb_address, lb_city, lb_state, lb_zip,
                         lb_email = Email, lb_represent_govs_office = `Represent Gov's Office`,
                         lb_executive_branch = `Executive Branch`, lb_legislative_branch = `Legislative Branch`,
                         lb_comments = Comments)]
x <- merge(x, lbu, by = c("ga", "session", "lobbyist"), all.x = TRUE, sort = FALSE)
x[, lb_match := fifelse(paste(ga, session, lobbyist) %in% lbu[, paste(ga, session, lobbyist)], "unique name in session",
                        NA_character_)]
cat("client x lobbyist rows with no lobbyist-file match:", sum(is.na(x$lb_match) & !is.na(x$lobbyist)), "of",
    sum(!is.na(x$lobbyist)), "\n")

x[, `:=`(client = Client, cl_lobbyists = Lobbyists, cl_session_1 = ga, cl_session_2 = session,
         cl_year = 1842L + 2L * ga + session)]
x[, `:=`(year = cl_year, general_assembly = ga)]

# ---- normalized columns (names as in the 2023 file) ----
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
zip_state <- unique(zc[, .(zip, state)])[, if (.N == 1) .(st = state), by = zip]
memo <- function(f) function(v) { u <- unique(v); f(u)[match(v, u)] }
norm_addr <- memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))
norm_city <- memo(function(v) normal_city(v, abbs = usps_city, states = c("IA", "DC", "IOWA"), na = invalid_city,
                                          na_rep = TRUE))
for (p in c("cl", "lb")) {
  a <- function(s) paste0(p, "_", s)
  set(x, j = a("address_clean"), value = norm_addr(x[[a("address")]]))
  set(x, j = a("zip_clean"), value = normal_zip(x[[a("zip")]], na_rep = TRUE))
  st <- normal_state(x[[a("state")]], abbreviate = TRUE, na_rep = TRUE)
  zst <- zip_state[x[[a("zip_clean")]], on = "zip", st]           # state of a ZIP in one state only
  cat(p, "state blank, filled from the ZIP:", sum(is.na(st) & !is.na(zst)), "\n")
  set(x, j = a("state_clean"), value = fcoalesce(st, zst))
  set(x, j = a("city_clean"), value = city_swap(norm_city(x[[a("city")]]), x[[a("state_clean")]], x[[a("zip_clean")]]))
  cat(p, "zip valid:", round(mean(na.omit(x[[a("zip_clean")]]) %in% valid_zip), 4),
      " city valid:", round(mean(na.omit(x[[a("city_clean")]]) %in% c(valid_city, extra_city)), 4),
      " state valid:", round(mean(na.omit(x[[a("state_clean")]]) %in% valid_state), 4),
      " state blank:", sum(is.na(x[[a("state_clean")]])), "\n")
}

KEY <- c("ga", "session", "Client", "Address", "Lobbyists", "lobbyist")
x[, dupe_flag := duplicated(x, by = KEY) | duplicated(x, by = KEY, fromLast = TRUE)]
x[, na_flag := is.na(client) | is.na(lobbyist)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

OLD <- c("client", "cl_address", "cl_state", "cl_zip", "cl_lobbyists", "cl_session_1", "cl_session_2", "lobbyist",
  "cl_year", "cl_address_clean", "cl_zip_clean", "cl_state_clean", "cl_city_clean", "lb_address", "lb_state", "lb_zip",
  "lb_email", "lb_represent_govs_office", "lb_executive_branch", "lb_legislative_branch", "lb_comments",
  "lb_address_clean", "lb_zip_clean", "lb_state_clean", "lb_city_clean")
NEW <- c("year", "general_assembly", "session", "cl_address_raw", "cl_city", "lb_address_raw", "lb_city", "lb_match",
         "na_flag", "dupe_flag")
old <- fread(path(ia, "data", "prev", "ia_lobby_reg_clean.csv"), colClasses = "character", na.strings = "")
stopifnot(identical(names(old), OLD))

cmp <- merge(old[, .(file_2023 = .N), keyby = .(year = as.integer(cl_year))], x[, .(legis_2026 = .N), keyby = year],
             all = TRUE)
print(cmp)
o <- unique(old[, .(year = as.integer(cl_year), c = str_to_upper(str_squish(client)), l = str_to_upper(str_squish(lobbyist)))])
n <- unique(x[, .(year, c = str_to_upper(client), l = str_to_upper(lobbyist))])
cat("2023-file (year, client, lobbyist) also in the new build:", nrow(o[n, on = c("year", "c", "l"), nomatch = 0]), "of",
    nrow(o), "\n")

setorder(x, year, client, lobbyist, na.last = TRUE)
f <- path(out_dir, sprintf("ia_lobby_reg_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, c(OLD, NEW), with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(c(OLD, NEW)), "columns\n")
print(x[, .(rows = .N, clients = uniqueN(client), lobbyists = uniqueN(lobbyist)), keyby = .(year, general_assembly, session)])
