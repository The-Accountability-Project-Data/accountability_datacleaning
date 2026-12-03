# Shared code for the Louisiana campaign finance builds (la_contribs.R, la_expends.R), December 2026.
#
# Source: Louisiana Board of Ethics, campaign finance search, https://www.ethics.la.gov/CampaignFinanceSearch/
# (SearchEfilingContributors.aspx, SearchEfilingExpenditures.aspx): a search on a date range only, then "Export
# Results to Spreadsheet (csv)". A search returns at most 500,000 rows, so the dates were searched in windows:
# everything to 2002-12-31 in one search, then one calendar year per search, 2003-2026, on 2026-12-01; saved as
# state/la/data/raw/<con|exp>_<to2002|year>.csv. The windows do not overlap. The rows have no ID.
#
# Reading: every column as text; values trimmed of surrounding spaces, line breaks inside values -> one space, blank ->
# missing. The export writes some characters as HTML entities (&#39; &quot; &amp; ...); these are decoded. Letter case
# and everything else as published. Amounts ("$1,234.56") -> numbers; dates (M/D/YYYY) -> YYYY-MM-DD.
suppressPackageStartupMessages({
  library(data.table); library(campfin); library(refinr); library(stringr); library(fs); library(here)
})
RAW <- here("state", "la", "data", "raw")
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }
snake <- function(v) gsub("^_|_$", "", gsub("_+", "_", gsub("[^a-z0-9]+", "_", tolower(gsub("([a-z0-9])([A-Z])", "\\1_\\2", trimws(v))))))

ENT <- c("&quot;" = "\"", "&#39;" = "'", "&apos;" = "'", "&lt;" = "<", "&gt;" = ">", "&nbsp;" = " ")
decode <- function(v) {
  i <- which(!is.na(v) & grepl("&", v, fixed = TRUE)); if (!length(i)) return(v)
  s <- v[i]
  for (k in names(ENT)) s <- gsub(k, ENT[[k]], s, fixed = TRUE)
  s <- str_replace_all(s, "&#(\\d+);", function(m) intToUtf8(as.integer(str_match(m, "\\d+"))))
  s <- gsub("&amp;", "&", s, fixed = TRUE)   # last, so "&amp;quot;" stays "&quot;"
  v[i] <- s; v
}
read_raw <- function(kind, ncol) {
  files <- dir_ls(RAW, regexp = paste0("/", kind, "_(to2002|\\d{4})(_[ab]+)*\\.csv$"))
  x <- rbindlist(lapply(files, function(f) {
    if (file_size(f) == 0) return(NULL)
    d <- fread(f, colClasses = "character", na.strings = NULL, encoding = "UTF-8", quote = "\"", fill = FALSE,
               strip.white = FALSE)
    stopifnot(ncol(d) == ncol)
    d
  }))
  setnames(x, snake(names(x)))
  n_ent <- 0L
  for (j in names(x)) {
    v <- str_trim(gsub("[\r\n]+", " ", x[[j]])); n_ent <- n_ent + sum(grepl("&#?[A-Za-z0-9]+;", v))
    set(x, j = j, value = na_blank(str_trim(decode(v))))
  }
  cat(kind, ":", length(files), "files,", nrow(x), "rows,", ncol(x), "columns;", n_ent, "values with HTML entities\n")
  x
}
to_date <- function(v) {
  out <- as.IDate(v, format = "%m/%d/%Y")
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  dates not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}
# "$1,234.56"; "($1,234.56)" or "-$1,234.56" -> negative
to_amount <- function(v) {
  neg <- grepl("^\\(.*\\)$|^-", v)
  out <- suppressWarnings(as.numeric(gsub("[$,()-]", "", v))); out[neg & !is.na(out)] <- -out[neg & !is.na(out)]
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
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("LA", "DC", "LOUISIANA"),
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
# addr_clean (the address lines joined), city_clean, state_clean, zip_clean
clean_address <- function(x, street, city, state, zip) {
  s <- do.call(paste, c(lapply(street, function(j) fcoalesce(x[[j]], "")), sep = " "))
  set(x, j = "addr_clean", value = norm_address(na_blank(str_squish(s))))
  set(x, j = "zip_clean", value = norm_zip(x[[zip]]))
  set(x, j = "state_clean", value = norm_state(x[[state]]))
  cn <- norm_city(x[[city]])
  set(x, j = "city_clean", value = do_refine(do_city_swap(cn, x$state_clean, x$zip_clean), x$state_clean, x$zip_clean))
  invisible(x)
}
write_build <- function(x, layout, stem, out_dir, date_col, year_col) {
  stopifnot(all(layout %in% names(x)))
  setorderv(x, date_col, na.last = TRUE)
  cat("rows", nrow(x), " na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")
  print(x[, .N, keyby = year_col], nrows = 200)
  yrs <- x[!is.na(get(year_col)) & get(year_col) <= 2026, .N, keyby = year_col]
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, min(yrs[N >= 100][[year_col]]), max(yrs[[year_col]])))
  fwrite(x[, ..layout], f, na = "", dateTimeAs = "ISO")
  cat("wrote", f, nrow(x), "rows,", length(layout), "columns, dates", format(min(x[[date_col]], na.rm = TRUE)), "to",
      format(max(x[[date_col]], na.rm = TRUE)), "\n")
  invisible(f)
}
