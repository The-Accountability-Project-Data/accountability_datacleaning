# Shared code for the Kentucky campaign finance builds (ky_contribs.R, ky_expends.R), November 2026.
#
# Source: Kentucky Registry of Election Finance (KREF) public search, https://secure.kentucky.gov/kref/publicsearch/.
# Its CSV exports were requested one calendar month at a time, January 2011 to November 2026, on 2026-11-28:
#   contributions: ExportContributors?MinimalDate=<first day>&MaximalDate=<last day>&ContributionSearchType=All
#   expenditures:  Export?MinimalDate=<first day>&MaximalDate=<last day>&ElectionDate=01/01/0001 00:00:00
# (dates as M/D/YYYY 00:00:00), saved as state/ky/data/raw/<con|exp>_<YYYY-MM>.csv. The rows have no ID.
#
# Reading: every column as text, blank -> missing; letter case and everything else as published. Column names in
# snake case, as in the earlier builds. Amounts -> numbers; dates (M/D/YYYY) -> YYYY-MM-DD.
suppressPackageStartupMessages({
  library(data.table); library(campfin); library(refinr); library(stringr); library(fs); library(here)
})
RAW <- here("state", "ky", "data", "raw")
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }
snake <- function(v) gsub("_+", "_", gsub("[^a-z0-9]+", "_", tolower(trimws(v))))

read_raw <- function(kind) {
  files <- dir_ls(RAW, regexp = paste0("/", kind, "_\\d{4}-\\d{2}\\.csv$"))
  x <- rbindlist(lapply(files, function(f) {
    d <- fread(f, colClasses = "character", na.strings = "", encoding = "UTF-8", quote = "\"", fill = FALSE)
    if (nrow(d)) d[, raw_file := basename(f)]
    d
  }), fill = TRUE)
  setnames(x, snake(names(x)))
  for (j in names(x)) { v <- x[[j]]; i <- which(!is.na(v) & trimws(v) == ""); if (length(i)) set(x, i = i, j = j, value = NA_character_) }
  cat(kind, ":", length(files), "files,", nrow(x), "rows,", ncol(x) - 1, "columns\n")
  x
}
to_date <- function(v) {
  out <- as.IDate(sub(" .*$", "", v), format = "%m/%d/%Y")
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  dates not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}
to_amount <- function(v) {
  out <- suppressWarnings(as.numeric(gsub("[$,]", "", v)))
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  amounts not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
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
norm_address <- function(a) memo("addr", a, function(u) normal_address(u, abbs = usps_street, na_rep = TRUE))
norm_zip <- function(z) memo("zip", z, function(u) normal_zip(u, na_rep = TRUE))
norm_state <- function(s) memo("state", s, function(u) normal_state(u, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("KY", "DC", "KENTUCKY"),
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
# Clean columns from separate street (one or more columns), city, state and ZIP code columns.
clean_address <- function(x, street, city, state, zip) {
  s <- do.call(paste, c(lapply(street, function(j) fcoalesce(x[[j]], "")), sep = " "))
  set(x, j = "address_clean", value = norm_address(na_blank(str_squish(s))))
  set(x, j = "zip_clean", value = norm_zip(x[[zip]]))
  set(x, j = "state_clean", value = norm_state(x[[state]]))
  cn <- norm_city(x[[city]])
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
  cat("wrote", f, nrow(x), "rows,", length(layout), "columns\n")
  invisible(f)
}
