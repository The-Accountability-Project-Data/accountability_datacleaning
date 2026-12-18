# Maryland lobbying -- four files from the State Ethics Commission's public access exports, December 2026.
# From the repo root:
#   Rscript state/md/lobby/code/md_lobby.R > state/md/lobby/code/md_lobby.log 2>&1
# Input: state/md/lobby/data/raw/msec_2026-12-12/md_<kind>_<year>.csv, the "Export" of each report type for each
#   lobbying year (Nov. 1 - Oct. 31) 2022-23 through 2026-27 at https://lobby-ethics.maryland.gov/public_access,
#   downloaded Dec. 12, 2026. <year> is the lobbying year's first year. Kinds: reg (Lobbying Registrations),
#   ar (Activity Reports), pc (Political Contributions), er (Event Reports), eg / em / pg / pm (Gift Reports:
#   Employer Gifts over $75, Employer Meals with Officials, Personal Gifts over $75, Personal Meals with Officials).
# Output (state/md/lobby/data/clean/), UTF-8:
#   md_lobby_reg_2022-2026.csv       one row per registration (lobbyist x employer x period)
#   md_lobby_activity_2022-2026.csv  one row per activity report (lobbyist x employer x half-year), amounts
#   md_lobby_contribs_2022-2026.csv  one row per political contribution reported by a lobbyist
#   md_lobby_gifts_2022-2026.csv     gifts and meals to officials (four reports) and event reports, one row each
#
# - Every column read as text and trimmed; blank -> missing; values otherwise as published.
# - Column names in snake case. `lobbying_year` = the lobbying year of the export ("2022-23").
# - Periods "MM/DD/YY-MM/DD/YY" split into period_start / period_end (YYYY-MM-DD). Amounts "$1,234.56" -> numbers;
#   a bare "$" -> missing. Dates -> YYYY-MM-DD.
# - File names carry the lobbying years of the exports (2022-23 .. 2026-27 -> 2022-2026).
# - In the gift/event file, ";" between names in recipient, sponsors and name_of_official is written " ; ".
# - year: the year of period_start (registrations, activity, contributions) or of the date (gifts, meals, events).
# - na_flag: a party or (where there is one) the amount missing. dupe_flag: every copy of a row identical in all
#   published columns (form ID included).
suppressMessages({library(here); library(data.table); library(stringr)})
here::i_am("state/md/lobby/code/md_lobby.R")
raw_dir <- here("state", "md", "lobby", "data", "raw", "msec_2026-12-12")
out_dir <- here("state", "md", "lobby", "data", "clean")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
YEARS <- 2022:2026

read_kind <- function(kind, header) {
  x <- rbindlist(lapply(YEARS, function(y) {
    f <- file.path(raw_dir, sprintf("md_%s_%d.csv", kind, y))
    d <- fread(f, colClasses = "character", encoding = "UTF-8", na.strings = NULL, strip.white = FALSE)
    stopifnot(identical(names(d), header))
    d[, lobbying_year := sprintf("%d-%02d", y, (y + 1) %% 100)]
    cat(sprintf("  %-4s %d-%02d: %6d rows\n", kind, y, (y + 1) %% 100, nrow(d)))
    d
  }))
  for (v in names(x)) set(x, j = v, value = { s <- str_trim(x[[v]]); s[s == ""] <- NA_character_; s })
  x
}
snake <- function(x) { setnames(x, gsub("_+", "_", gsub("^_|_$", "", tolower(gsub("[^A-Za-z0-9]+", "_", names(x)))))); x }
mdy <- function(s) { d <- as.IDate(s, format = "%m/%d/%y"); stopifnot(all(is.na(s) | !is.na(d))); format(d) }
split_period <- function(x, col) {
  m <- str_match(x[[col]], "^(\\d\\d/\\d\\d/\\d\\d)\\s*-\\s*(\\d\\d/\\d\\d/\\d\\d)$")
  stopifnot(all(is.na(x[[col]]) | !is.na(m[, 1])))
  x[, `:=`(period_start = mdy(m[, 2]), period_end = mdy(m[, 3]))]
}
money <- function(s) {
  t <- gsub("[$,]", "", s); t[t == ""] <- NA
  n <- suppressWarnings(as.numeric(t)); stopifnot(all(is.na(t) | !is.na(n))); n
}
flag <- function(x, key) {
  pub <- setdiff(names(x), c("lobbying_year", "period_start", "period_end", "year", "na_flag", "dupe_flag"))
  x[, na_flag := Reduce(`|`, lapply(key, function(k) is.na(x[[k]])))]
  x[, dupe_flag := duplicated(x, by = pub) | duplicated(x, by = pub, fromLast = TRUE)]
}
report <- function(x, name, amount = NULL) {
  cat(sprintf("%s: %d rows, %d columns; na_flag %d; dupe_flag %d\n", name, nrow(x), ncol(x), sum(x$na_flag), sum(x$dupe_flag)))
  by <- x[, .(rows = .N), keyby = year]
  if (!is.null(amount)) by <- x[, .(rows = .N, amount = round(sum(get(amount), na.rm = TRUE))), keyby = year]
  print(by)
}
write_out <- function(x, file) {
  setorderv(x, c("year"), na.last = TRUE)
  f <- file.path(out_dir, file); fwrite(x, f, na = "")
  cat("wrote", f, file.size(f), "bytes\n\n")
}

## Registrations
cat("Registrations\n")
reg <- snake(read_kind("reg", c("Form ID", "Lobbyist/Registrant", "Organization/Firm", "Employer", "Registration Period")))
setnames(reg, c("lobbyist_registrant", "organization_firm"), c("lobbyist", "firm"))
split_period(reg, "registration_period")
reg[, year := as.integer(substr(period_start, 1, 4))]
flag(reg, c("lobbyist", "employer"))
report(reg, "registrations")
cat("lobbyists", uniqueN(reg$lobbyist), "| employers", uniqueN(reg$employer), "| firms", uniqueN(reg$firm), "\n")
write_out(reg, "md_lobby_reg_2022-2026.csv")

## Activity reports
cat("Activity reports\n")
AR <- c("Form ID", "Lobbyist/Registrant", "Organization/Firm", "Employer", "Reporting Period", "Lobbyist Compensation",
        "Staff Expenses", "Office Expenses", "Research Expenses", "Communications", "Witness Fees or Expenses",
        "Other Operating Expenses", "Sponsored Event Expenses", "Tickets to Events Expenses", "Meal & Bev at Meetings",
        "Meal & Bev for Speaking", "Meal & Bev for Officials", "Gift expenses", "Total Expenses")
ar <- snake(read_kind("ar", AR))
setnames(ar, c("lobbyist_registrant", "organization_firm"), c("lobbyist", "firm"))
amt_cols <- names(ar)[6:19]
cat("bare '$' amounts:", sum(sapply(amt_cols, function(v) sum(ar[[v]] == "$", na.rm = TRUE))), "\n")
for (v in amt_cols) set(ar, j = v, value = money(ar[[v]]))
split_period(ar, "reporting_period")
ar[, year := as.integer(substr(period_start, 1, 4))]
flag(ar, c("lobbyist", "employer", "lobbyist_compensation"))
report(ar, "activity reports", "lobbyist_compensation")
cat("total_expenses by year:\n"); print(ar[, .(total_expenses = round(sum(total_expenses, na.rm = TRUE))), keyby = year])
write_out(ar, "md_lobby_activity_2022-2026.csv")

## Political contributions
cat("Political contributions\n")
pc <- snake(read_kind("pc", c("Form ID", "Lobbyist", "Recipient", "Contribution", "Reporting Period")))
pc[, contribution := money(contribution)]
split_period(pc, "reporting_period")
pc[, year := as.integer(substr(period_start, 1, 4))]
flag(pc, c("lobbyist", "recipient", "contribution"))
report(pc, "political contributions", "contribution")
cat("lobbyists", uniqueN(pc$lobbyist), "| recipients", uniqueN(pc$recipient), "\n")
write_out(pc, "md_lobby_contribs_2022-2026.csv")

## Gifts, meals and events
cat("Gifts, meals and events\n")
GIFT <- c("Form ID", "Lobbyist", "Recipient", "Value", "Date", "Nature of Gift", "Role of Recipient", "Relationship",
          "Name of Official", "Title of Official")
MEAL <- c("Form ID", "Lobbyist", "Recipient", "Value", "Date of Meal", "Role of Recipient", "Relationship",
          "Name of Official", "Title of Official")
kinds <- list(eg = list("Employer gift over $75", GIFT), em = list("Employer meal with officials", MEAL),
              pg = list("Personal gift over $75", GIFT), pm = list("Personal meal with officials", MEAL))
gm <- rbindlist(lapply(names(kinds), function(k) {
  d <- snake(read_kind(k, kinds[[k]][[2]]))
  if ("date_of_meal" %in% names(d)) setnames(d, "date_of_meal", "date")
  d[, report_type := kinds[[k]][[1]]]
  d
}), fill = TRUE)
ev <- snake(read_kind("er", c("Form ID", "Lobbyist/Registrant", "Organization/Firm", "Employer", "Event Date",
                              "Total Cost", "Groups Invited", "Sponsors")))
setnames(ev, c("lobbyist_registrant", "organization_firm", "event_date", "total_cost", "groups_invited"),
         c("lobbyist", "firm", "date", "value", "recipient"))
ev[, date := mdy(date)]
ev[, report_type := "Event"]
gifts <- rbindlist(list(gm, ev), fill = TRUE)
stopifnot(all(is.na(gifts$date) | grepl("^\\d{4}-\\d\\d-\\d\\d$", gifts$date)))
for (v in c("recipient", "sponsors", "name_of_official")) {
  n <- sum(str_detect(gifts[[v]], ";"), na.rm = TRUE)
  set(gifts, j = v, value = str_replace_all(gifts[[v]], "\\s*;\\s*", " ; "))
  cat(sprintf("%s with ';' (written ' ; '): %d\n", v, n))
}
gifts[, value := money(value)]
gifts[, year := as.integer(substr(date, 1, 4))]
setcolorder(gifts, c("form_id", "report_type", "lobbyist", "firm", "employer", "recipient", "value", "date",
                     "nature_of_gift", "role_of_recipient", "relationship", "name_of_official", "title_of_official",
                     "sponsors", "lobbying_year", "year"))
flag(gifts, c("lobbyist", "recipient", "value", "date"))
print(gifts[, .(rows = .N, value = round(sum(value, na.rm = TRUE)), no_date = sum(is.na(date))), keyby = report_type])
report(gifts, "gifts, meals and events", "value")
write_out(gifts, "md_lobby_gifts_2022-2026.csv")
