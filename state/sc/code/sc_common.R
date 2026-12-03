# Shared code for the South Carolina campaign finance builds (sc_contribs.R, sc_expends.R), November 2026.
#
# Source: South Carolina State Ethics Commission, public campaign report search (https://ethicsfiling.sc.gov/public/
# campaign-reports/contributions and .../expenditures). Candidate contributions and expenditures were requested one
# calendar year at a time, 2000-2026, on 2026-11-28 (the search's JSON API, same requests as the earlier diaries) into
# state/sc/data/raw/<con|exp>_<year>.json; the yearly windows touch, so rows are kept once per contribution or expenditure ID.
#
# Reading: text values trimmed of surrounding spaces, blank -> missing; letter case and everything else as published.
# Dates are the date part of the published value (YYYY-MM-DD). The address is one field ("street  City, ST ZIP");
# it is kept as published and also split into street, city, state and ZIP code: state and ZIP code from its end; the
# city is what follows the last run of two or more spaces before them, or, where there is none, the ZIP code's city
# when the address ends with it. The clean columns are normalized from the split.
suppressPackageStartupMessages({
  library(data.table); library(jsonlite); library(campfin); library(refinr); library(stringr); library(fs); library(here)
})
RAW <- here("state", "sc", "data", "raw")   # the yearly JSON files
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }

# Read every yearly JSON file of one type; one row per ID.
read_raw <- function(kind, id) {
  files <- dir_ls(RAW, regexp = paste0("/", kind, "_\\d{4}(_[ab])*\\.json$"))
  x <- rbindlist(lapply(files, function(f) { d <- fromJSON(f); if (length(d)) as.data.table(d) }), fill = TRUE)
  cat(kind, ":", length(files), "files,", nrow(x), "rows;")
  x <- unique(x, by = id)
  cat(" ", nrow(x), "after keeping one row per", id, "\n")
  for (j in names(x)) if (is.character(x[[j]])) set(x, j = j, value = na_blank(str_trim(x[[j]])))
  x
}
to_date <- function(v) as.IDate(substr(v, 1, 10), format = "%Y-%m-%d")

zc <- as.data.table(zipcodes)
# Split "street  City, ST ZIP" -> list(street, city, state, zip).
split_address <- function(a) {
  s <- str_squish(gsub("[\r\n]+", " ", a)); s0 <- str_trim(gsub("[\r\n]+", " ", a))
  m <- str_match(s0, "^(.*?)[\\s,]*([A-Za-z]{2})\\s+(\\d{5}(?:-?\\d{4})?)$")
  head <- str_trim(sub("[\\s,]+$", "", m[, 2], perl = TRUE)); state <- toupper(m[, 3]); zip <- m[, 4]
  m2 <- str_match(head, "^(.*\\S)\\s{2,}(\\S.*)$")
  street <- m2[, 2]; city <- m2[, 3]
  # no run of spaces before the city: the ZIP code's city, when the address ends with it
  i <- which(!is.na(head) & is.na(city))
  if (length(i)) {
    q <- data.table(i, h = toupper(str_squish(head[i])), zip5 = substr(zip[i], 1, 5), st = state[i])
    q <- merge(q, zc[, .(zip5 = zip, st = state, zcity = city)], by = c("zip5", "st"), all.x = TRUE, sort = FALSE)
    q <- q[!is.na(zcity) & endsWith(paste0(" ", h), paste0(" ", zcity))]   # also "City, ST ZIP" with no street
    q <- q[, .SD[which.max(nchar(zcity))], by = i]
    hh <- str_squish(head[q$i])
    street[q$i] <- str_trim(substr(hh, 1, nchar(hh) - nchar(q$zcity)))
    city[q$i] <- substr(hh, nchar(hh) - nchar(q$zcity) + 1, nchar(hh))
  }
  street <- fifelse(is.na(m[, 1]), na_blank(s), fifelse(is.na(city), head, street))
  street <- str_squish(sub(",$", "", street)); city <- str_squish(sub("^,|,$", "", city))
  cat("  address split:", sum(!is.na(city)), "with city;", sum(!is.na(m[, 1]) & is.na(city)), "state + ZIP only;",
      sum(!is.na(s) & is.na(m[, 1])), "no state + ZIP at the end\n")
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
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("SC", "DC", "SOUTH CAROLINA"),
                                                                 na = invalid_city, na_rep = TRUE))
# City swap: the ZIP code's city when the normalized city is an abbreviation of it or one edit away.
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
# Refine (key collision + 1-gram merge), kept only where the refined city, state and ZIP code are a valid combination.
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
write_build <- function(x, layout, stem, out_dir, date_col) {
  stopifnot(all(layout %in% names(x)))
  setorderv(x, date_col, na.last = TRUE)
  cat("rows", nrow(x), " na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")
  print(x[, .N, keyby = year], nrows = 100)
  yrs <- x[!is.na(year), .N, keyby = year]
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, min(yrs[N >= 100]$year), max(yrs$year[yrs$year <= 2026])))
  fwrite(x[, ..layout], f, na = "", dateTimeAs = "ISO")
  cat("wrote", f, nrow(x), "rows,", length(layout), "columns, dates", format(min(x[[date_col]], na.rm = TRUE)), "to",
      format(max(x[[date_col]], na.rm = TRUE)), "\n")
  invisible(f)
}
