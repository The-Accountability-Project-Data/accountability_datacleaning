# Shared code for the Wyoming campaign finance builds (wy_contribs.R, wy_expends.R), November 2026.
#
# Source: Wyoming Campaign Finance Information System (WYCFIS), https://www.wycampaignfinance.gov/, the public
# contribution and expenditure searches (GSF_SystemConfiguration/SearchContributions.aspx, SearchExpenditures.aspx),
# "All" tab (candidates, PACs, organizations, parties), status "Both Official Filings and Published Records" (the
# default), no other filter. One search per calendar year 2008-2024 (2022 expenditures in two halves) and per quarter
# 2025-2026, each exported with the page's Export button, on
# 2026-11-29; saved as state/wy/data/raw/<con|exp>_<year>[_q<n>][_a|_b].txt (quoted CSV). The windows do not overlap.
# The rows have no ID. Rows marked AMEND - ADD or AMEND - DELETE are kept with their filing status.
#
# Reading: every column as text, trimmed, blank -> missing; letter case and everything else as published. Column
# names in snake case, as in the earlier builds. Amounts -> numbers; dates (M/D/YYYY) -> YYYY-MM-DD. The one
# "City State Zip" field ("CITY, ST 12345") is kept as published and split into city, state and ZIP code.
suppressPackageStartupMessages({
  library(data.table); library(campfin); library(refinr); library(stringr); library(fs); library(here)
})
RAW <- here("state", "wy", "data", "raw")
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }
snake <- function(v) gsub("^_|_$", "", gsub("_+", "_", gsub("[^a-z0-9]+", "_", tolower(trimws(v)))))

# Every line is 8 fields, each in double quotes, joined by "," -- with quotes inside some values left unescaped
# (CARL "BUNKY" R. LOUCKS), so lines are split on the "," separators rather than parsed as CSV.
read_raw <- function(kind) {
  files <- dir_ls(RAW, regexp = paste0("/", kind, "_\\d{4}(_q\\d)?(_[ab])*\\.txt$"))
  x <- rbindlist(lapply(files, function(f) {
    l <- sub("\r$", "", readLines(f, encoding = "UTF-8", warn = FALSE)); l <- l[l != ""]
    stopifnot(all(startsWith(l, "\"") & endsWith(l, "\"")))
    p <- str_split(substr(l, 2, nchar(l) - 1), fixed("\",\""))   # keeps an empty last field
    stopifnot(all(lengths(p) == 8))
    d <- as.data.table(do.call(rbind, p[-1])); setnames(d, p[[1]])
    if (nrow(d)) d[, raw_file := basename(f)]
    d
  }), fill = TRUE)
  setnames(x, snake(names(x)))
  for (j in setdiff(names(x), "raw_file")) set(x, j = j, value = na_blank(str_trim(x[[j]])))
  cat(kind, ":", length(files), "files,", nrow(x), "rows,", ncol(x) - 1, "columns\n")
  x
}
to_date <- function(v) {
  out <- as.IDate(v, format = "%m/%d/%Y")
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  dates not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}
to_amount <- function(v) {
  out <- suppressWarnings(as.numeric(gsub("[$,]", "", v)))
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  amounts not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}
# "CITY, ST 12345[-6789]" -> list(city, state, zip); also "CITY, ST", "ST" and "12345, ST" (the ZIP code in the city's
# place). ZIP codes are taken as published (some lost a leading zero: "AUBURN, MA 1501").
split_csz <- function(v) {
  m <- str_match(str_squish(v), "^(?:(.*?)\\s*,\\s*)?([A-Za-z]{2})(?:\\s+(\\d{3,5}(?:-?\\d{4})?))?$")
  city <- na_blank(m[, 2]); zip <- m[, 4]
  i <- which(!is.na(city) & grepl("^\\d{5}$", city) & is.na(zip)); zip[i] <- city[i]; city[i] <- NA
  cat("  city/state/ZIP split:", sum(!is.na(m[, 1])), "of", sum(!is.na(v)), "values;", sum(!is.na(city)), "with city,",
      sum(!is.na(zip)), "with ZIP code\n")
  list(city, toupper(m[, 3]), zip)
}

zc <- as.data.table(zipcodes)
cache <- new.env()
memo <- function(name, keys, fun) {
  tab <- cache[[name]]
  u <- unique(keys); u <- u[!is.na(u)]
  new <- if (is.null(tab)) u else setdiff(u, tab$k)
  if (length(new)) { tab <- rbind(tab, data.table(k = new, val = fun(new))); setkey(tab, k); cache[[name]] <- tab }
  if (is.null(tab)) return(rep(NA_character_, length(keys)))
  tab[J(keys), val, on = "k"]
}
norm_zip <- function(z) memo("zip", z, function(u) normal_zip(u, na_rep = TRUE))
norm_state <- function(s) memo("state", s, function(u) normal_state(u, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("WY", "DC", "WYOMING"),
                                                                 na = invalid_city, na_rep = TRUE))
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
do_refine <- function(swap, state, zip) {
  m <- unique(data.table(city_swap = swap)[!is.na(city_swap)][, city_refine := n_gram_merge(key_collision_merge(city_swap), numgram = 1)])
  m <- unique(m)[city_refine != city_swap]
  combos <- unique(data.table(city_swap = swap, state_norm = state, zip_norm = zip))
  good <- merge(combos, m, by = "city_swap")
  good <- good[zc, on = .(city_refine = city, state_norm = state, zip_norm = zip), nomatch = 0L]
  cat("  refine: combinations changed:", nrow(good), "\n")
  q <- data.table(city_swap = swap, state_norm = state, zip_norm = zip)
  fcoalesce(good[q, city_refine, on = c("city_swap", "state_norm", "zip_norm"), mult = "first"], swap)
}
# city_clean, state_clean, zip_clean from the City State Zip field.
clean_csz <- function(x, col) {
  p <- split_csz(x[[col]])
  set(x, j = "zip_clean", value = norm_zip(p[[3]]))
  set(x, j = "state_clean", value = norm_state(p[[2]]))
  cn <- norm_city(p[[1]])
  set(x, j = "city_clean", value = do_refine(do_city_swap(cn, x$state_clean, x$zip_clean), x$state_clean, x$zip_clean))
  invisible(x)
}
write_build <- function(x, layout, stem, out_dir, date_col) {
  stopifnot(all(layout %in% names(x)))
  setorderv(x, date_col, na.last = TRUE)
  cat("rows", nrow(x), " na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")
  print(x[, .N, keyby = year], nrows = 200)
  yrs <- x[!is.na(year) & year <= 2026, .N, keyby = year]
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, min(yrs[N >= 100]$year), max(yrs$year)))
  fwrite(x[, ..layout], f, na = "", dateTimeAs = "ISO")
  cat("wrote", f, nrow(x), "rows,", length(layout), "columns, dates", format(min(x[[date_col]], na.rm = TRUE)), "to",
      format(max(x[[date_col]], na.rm = TRUE)), "\n")
  invisible(f)
}
