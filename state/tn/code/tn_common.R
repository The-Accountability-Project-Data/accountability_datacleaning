# Shared code for the Tennessee campaign finance builds (tn_contribs.R, tn_expends.R), December 2026.
#
# Source: Tennessee Bureau of Ethics and Campaign Finance, campaign finance search,
# https://apps.tn.gov/tncamp/public/cesearch.htm : a contributions or expenditures search for one report year, every
# field shown, every filer type. The results come in chunks of up to 999 rows (the "More" link); each chunk was
# exported to CSV. Downloaded 2026-12-01 and 2026-12-02 and saved as state/tn/data/raw/<con|exp>_<year>_<chunk>.csv.
#
# Chunks: about one boundary in four repeats the previous chunk's last row as the next chunk's first row. Searches for
# single recipients return every row once, so that first row is a repeat of the paging, not a filing: it is dropped.
# Other identical rows are kept and flagged.
# Reading: windows-1252. The export escapes quotation marks and some other characters with a backslash (\", \&);
# they are read unescaped. Every column as text, trimmed, blank -> missing. Letter case and everything else as
# published. Amounts ("$1,000.00", "($5.00)") -> numbers; dates (MM/DD/YYYY) -> YYYY-MM-DD, a date that is not a real
# date (09/31/2023) -> missing.
suppressPackageStartupMessages({
  library(data.table); library(readr); library(campfin); library(refinr); library(stringr); library(fs); library(here)
})
RAW <- here("state", "tn", "data", "raw")
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }

read_raw <- function(kind, cols) {
  files <- dir_ls(RAW, regexp = paste0("/", kind, "_\\d{4}_\\d{3}\\.csv$"))
  files <- files[order(basename(files))]
  r <- lapply(files, function(f) {
    x <- read_delim(f, delim = ",", col_types = cols(.default = col_character()), locale = locale(encoding = "windows-1252"),
                  na = character(), trim_ws = FALSE, escape_backslash = TRUE, escape_double = FALSE,
                  progress = FALSE)
    if (nrow(problems(x))) stop("problems reading ", f)
    x <- as.data.table(x)
    stopifnot(identical(names(x), cols))
    x[, `:=`(report_year = as.integer(str_extract(basename(f), "(?<=_)\\d{4}")),
             chunk = as.integer(str_extract(basename(f), "\\d{3}(?=\\.csv$)")))]
  })
  x <- rbindlist(r)
  cat(kind, ":", length(files), "chunks,", nrow(x), "rows\n")
  # the first row of a chunk that repeats the last row of the chunk before (same report year)
  x[, row := seq_len(.N), by = .(report_year, chunk)]
  key <- do.call(paste, c(x[, ..cols], sep = "\x1f"))
  first <- which(x$row == 1L & x$chunk > 1L)
  rep_first <- first[key[first] == key[first - 1L]]
  cat("boundary repeats dropped:", length(rep_first), "of", length(first), "chunk boundaries\n")
  print(x[rep_first, .N, keyby = report_year])
  x <- x[-rep_first][, c("chunk", "row") := NULL]
  setnames(x, cols, snake(cols))
  for (j in snake(cols)) set(x, j = j, value = na_blank(str_squish(x[[j]])))
  x
}
snake <- function(v) gsub("^_|_$", "", gsub("_+", "_", gsub("[^a-z0-9]+", "_", tolower(v))))

to_date <- function(v) {
  out <- as.IDate(v, format = "%m/%d/%Y")
  bad <- is.na(out) & !is.na(v)
  cat("  dates not real dates (left missing):", sum(bad), head(unique(v[bad]), 20), "\n")
  out
}
to_amount <- function(v) {
  neg <- grepl("^\\(.*\\)$", v)
  out <- suppressWarnings(as.numeric(gsub("[$,()]", "", v)))
  out[neg] <- -out[neg]
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  amounts not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}

# Contributions with no contributor name are left out: no letters in the name, a name that starts with "Anonymous",
# "Unitemized" or "Non-itemized", or a name made only of words like "aggregate", "various", "unknown".
UNNAMED <- regex("^\\W*(anonymous|unitemi[sz]ed|non-?itemi[sz]ed)\\b", ignore_case = TRUE)
GENERIC <- c("unknown", "unkown", "u", "various", "aggregate", "aggregated", "anonymous", "anon", "contribution",
             "contributions", "in", "kind", "individual", "individuals", "na", "none", "misc", "other")
only_generic <- function(v) vapply(str_split(tolower(fcoalesce(v, "")), "[^a-z]+"), function(w) {
  w <- w[w != ""]; length(w) > 0 && all(w %in% GENERIC) }, logical(1))
no_name <- function(v) !grepl("[A-Za-z]", fcoalesce(v, "")) | str_detect(fcoalesce(v, ""), UNNAMED) | only_generic(v)

# Rows already in the dataset's earlier file are left out: same published values (amount to the cent, date as a
# date), counted copy by copy, so a row published twice and once before is kept once.
drop_published <- function(x, old, cols) {
  k <- function(d) {
    d <- copy(d[, ..cols])
    for (j in cols) set(d, j = j, value = if (j == "amount") as.character(round(as.numeric(d[[j]]) * 100))
                                         else if (j == "date") as.character(d[[j]])
                                         else if (j == "election_year") as.character(as.integer(d[[j]]))
                                         else na_blank(str_squish(as.character(d[[j]]))))
    d[, k := do.call(paste, c(.SD, sep = "\x1f")), .SDcols = cols][, k]
  }
  xk <- k(x); ok <- k(old)
  xs <- rowid(xk)
  oc <- table(ok)
  have <- as.integer(oc[xk]); have[is.na(have)] <- 0L
  drop <- xs <= have
  cat("rows already in the earlier file, left out:", sum(drop), "of", nrow(x), "\n")
  x[!drop]
}

# "604 4TH AVENUE NORTH, NASHVILLE , TN, 37219" -> street, city, state, ZIP. The city is followed by " ,";
# the street (which may hold commas) or the state or the ZIP code may be missing. Other forms (mostly foreign
# addresses) are kept whole as the street.
split_address <- function(v) {
  m <- str_match(fcoalesce(v, ""), "^(?:(.*?),\\s*)?([^,]*?)\\s+,\\s*([A-Za-z]{2})?\\s*(?:,\\s*([0-9][0-9 -]*))?\\s*$")
  ok <- !is.na(m[, 1])
  data.table(street = na_blank(fifelse(ok, m[, 2], v)), city = na_blank(m[, 3]), state = na_blank(m[, 4]),
             zip = na_blank(m[, 5]), ok = ok)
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
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("TN", "DC", "TENNESSEE"),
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
# addr_clean, city_clean, state_clean, zip_clean from the published address
clean_address <- function(x, col) {
  s <- split_address(x[[col]])
  cat("  ", col, ": split", sum(s$ok & !is.na(x[[col]])), "of", sum(!is.na(x[[col]])), "; street", sum(!is.na(s$street)),
      " city", sum(!is.na(s$city)), " state", sum(!is.na(s$state)), " ZIP", sum(!is.na(s$zip)), "\n")
  set(x, j = "addr_clean", value = norm_address(s$street))
  set(x, j = "zip_clean", value = norm_zip(s$zip))
  set(x, j = "state_clean", value = norm_state(s$state))
  cn <- norm_city(s$city)
  set(x, j = "city_clean", value = do_refine(do_city_swap(cn, x$state_clean, x$zip_clean), x$state_clean, x$zip_clean))
  invisible(x)
}
write_build <- function(x, layout, stem, out_dir) {
  stopifnot(all(layout %in% names(x)))
  setorderv(x, "date", na.last = TRUE)
  cat("rows", nrow(x), " na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")
  print(x[, .N, keyby = year], nrows = 200)
  print(x[, .N, keyby = report_year], nrows = 200)
  yrs <- x[!is.na(year) & year <= 2026, .N, keyby = year]
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, min(yrs[N >= 100]$year), max(yrs$year)))
  fwrite(x[, ..layout], f, na = "", dateTimeAs = "ISO")
  cat("wrote", f, nrow(x), "rows,", length(layout), "columns, dates", format(min(x$date, na.rm = TRUE)), "to",
      format(max(x$date, na.rm = TRUE)), "\n")
  invisible(f)
}
