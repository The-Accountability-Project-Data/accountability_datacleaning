# Shared code for the Rhode Island campaign finance builds (ri_contribs.R, ri_expends.R), December 2026.
#
# Source: Rhode Island Board of Elections, Campaign Finance Electronic Reporting & Tracking System (ERTS),
# https://ricampaignfinance.com/RIPublic/ : the contributions report (Contributions.aspx, donor last name "%" for all
# donors) and the expenditures report (Expenditures.aspx) for one calendar year at a time, 2002-2026, each exported
# with "Export Detail to comma delimited file", on 2026-12-01; saved as state/ri/data/raw/<con|exp>_<year>.csv.
#
# Reading: the export quotes a value only when it holds a comma, and does not escape quotation marks inside values
# ("Note said " Go For it, Mike!" in mail"). A quoted value ends at a quotation mark followed by a comma or the end of
# the line; a value that opens a quotation mark and never closes it is read as plain text, split at commas. Line
# breaks inside values are not quoted either, so a line with too few values is joined to the lines after it until the
# row is complete. A line that still does not read is tried with a quoted value not allowed to hold a comma followed
# by a quotation mark. Rows that still do not have the right number of values are printed and left out.
# Every column as text; tabs and line breaks inside values -> one space; surrounding spaces trimmed; blank -> missing;
# "<BR>" in the incomplete-reason column -> "; ". Letter case and everything else as published, including the
# placeholder date 1/1/1900. Amounts -> numbers; dates (M/D/YYYY) -> YYYY-MM-DD.
suppressPackageStartupMessages({
  library(data.table); library(campfin); library(refinr); library(stringr); library(stringi); library(fs); library(here)
})
RAW <- here("state", "ri", "data", "raw")
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }
snake <- function(v) gsub("^_|_$", "", gsub("_+", "_", gsub("[^a-z0-9]+", "_", tolower(gsub("([a-z0-9])([A-Z])", "\\1_\\2", trimws(v))))))

# one value: a quoted value ending at a quote before "," or the end, else anything up to the next comma
FIELD <- '(?:^|,)("(?:[^"]|"(?!,|$))*"(?=,|$)|[^,]*)'
# for a line that does not read the first way: a quoted value may not hold a comma followed by a quotation mark
# ("205 Massachusetts Ave,"Providence, RI" -> "205 Massachusetts Ave | Providence, RI)
FIELD2 <- '(?:^|,)("(?:[^",]|,(?!")|"(?!,|$))*"(?=,|$)|[^,]*)'
read_one <- function(f) {
  lines <- stri_read_lines(f, encoding = "UTF-8")
  head <- snake(scan(text = lines[1], what = "", sep = ",", quiet = TRUE))
  lines <- lines[-1][lines[-1] != ""]
  k <- length(head)
  n <- stri_count_regex(lines, FIELD)
  re <- rep(FIELD, length(lines))
  alt <- which(n != k)
  ok2 <- alt[stri_count_regex(lines[alt], FIELD2) == k]
  re[ok2] <- FIELD2; n[ok2] <- k
  keep <- n == k; joined <- 0L; bad <- character()
  used <- logical(length(lines))
  for (i in which(n < k)) {
    if (used[i]) next
    s <- lines[i]; j <- i
    while (stri_count_regex(s, FIELD) < k && j < length(lines)) { j <- j + 1L; s <- paste(s, lines[j]) }
    used[i:j] <- TRUE; keep[i:j] <- FALSE
    r <- if (stri_count_regex(s, FIELD) == k) FIELD else if (stri_count_regex(s, FIELD2) == k) FIELD2 else NA
    if (!is.na(r)) { lines[i] <- s; re[i] <- r; keep[i] <- TRUE; joined <- joined + 1L } else bad <- c(bad, s)
  }
  bad <- c(bad, lines[!keep & !used])
  lines <- lines[keep]; re <- re[keep]
  v <- matrix(NA_character_, length(lines), k)
  for (r in c(FIELD, FIELD2)) {
    w <- which(re == r); if (!length(w)) next
    m <- stri_match_all_regex(lines[w], r, omit_no_match = FALSE)
    v[w, ] <- t(vapply(m, function(z) z[, 2], character(k)))
  }
  x <- as.data.table(v); setnames(x, head)
  list(x = x, joined = joined, alt = length(ok2), bad = bad)
}
read_raw <- function(kind, cols) {
  files <- dir_ls(RAW, regexp = paste0("/", kind, "_\\d{4}(_[ab]+)*\\.csv$"))
  r <- lapply(files, read_one)
  x <- rbindlist(lapply(r, `[[`, "x"))
  stopifnot(identical(names(x), cols))
  bad <- unlist(lapply(r, `[[`, "bad"))
  cat(kind, ":", length(files), "files,", nrow(x), "rows,", ncol(x), "columns;", sum(sapply(r, `[[`, "joined")),
      "rows joined across line breaks;", sum(sapply(r, `[[`, "alt")), "read the second way;", length(bad),
      "lines not readable (left out):\n")
  if (length(bad)) writeLines(paste(" ", substr(bad, 1, 300)))
  for (j in names(x)) {
    v <- x[[j]]
    q <- !is.na(v) & startsWith(v, "\"") & endsWith(v, "\"") & nchar(v) >= 2
    v[q] <- substr(v[q], 2, nchar(v[q]) - 1)
    v <- str_trim(gsub("[\t\r\n]+", " ", v))
    set(x, j = j, value = na_blank(v))
  }
  x
}
to_date <- function(v) {
  out <- as.IDate(v, format = "%m/%d/%Y")
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  dates not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}
to_amount <- function(v) {
  out <- suppressWarnings(as.numeric(v))
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  amounts not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}

# "City, ST 02903" -> city, state, ZIP
split_csz <- function(x, col, prefix) {
  v <- x[[col]]
  m <- str_match(fcoalesce(v, ""), "^(.*?),?\\s*\\b([A-Za-z]{2})?\\s*(\\d{5}(?:-?\\d{4})?)?\\s*$")
  city <- na_blank(str_trim(str_remove(m[, 2], ",\\s*$"))); st <- na_blank(m[, 3]); zip <- na_blank(m[, 4])
  set(x, j = paste0(prefix, "city_sep"), value = city)
  set(x, j = paste0(prefix, "state_sep"), value = st)
  set(x, j = paste0(prefix, "zip_sep"), value = zip)
  cat("  ", col, ": city", sum(!is.na(city)), " state", sum(!is.na(st)), " ZIP", sum(!is.na(zip)), " of",
      sum(!is.na(v)), "values\n")
  invisible(x)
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
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("RI", "DC", "RHODE ISLAND"),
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
# address_clean, city_clean, state_clean, zip_clean from a street column and a "City, ST ZIP" column
clean_address <- function(x, street, csz) {
  split_csz(x, csz, "")
  set(x, j = "address_clean", value = norm_address(x[[street]]))
  set(x, j = "zip_clean", value = norm_zip(x$zip_sep))
  set(x, j = "state_clean", value = norm_state(x$state_sep))
  cn <- norm_city(x$city_sep)
  set(x, j = "city_clean", value = do_refine(do_city_swap(cn, x$state_clean, x$zip_clean), x$state_clean, x$zip_clean))
  x[, c("city_sep", "state_sep", "zip_sep") := NULL]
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
