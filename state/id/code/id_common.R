# Shared code for the Idaho campaign finance builds, 2020 to present (id_contribs.R, id_expends.R), December 2026.
#
# Two sources:
# 1. The records-request files built in December 2023 (id_contribs_20200101-20231203.csv,
#    id_expends_20200101-20231130.csv): transactions from the former Sunshine system (sunshine.sos.idaho.gov), 2020 to
#    November 2023, as cleaned then. Saved in state/id/data/previous/. Their published columns are kept as they are;
#    the date becomes YYYY-MM-DD and the clean columns are made again.
# 2. The current Sunshine system, https://sunshine.voteidaho.gov ("Download Data"): one CSV of contributions (TCON) or
#    expenditures (TEXP) per transaction year, 2023-2026, downloaded 2026-12-02 and saved as
#    state/id/data/raw/id_<con|exp>_<year>.csv. Its fields are put into the same columns (see each script); fields
#    with no column of their own are added at the end.
# 2023 is in both: the former system holds the monthly reports filed through November 2023, the current one the 2023
# annual reports filed from December 2023 on, and a few reports are in both. A 2023 row of the records-request file is
# dropped when a row of the current system has the same date and amount and a matching name (the contributor or
# payee: the same words, or one name's words all in the other, or two words in common), one row for one row,
# preferring a row whose filer name shares a word.
#
# Reading the current system's CSV: windows-1252. A record ends with CR LF; a bare LF inside a value becomes a space,
# and a record with too few values is joined to the next (a CR LF inside a value). The source writes some right single
# quotation marks as ",Äô" (Coeur d,ÄôAlene), which adds a value; ",Äô" is read as "’". The export quotes a value
# when it holds a comma but does not escape quotation marks inside values; a quoted value ends at a quotation mark
# followed by a comma or the end of the record. A record that still does not read is read with a quoted value not
# allowed to hold ",," or ",=" (a quotation mark that is never closed), and then with a quotation mark followed by
# ", " (comma, space) not ending a quoted value. ZIP codes are written ="83702". Every column
# as text, trimmed, blank -> missing; letter case and everything else as published. Amounts ("$1,594.50") -> numbers;
# dates (MM/DD/YYYY) -> YYYY-MM-DD.
suppressPackageStartupMessages({
  library(data.table); library(campfin); library(refinr); library(stringr); library(stringi); library(fs); library(here)
})
RAW <- here("state", "id", "data", "raw")
PREV <- here("state", "id", "data", "previous")
na_blank <- function(v) { v[!is.na(v) & trimws(v) == ""] <- NA_character_; v }
snake <- function(v) gsub("^_|_$", "", gsub("_+", "_", gsub("[^a-z0-9]+", "_", tolower(trimws(v)))))

FIELD <- '(?:^|,)("(?:[^"]|"(?!,|$))*"(?=,|$)|[^,]*)'
# for a record that does not read the first way: a quoted value may not hold ",," or ",=" (an unclosed quotation mark)
FIELD2 <- '(?:^|,)("(?:[^",]|,(?![,=])|"(?!,|$))*"(?=,|$)|[^,]*)'
# a third way: a quotation mark followed by ", " (comma, space) does not end a quoted value ("... People", & more")
FIELD3 <- '(?:^|,)("(?:[^"]|"(?!,(?! )|$))*"(?=,(?! )|$)|[^,]*)'
MANGLED <- ",Äô"     # a right single quotation mark written as ",Äô" by the source
read_one <- function(f) {
  txt <- stri_encode(readBin(f, "raw", file_size(f)), from = "windows-1252", to = "UTF-8")
  recs <- stri_split_fixed(txt, "\r\n")[[1]]
  recs <- recs[recs != ""]
  head <- snake(stri_match_all_regex(recs[1], FIELD)[[1]][, 2])
  recs <- recs[-1]; k <- length(head)
  mangled <- sum(stri_count_fixed(recs, MANGLED))
  recs <- stri_replace_all_fixed(recs, MANGLED, "’")
  nl <- sum(stri_detect_fixed(recs, "\n"))
  recs <- stri_replace_all_fixed(recs, "\n", " ")
  # a record with too few values continues on the next line (a line break inside a value)
  n <- stri_count_regex(recs, FIELD)
  keep <- rep(TRUE, length(recs)); joined <- 0L
  for (i in which(n < k)) {
    if (!keep[i]) next
    s <- recs[i]; j <- i
    while (stri_count_regex(s, FIELD) < k && j < length(recs)) { j <- j + 1L; s <- paste(s, recs[j]) }
    if (stri_count_regex(s, FIELD) == k) { recs[i] <- s; keep[(i + 1L):j] <- FALSE; joined <- joined + 1L }
  }
  recs <- recs[keep]
  n <- stri_count_regex(recs, FIELD)
  re <- rep(FIELD, length(recs))
  alt <- which(n != k)
  ok2 <- alt[stri_count_regex(recs[alt], FIELD2) == k]
  re[ok2] <- FIELD2; n[ok2] <- k
  alt <- which(n != k)
  ok3 <- alt[stri_count_regex(recs[alt], FIELD3) == k]
  re[ok3] <- FIELD3; n[ok3] <- k
  bad <- recs[n != k]; re <- re[n == k]; recs <- recs[n == k]
  v <- matrix(NA_character_, length(recs), k)
  for (r in c(FIELD, FIELD2, FIELD3)) {
    w <- which(re == r); if (!length(w)) next
    m <- stri_match_all_regex(recs[w], r)
    v[w, ] <- t(vapply(m, function(z) z[, 2], character(k)))
  }
  x <- as.data.table(v); setnames(x, head)
  for (j in names(x)) {
    s <- x[[j]]
    q <- !is.na(s) & startsWith(s, "\"") & endsWith(s, "\"") & nchar(s) >= 2
    s[q] <- substr(s[q], 2, nchar(s[q]) - 1)
    set(x, j = j, value = na_blank(str_squish(s)))
  }
  cat(" ", basename(f), ":", nrow(x), "rows,", k, "columns;", mangled, "',Äô' restored;", nl, "with LF inside;",
      joined, "joined across CR LF;", length(ok2), "read the second way;", length(ok3), "the third way;", length(bad), "not readable\n")
  if (length(bad)) writeLines(paste("   ", substr(bad, 1, 300)))
  x
}
read_new <- function(kind) {
  files <- dir_ls(RAW, regexp = paste0("/id_", kind, "_\\d{4}\\.csv$"))
  x <- rbindlist(lapply(files, read_one))
  for (j in grep("zip_code$", names(x), value = TRUE)) set(x, j = j, value = na_blank(str_remove_all(x[[j]], '^="?|"$')))
  x
}
read_prev <- function(f) {
  x <- fread(path(PREV, f), colClasses = "character", encoding = "UTF-8", na.strings = "")
  x[, date := substr(date, 1, 10)]
  x
}
mdy_iso <- function(v) {
  out <- as.IDate(v, format = "%m/%d/%Y")
  bad <- is.na(out) & !is.na(v); if (any(bad)) cat("  dates not parsed:", sum(bad), head(unique(v[bad])), "\n")
  as.character(out)
}
to_amount <- function(v) {
  neg <- grepl("^\\(.*\\)$|^-", v)
  out <- suppressWarnings(as.numeric(gsub("[$,()-]", "", v)))
  out[neg] <- -out[neg]
  bad <- sum(is.na(out) & !is.na(v)); if (bad) cat("  amounts not parsed:", bad, head(unique(v[is.na(out) & !is.na(v)])), "\n")
  out
}
person <- function(first, last, company) {
  p <- na_blank(str_squish(paste(fcoalesce(first, ""), fcoalesce(last, ""))))
  fcoalesce(p, company)
}

# 2023 rows of the records-request file also in the current system
STOP <- c("INC", "LLC", "THE", "FOR", "OF", "AND", "CO", "CORP", "COMMITTEE", "PAC")
words <- function(v) lapply(stri_extract_all_regex(toupper(fcoalesce(v, "")), "[A-Z0-9]+"), function(w) setdiff(w, c(STOP, NA)))
same_name <- function(a, b) mapply(function(x, y) length(x) > 0 && length(y) > 0 &&
  (all(x %in% y) || all(y %in% x) || length(intersect(x, y)) >= 2), a, b)
match_2023 <- function(old, new, old_party, new_party, old_filer, new_filer) {
  o <- data.table(oi = seq_len(nrow(old)), date = old$date, cents = round(as.numeric(old$amount) * 100),
                  p = old[[old_party]], f = old[[old_filer]])[substr(date, 1, 4) == "2023"]
  n <- data.table(ni = seq_len(nrow(new)), date = new$date, cents = round(new$amount * 100),
                  p = new[[new_party]], f = new[[new_filer]])[substr(date, 1, 4) == "2023"]
  pr <- merge(n, o, by = c("date", "cents"), suffixes = c(".n", ".o"), allow.cartesian = TRUE)
  pr <- pr[same_name(words(p.n), words(p.o))]
  pr[, filer := mapply(function(a, b) length(intersect(a, b)) > 0, words(f.n), words(f.o))]
  setorder(pr, ni, -filer, oi)
  used <- logical(nrow(old)); took <- integer()
  for (i in split(seq_len(nrow(pr)), pr$ni)) {
    c1 <- pr$oi[i][!used[pr$oi[i]]]
    if (length(c1)) { used[c1[1]] <- TRUE; took <- c(took, c1[1]) }
  }
  cat("2023 rows of the records-request file also in the current system (dropped):", length(took), "of",
      nrow(o), "; current-system 2023 rows:", nrow(n), "\n")
  print(old[took, .N, by = report_name][order(-N)][1:8])
  took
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
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("ID", "DC", "IDAHO"),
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
  q <- data.table(city_swap = swap, state_norm = state, zip_norm = zip)
  fcoalesce(good[q, city_refine, on = c("city_swap", "state_norm", "zip_norm"), mult = "first"], swap)
}
# <side>_address_clean, _city_clean, _state_clean, _zip_clean from <side>_address, _city, _state, _zip
clean_side <- function(x, side) {
  g <- function(s) x[[paste0(side, "_", s)]]
  set(x, j = paste0(side, "_address_clean"), value = norm_address(g("address")))
  z <- norm_zip(g("zip")); s <- norm_state(g("state"))
  set(x, j = paste0(side, "_zip_clean"), value = z)
  set(x, j = paste0(side, "_state_clean"), value = s)
  set(x, j = paste0(side, "_city_clean"), value = do_refine(do_city_swap(norm_city(g("city")), s, z), s, z))
  invisible(x)
}
write_build <- function(x, layout, stem, out_dir) {
  stopifnot(all(layout %in% names(x)))
  setorderv(x, c("date", "source"), na.last = TRUE)
  cat("rows", nrow(x), " na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")
  print(x[, .N, keyby = .(year, source)], nrows = 200)
  yrs <- x[!is.na(year) & year <= 2026, .N, keyby = year]
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, min(yrs[N >= 100]$year), max(yrs$year)))
  fwrite(x[, ..layout], f, na = "")
  cat("wrote", f, nrow(x), "rows,", length(layout), "columns, dates", min(x$date, na.rm = TRUE), "to",
      max(x$date, na.rm = TRUE), "\n")
  invisible(f)
}
