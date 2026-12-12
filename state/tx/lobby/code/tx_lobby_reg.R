# Texas lobbyists and their clients 2016-2026 (TAP dataset 475), December 2026.
#   Rscript state/tx/lobby/code/tx_lobby_reg.R > state/tx/lobby/code/tx_lobby_reg.log 2>&1   (from the repo root)
# Source: Texas Ethics Commission, Lobby Registration Lists
# (https://www.ethics.texas.gov/data-reports/lobby/lobby-registration-lists/), "Registered Lobbyists (with client
# information), Excel, Sorted by Lobbyist Name" for 2020-2026, downloaded 2026-12-04 to data/raw/tec_2026-12-04/
# ({year}LobbyGroupByLobbyist.xlsx), with the PDF version of each list for its "Key for Compensation Amount Codes".
# The page lists 2020-2026 only; the 2016-2019 lists are no longer posted. Rows for 2016-2019 come from the previous
# file (csv/tx_lobby_reg_2016-2023.csv, copied to data/prev/), which joined the yearly lists in order; each list is
# sorted by lobbyist name, so the list a row came from is found where the name order starts over at "A".
# One output row per lobbyist x client x list year, as published. `amount` is TEC's compensation code, kept as
# published. Added: report_year (the list's year), amount_range, amount_min and amount_max (the code's dollar range).
# - LOBBCOMP codes are ranges set each year; each year's rows take that year's key.
# - The 2016-2019 lists used codes naming the top of the range ("LT24999"); they take the range of the 2020 key with
#   that top (LT24999 = LOBBCOMP02 = $10,000 - $24,999.99), as do LT codes in later lists.
# - LOBBCOMPEXACTAMT / EXACTAMT: the amount in `exact`. LOBBCOMPEQZERO / EQZERO / 0: $0.
# - The 2020 key prints LOBBCOMP03 as "$25,000 - $49,000.99"; the range is written to $49,999.99, below LOBBCOMP04.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here)
  library(readxl) })
tx <- here("state", "tx", "lobby")
raw_dir <- path(tx, "data", "raw", "tec_2026-12-04")
out_dir <- dir_create(path(tx, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
YEARS <- 2020:2026
COLS0 <- c("lob_id", "lob_name", "lob_biz", "lob_addr1", "lob_addr2", "lob_city", "lob_state", "lob_zip", "pri_name",
  "pri_addr1", "pri_addr2", "pri_city", "pri_state", "pri_zip", "reporting_interval", "begin", "stop", "method",
  "amount", "exact")
HEAD <- c("FilerID", "Filer Name", "Business", "Addr 1", "Addr 2", "City", "State", "Zip", "Client Name", "Addr 1",
  "Addr 2", "City", "State", "Zip", "Reporting Interval", "Begin", "Stop", "Method", "Amount", "Exact")

# ---- 2020-2026 lists ----
new <- rbindlist(lapply(YEARS, function(y) {
  f <- path(raw_dir, sprintf("%dLobbyGroupByLobbyist.xlsx", y))
  x <- as.data.table(read_excel(f, col_types = "text", .name_repair = "minimal"))
  stopifnot(identical(names(x), HEAD))
  setnames(x, COLS0)
  x[, report_year := y]
}))
for (j in COLS0) set(new, j = j, value = na_blank(new[[j]]))
new[, lob_name := str_remove(lob_name, "\\s\\(.*\\)$")]
for (j in c("begin", "stop")) {
  d <- as.IDate(new[[j]], format = "%m/%d/%Y"); stopifnot(sum(is.na(d)) == sum(is.na(new[[j]]))); set(new, j = j, value = format(d))
}
cat("2020-2026 rows:\n"); print(new[, .N, keyby = report_year])

# ---- 2016-2019 rows from the previous file ----
old <- fread(path(tx, "data", "prev", "tx_lobby_reg_2016-2023.csv"), colClasses = "character", na.strings = "")
stopifnot(nrow(old) == 68752L, all(COLS0 %in% names(old)))
l <- toupper(substr(old$lob_name, 1, 1)); n <- length(l)
reset <- which(c(FALSE, l[-1] < l[-n] & l[-n] >= "W" & l[-1] <= "B"))
stopifnot(length(reset) == 7L)
old[, report_year := 2016L + findInterval(.I, c(1L, reset)) - 1L]
print(old[, .(rows = .N, begin_years = paste(sort(unique(substr(na.omit(begin), 1, 4))), collapse = ",")), keyby = report_year])
# the parts for lists still posted match them in size
cmp <- merge(old[, .(old_rows = .N), by = report_year], new[, .(new_rows = .N), by = report_year], by = "report_year")
print(cmp)
stopifnot(cmp[report_year <= 2022, all(old_rows == new_rows)])
old <- old[report_year <= 2019, c(COLS0, "report_year"), with = FALSE]
for (j in COLS0) set(old, j = j, value = na_blank(old[[j]]))

x <- rbind(old, new)
x[, report_year := as.integer(report_year)]
cat("rows:", nrow(x), "\n")

# ---- compensation code key ----
key_text <- function(y) {
  t <- system2("pdftotext", c("-layout", "-f", "1", "-l", "1", shQuote(path(raw_dir, sprintf("%dLobbyGroupByLobbyist.pdf", y))), "-"),
               stdout = TRUE)
  t <- str_replace_all(paste(t, collapse = " "), "(\\d), (\\d)", "\\1,\\2")
  m <- str_match_all(t, "(LOBBCOMP(?:\\d{2}|EQZERO))\\s+(Less than \\$[\\d,]+|Over \\$[\\d,]+|\\$[\\d,]+ or more|\\$[\\d,.]+ - \\$[\\d,.]+|\\$0)")[[1]]
  data.table(report_year = y, code = m[, 2], key_published = m[, 3])
}
key <- rbindlist(lapply(YEARS, key_text))
stopifnot(key[, .N, by = report_year][, all(N == 14L)])
num <- function(v) as.numeric(str_remove_all(v, "[$,]"))
key[, amount_min := fcase(str_detect(key_published, "^Less than"), 0,
                          str_detect(key_published, "^Over"), num(str_extract(key_published, "\\$[\\d,]+")),
                          default = num(str_extract(key_published, "^\\$[\\d,.]+")))]
key[, amount_max := fcase(str_detect(key_published, "^Less than"), num(str_extract(key_published, "\\$[\\d,]+")) - 0.01,
                          str_detect(key_published, " - "), num(str_extract(key_published, "\\$[\\d,.]+$")),
                          key_published == "$0", 0)]
setorder(key, report_year, amount_min)
key[, next_min := shift(amount_min, -1), by = report_year]
fix <- key[!is.na(amount_max) & !is.na(next_min) & code != "LOBBCOMPEQZERO" & abs(amount_max - (next_min - 0.01)) > 0.001]
cat("key ranges whose top is not just below the next range:\n"); print(fix)
stopifnot(nrow(fix) == 1L, fix$report_year == 2020L, fix$code == "LOBBCOMP03")
key[fix, on = c("report_year", "code"), amount_max := i.next_min - 0.01]
dollars <- function(v) paste0("$", formatC(v, format = "f", digits = 2, big.mark = ",") |> str_remove("\\.00$"))
key[, amount_range := fcase(code == "LOBBCOMPEQZERO", "$0",
                            amount_min == 0, paste("Less than", dollars(amount_max + 0.01)),
                            is.na(amount_max), paste(dollars(amount_min), "or more"),
                            default = paste(dollars(amount_min), "-", dollars(amount_max)))]
cat("key:\n"); print(dcast(key, code ~ report_year, value.var = "amount_range"))

# codes that name the top of the range (2016-2019 lists, and some later rows) -> the 2020 key
LT <- c(LT10000 = "LOBBCOMP01", LT9999 = "LOBBCOMP01", LT24999 = "LOBBCOMP02", LT25000 = "LOBBCOMP02",
        LT49999 = "LOBBCOMP03", LT99999 = "LOBBCOMP04", `LT99,999.00` = "LOBBCOMP04", LT149999 = "LOBBCOMP05",
        `100,000-149,000` = "LOBBCOMP05", `100,000-149,00o` = "LOBBCOMP05", LT199999 = "LOBBCOMP06",
        LT249999 = "LOBBCOMP07", LT299999 = "LOBBCOMP08", LT349999 = "LOBBCOMP09", LT399999 = "LOBBCOMP10",
        LT449999 = "LOBBCOMP11", LT499999 = "LOBBCOMP12")
x[, `:=`(key_year = report_year, key_code = amount)]
x[amount %in% names(LT), `:=`(key_year = 2020L, key_code = LT[amount])]
x[amount %in% c("EQZERO", "0"), key_code := "LOBBCOMPEQZERO"]
x[amount %in% c("EQZERO", "0"), key_year := pmax(report_year, 2020L)]
x <- merge(x, key[, .(key_year = report_year, key_code = code, amount_range, amount_min, amount_max)],
           by = c("key_year", "key_code"), all.x = TRUE, sort = FALSE)
ex <- x$amount %in% c("LOBBCOMPEXACTAMT", "EXACTAMT")
cat("exact-amount rows:", sum(ex), " with an amount in `exact`:", sum(ex & !is.na(x$exact)), "\n")
x[ex, `:=`(amount_min = as.numeric(exact), amount_max = as.numeric(exact))]
x[ex & !is.na(exact), amount_range := dollars(as.numeric(exact))]
cat("rows with `exact` but another code:\n"); print(x[!ex & !is.na(exact), .N, by = .(report_year, amount, exact)])
left <- x[!is.na(amount) & is.na(amount_range), .N, by = .(report_year, amount)]
cat("codes left without a range:\n"); print(left)
stopifnot(all(left$amount %in% c("LOBBCOMPEXACTAMT", "EXACTAMT")))
print(x[, .N, keyby = .(report_year, has_range = !is.na(amount_range))])

# ---- clean columns ----
x[, year := fcoalesce(as.integer(substr(begin, 1, 4)), report_year)]
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
for (p in c("lob", "pri")) {
  a <- na_blank(paste(fcoalesce(x[[paste0(p, "_addr1")]], ""), fcoalesce(x[[paste0(p, "_addr2")]], "")))
  set(x, j = paste0(p, "_addr_clean"), value = normal_address(a, abbs = usps_street, na_rep = TRUE))
  set(x, j = paste0(p, "_zip_clean"), value = normal_zip(x[[paste0(p, "_zip")]], na_rep = TRUE))
  set(x, j = paste0(p, "_state_clean"), value = normal_state(x[[paste0(p, "_state")]], abbreviate = TRUE, na_rep = TRUE, valid = NULL))
  nc <- normal_city(x[[paste0(p, "_city")]], abbs = usps_city, states = c("TX", "DC", "TEXAS"), na = invalid_city, na_rep = TRUE)
  set(x, j = paste0(p, "_city_clean"), value = city_swap(nc, x[[paste0(p, "_state_clean")]], x[[paste0(p, "_zip_clean")]]))
}
for (v in c("lob_zip_clean", "pri_zip_clean", "lob_state_clean", "pri_state_clean"))
  cat(v, "valid:", round(mean(x[[v]] %in% c(valid_zip, valid_state), na.rm = TRUE), 4), "\n")
for (v in c("lob_city_clean", "pri_city_clean"))
  cat(v, "valid:", round(mean(x[[v]] %in% c(valid_city, extra_city), na.rm = TRUE), 4), "\n")

x[, na_flag := is.na(lob_name) | is.na(pri_name)]
SRC <- c(COLS0, "report_year")
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
cat("na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")

COLS <- c(COLS0, "na_flag", "dupe_flag", "year", "lob_addr_clean", "pri_addr_clean", "lob_zip_clean", "pri_zip_clean",
  "lob_city_clean", "pri_city_clean", "report_year", "amount_range", "amount_min", "amount_max", "lob_state_clean",
  "pri_state_clean")
x[, o := .I]
setorder(x, report_year, o)
f <- path(out_dir, sprintf("tx_lobby_reg_%d-%d.csv", min(x$report_year), max(x$report_year)))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(rows = .N, lobbyists = uniqueN(lob_id), clients = uniqueN(pri_name), with_range = sum(!is.na(amount_range))),
        keyby = report_year])
print(x[, .N, keyby = .(amount_range)][order(-N)][1:25])
