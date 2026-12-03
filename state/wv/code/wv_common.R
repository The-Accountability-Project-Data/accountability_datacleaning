# Shared code for the West Virginia campaign finance builds (wv_contribs.R, wv_expends.R), November 2026.
#
# Source: West Virginia Secretary of State, Campaign Finance Reporting System (https://cfrs.wvsos.gov), Access
# Reports > Data Downloads: yearly files of contributions (2016-2026) and expenditures (2015-2026) by transaction
# year, downloaded 2026-11-27 and joined by state/wv/code/reparse.py into state/wv/data/parsed/wv_<contribs|expends>.csv.
# The system was replaced in 2026; its files have 12 columns, with each address in one field
# ("street   City ST ZIP  ").
#
# Reading: every column as text, blank -> missing; letter case and everything else as published. Amounts -> numbers;
# dates are YYYY-MM-DD. The address field is kept as published and also split into street, city, state and ZIP code
# (party_street, party_city, party_state, party_zip): state and ZIP code from its end; the city is what follows the
# last run of two or more spaces before them, or, where there is none, the ZIP code's city when the address ends with
# it. The clean columns are normalized from the split.
suppressPackageStartupMessages({
  library(data.table); library(campfin); library(refinr); library(stringr); library(fs); library(here)
})
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }
blank_na <- function(x) { for (j in names(x)) { v <- x[[j]]; i <- which(!is.na(v) & trimws(v) == ""); if (length(i)) set(x, i = i, j = j, value = NA_character_) }; invisible(x) }
U <- function(v) str_squish(toupper(gsub("[^A-Za-z0-9]+", " ", fcoalesce(v, ""))))   # for matching: case and punctuation ignored
OLD <- here("state", "wv", "data", "old")   # the earlier build files
PARSED <- here("state", "wv", "data", "parsed")
parse_amount <- function(v) {
  out <- suppressWarnings(as.numeric(gsub("[$,]", "", v)))
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  amounts not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}
parse_date <- function(v) {
  out <- as.IDate(substr(v, 1, 10), format = "%Y-%m-%d")
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  dates not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}

zc <- as.data.table(zipcodes)
# Split "street   City ST ZIP  " -> list(street, city, state, zip).
split_address <- function(a) {
  s <- str_trim(a)
  m <- str_match(s, "^(.*?)\\s+([A-Za-z]{2})\\s+(\\d{5}(?:-?\\d{4})?)$")
  head <- m[, 2]; state <- toupper(m[, 3]); zip <- m[, 4]
  m2 <- str_match(head, "^(.*\\S)\\s{2,}(\\S.*)$")
  street <- m2[, 2]; city <- m2[, 3]
  # no run of spaces before the city: the ZIP code's city, when the address ends with it
  i <- which(!is.na(head) & is.na(city))
  if (length(i)) {
    q <- data.table(i, h = toupper(head[i]), zip5 = substr(zip[i], 1, 5), st = state[i])
    q <- merge(q, zc[, .(zip5 = zip, st = state, zcity = city)], by = c("zip5", "st"), all.x = TRUE, sort = FALSE)
    q <- q[!is.na(zcity) & endsWith(paste0(" ", h), paste0(" ", zcity))]   # also "City ST ZIP" with no street
    q <- q[, .SD[which.max(nchar(zcity))], by = i]
    street[q$i] <- str_trim(substr(head[q$i], 1, nchar(head[q$i]) - nchar(q$zcity)))
    city[q$i] <- substr(head[q$i], nchar(head[q$i]) - nchar(q$zcity) + 1, nchar(head[q$i]))
  }
  # nothing recognizable at the end: the whole value is the street
  street <- fifelse(is.na(m[, 1]), na_blank(s), fifelse(is.na(city), head, street))
  cat("  address split:", sum(!is.na(city)), "with city;", sum(!is.na(m[, 1]) & is.na(city)), "state + ZIP only;",
      sum(!is.na(s) & s != "" & is.na(m[, 1])), "street only\n")
  list(na_blank(street), na_blank(city), state, zip)
}

# Normalization with caches (each distinct value is normalized once).
cache <- new.env()
memo <- function(name, keys, fun) {
  tab <- cache[[name]]
  u <- unique(keys); u <- u[!is.na(u)]
  new <- if (is.null(tab)) u else setdiff(u, tab$k)
  if (length(new)) {
    add <- data.table(k = new, val = fun(new))
    tab <- rbind(tab, add); setkey(tab, k); cache[[name]] <- tab
  }
  if (is.null(tab)) return(rep(NA_character_, length(keys)))
  tab[J(keys), val, on = "k"]
}
norm_address <- function(a) memo("addr", a, function(u) normal_address(u, abbs = usps_street, na_rep = TRUE))
norm_zip <- function(z) memo("zip", z, function(u) normal_zip(u, na_rep = TRUE))
norm_state <- function(s) memo("state", s, function(u) normal_state(u, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("WV", "WEST VIRGINIA"),
                                                                 na = invalid_city, na_rep = TRUE))
# City swap: the ZIP code's city when the normalized city is an abbreviation of it or one edit away; otherwise the
# normalized city (also when the ZIP code has no match).
do_city_swap <- function(city_norm, state_norm, zip_norm) {
  q <- data.table(city_norm, state_norm, zip_norm)
  k <- unique(q)[!is.na(city_norm)]
  k <- merge(k, zc[, .(state_norm = state, zip_norm = zip, city_match = city)], by = c("state_norm", "zip_norm"),
             all.x = TRUE, allow.cartesian = TRUE)
  k[, swap := fifelse(!is.na(city_match) & (is_abbrev(city_norm, city_match) |
                                               str_dist(city_norm, city_match) == 1), city_match, city_norm)]
  k <- k[, .(swap = swap[1]), by = .(city_norm, state_norm, zip_norm)]
  k[q, swap, on = c("city_norm", "state_norm", "zip_norm")]
}
# Refine (key collision + 1-gram merge over the whole column), kept only where the refined city, state and ZIP code
# are a valid combination.
do_refine <- function(swap, state, zip) {
  m <- unique(data.table(city_swap = swap)[!is.na(city_swap)][, city_refine := n_gram_merge(key_collision_merge(city_swap), numgram = 1)])
  m <- unique(m)[city_refine != city_swap]
  combos <- unique(data.table(city_swap = swap, state_norm = state, zip_norm = zip))
  good <- merge(combos, m, by = "city_swap")
  good <- good[zc, on = .(city_refine = city, state_norm = state, zip_norm = zip), nomatch = 0L]
  cat("  refine: combinations changed:", nrow(good), "\n")
  q <- data.table(city_swap = swap, state_norm = state, zip_norm = zip)
  out <- good[q, city_refine, on = c("city_swap", "state_norm", "zip_norm"), mult = "first"]
  fcoalesce(out, swap)
}
# Split the party's address (column addr) into <p>_street/_city/_state/_zip and add the clean columns.
clean_party <- function(x, addr, p) {
  parts <- split_address(x[[addr]])
  cols <- paste0(p, c("_street", "_city", "_state", "_zip"))
  for (k in 1:4) set(x, j = cols[k], value = parts[[k]])
  set(x, j = "address_clean", value = norm_address(x[[cols[1]]]))
  set(x, j = "zip_clean", value = norm_zip(x[[cols[4]]]))
  set(x, j = "state_clean", value = norm_state(x[[cols[3]]]))
  cn <- norm_city(x[[cols[2]]])
  sw <- do_city_swap(cn, x$state_clean, x$zip_clean)
  set(x, j = "city_clean", value = do_refine(sw, x$state_clean, x$zip_clean))
  invisible(x)
}
# Read a parsed file: text, blank -> missing; the new rows' source = "2026".
read_parsed <- function(f) {
  x <- fread(path(PARSED, f), colClasses = "character", na.strings = "", encoding = "UTF-8"); blank_na(x)
  x[, rejoined := rejoined == "TRUE"]; x[, file_year := NULL]
  x[, source := "2026"]
  x
}
write_build <- function(x, layout, stem, out_dir) {
  stopifnot(all(layout %in% names(x)))
  setorder(x, transaction_date, na.last = TRUE)   # undated rows last (previews show the first rows)
  cat("rows", nrow(x), " na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), " rejoined", sum(x$rejoined, na.rm = TRUE), "\n")
  print(x[, .N, keyby = .(year, source)], nrows = 100)
  yrs <- x[!is.na(year), .N, keyby = year]
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, min(yrs[N >= 100]$year), max(yrs$year[yrs$year <= 2026])))
  fwrite(x[, ..layout], f, na = "", dateTimeAs = "ISO")
  cat("wrote", f, nrow(x), "rows,", length(layout), "columns, dates", format(min(x$transaction_date, na.rm = TRUE)), "to",
      format(max(x$transaction_date, na.rm = TRUE)), "\n")
  invisible(f)
}
