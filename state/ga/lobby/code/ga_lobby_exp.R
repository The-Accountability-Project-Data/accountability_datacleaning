# Georgia lobbyist expenditures, 2006-2026 (TAP dataset 347), December 2026.
#   Rscript state/ga/lobby/code/ga_lobby_exp.R > state/ga/lobby/code/ga_lobby_exp.log 2>&1   (from the repo root)
# Sources (Georgia Government Transparency and Campaign Finance Commission, three systems):
# - 2006-2022: the rows of the 2023 build (data/prev/ga_lobby_exp_clean.csv, from the media.ethics.ga.gov
#   expenditure search), values as published there. Its 2023 rows (through May) are replaced by the full year.
# - 2023: legacy expenditure search export, downloaded 2026-12-04 (data/raw/ga_2026-12-04/ga_legacy_exp_2023.xls,
#   HTML table, same 17 columns).
# - 2024-2025: EFile (recordsearch.ethics.ga.gov) expenditure export, 2026-12-04 (ga_efile_expenditures.csv): lobbyist
#   name parts, client and its address, transaction date, type, description, amount, beneficiary, purpose, bill,
#   stance, report, lobbying year. No filer ID: FilerID is the EFile filing entity ID of the lobbyist with that name in
#   that lobbying year (lobbyist list from the site's API, data/raw/efile_clients_2026-12-09/), where only one matches.
# - 2026: PeachFile (peachfile.ethics.ga.gov) bulk expenditure CSV, 2026-12-04 (ga_peachfile_expenditures_2026.csv).
#   An amended report repeats the whole report, so only each report's latest filing is kept (filer, report name:
#   latest filed date, amended over original on the same day). 85 rows have unescaped quotes inside a quoted field
#   (e.g. Othel "Trey" Kelley); the inner quotes are escaped before parsing, and the 5 rows still split on commas
#   inside the description are rejoined (the description is the only free-text field before the fixed tail).
# One row per expenditure. recipient = public officer (POName) where named, else the group, else (2026) the other
# recipient; EFile's beneficiary is its POName. Amounts and dates as published, written as numbers and YYYY-MM-DD.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(xml2); library(jsonlite) })
ga <- here("state", "ga", "lobby")
raw <- path(ga, "data", "raw", "ga_2026-12-04")
out_dir <- dir_create(path(ga, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
blank_all <- function(d) { for (j in names(d)) set(d, j = j, value = na_blank(as.character(d[[j]]))); d }
money <- function(v) { n <- suppressWarnings(as.numeric(str_remove_all(v, "[$,]"))); ifelse(is.na(n), NA_character_, format(n, scientific = FALSE, trim = TRUE, drop0trailing = TRUE)) }

old <- fread(path(ga, "data", "prev", "ga_lobby_exp_clean.csv"), colClasses = "character", na.strings = "")
OLD <- names(old)
cat("2023 build rows", nrow(old), "\n"); print(old[, .N, keyby = ReportYear])
keep_old <- old[ReportYear <= "2022"][, dupe_flag := NULL]
keep_old[, source := "2023 build (legacy expenditure search)"]

# ---- 2023 legacy ----
h <- read_html(path(raw, "ga_legacy_exp_2023.xls"), encoding = "UTF-8")
tr <- xml_find_all(h, "//table//tr")
cells <- lapply(tr, function(r) xml_text(xml_find_all(r, "./td|./th")))
leg <- as.data.table(do.call(rbind, lapply(cells[-1], function(z) { length(z) <- length(cells[[1]]); z })))
setnames(leg, cells[[1]]); leg <- blank_all(leg)
stopifnot(identical(names(leg), setdiff(OLD, "dupe_flag")))
leg[, `:=`(Date = format(as.IDate(as.POSIXct(Date, format = "%m/%d/%Y %I:%M:%S %p", tz = "UTC"))), Amount = money(Amount),
           source = "legacy expenditure search 2026-12-04")]
cat("legacy 2023 rows", nrow(leg), "; 2023 build had", old[ReportYear == "2023", .N], "\n")

# ---- 2024-2025 EFile ----
ef <- fread(path(raw, "ga_efile_expenditures.csv"), skip = 1, colClasses = "character", na.strings = "", encoding = "UTF-8")
ef <- blank_all(ef)
grid <- rbindlist(lapply(readLines(path(ga, "data", "raw", "efile_clients_2026-12-09", "lobbyists_grid.jsonl")),
                         function(l) as.data.table(fromJSON(l))), fill = TRUE)
gk <- unique(grid[, .(k = str_to_upper(paste(lastName, firstName, fcoalesce(middleName, ""), lobbyingYear)), filingEntityId)])
gk <- gk[, if (uniqueN(filingEntityId) == 1) .(fid = as.character(filingEntityId[1])), by = k]
ef[, k := str_to_upper(paste(`Lobbyist Last Name`, `Lobbyist First Name`, fcoalesce(`Lobbyist Middle Name`, ""), `Lobbying Year`))]
ef <- merge(ef, gk, by = "k", all.x = TRUE, sort = FALSE)
cat("EFile rows", nrow(ef), "; with a filer ID from the lobbyist list:", ef[!is.na(fid), .N], "\n")
efr <- ef[, .(ReportYear = `Lobbying Year`, FilerID = fid,
  Name = paste0(`Lobbyist Last Name`, ", ", `Lobbyist First Name`, fifelse(is.na(`Lobbyist Middle Name`), "", paste0(" ", `Lobbyist Middle Name`))),
  FirstName = `Lobbyist First Name`, MiddleName = `Lobbyist Middle Name`, LastName = `Lobbyist Last Name`,
  Association = `Client Name`, POName = Beneficiary, Description, Date = format(as.IDate(`Transaction Date`, format = "%m/%d/%Y")),
  Amount = money(Amount), BillNumber = `Bill Resolution Regulation Or Policy`, expenditure_type = Type, purpose = Purpose,
  stance = Stance, report_name = `Lobbyist Report`, client_address1 = `Client Address Line1`, client_address2 = `Client Address Line2`,
  client_city = `Client City`, client_state = `Client State`, client_zip = `Client Zip`, source = "EFile export 2026-12-04")]

# ---- 2026 PeachFile ----
pl <- readLines(path(raw, "ga_peachfile_expenditures_2026.csv"), encoding = "UTF-8")[-1]
pl <- str_replace_all(pl, '(?<= )"([^",]+)"(?= )', '""\\1""')
hdr <- scan(text = pl[1], what = "", sep = ",", quote = '"', quiet = TRUE)
nh <- length(hdr)
FLD <- '(?:"(?:[^"]|"")*"|[^,"]*)'   # one well-formed CSV field
by_position <- function(l) {
  # the first 9 and last 9 fields are well-formed; the description (field 10) is whatever lies between
  h <- str_match(l, sprintf("^((?:%s,){9})", FLD))[, 2]
  t <- str_match(l, sprintf("((?:,%s){9})$", FLD))[, 2]
  if (is.na(h) || is.na(t)) stop("can't split PeachFile line: ", l)
  d <- substr(l, nchar(h) + 1, nchar(l) - nchar(t))
  d <- str_replace_all(str_remove_all(d, '^"+|"+$'), '""', '"')
  c(scan(text = sub(",$", "", h), what = "", sep = ",", quote = '"', quiet = TRUE, na.strings = character()), d,
    scan(text = sub("^,", "", t), what = "", sep = ",", quote = '"', quiet = TRUE, na.strings = character()))
}
n_pos <- 0L
recs <- lapply(pl[-1], function(l) {
  bad <- FALSE
  v <- withCallingHandlers(
    scan(text = l, what = "", sep = ",", quote = '"', quiet = TRUE, na.strings = character(), blank.lines.skip = FALSE),
    warning = function(w) { bad <<- TRUE; invokeRestart("muffleWarning") })
  if (bad || length(v) != nh) { n_pos <<- n_pos + 1L; v <- by_position(l) }
  stopifnot(length(v) == nh)
  v
})
pf <- as.data.table(do.call(rbind, recs)); setnames(pf, hdr); pf <- blank_all(pf)
cat("PeachFile rows", nrow(pf), "; lines split by position (stray quotes or commas in the description):", n_pos, "\n")
stopifnot(all(pf$Amended %in% c("Yes", "No", NA)))
pf[, filed := as.IDate(`Report Filed Date`, format = "%m/%d/%Y")]
pf[, latest := filed == max(filed), by = .(`Filing Entity ID`, `Report Name`)]
pf[latest == TRUE, latest := Amended == "Yes" | !any(Amended == "Yes"), by = .(`Filing Entity ID`, `Report Name`, filed)]
cat("PeachFile filer x report:", uniqueN(pf, by = c("Filing Entity ID", "Report Name")), "; filed more than once:",
    pf[, uniqueN(paste(filed, Amended)) > 1, by = .(`Filing Entity ID`, `Report Name`)][V1 == TRUE, .N],
    "; rows dropped as superseded:", pf[latest == FALSE, .N], "; kept:", pf[latest == TRUE, .N], "\n")
pf <- pf[latest == TRUE]
pfr <- pf[, .(ReportYear = fifelse(str_detect(`Report Name`, "^\\d{4} "), substr(`Report Name`, 1, 4), substr(`Transaction Date`, 7, 10)),
  FilerID = `Filing Entity ID`,
  Name = paste0(`Lobbyist Last Name`, ", ", `Lobbyist First Name`, fifelse(is.na(`Lobbyist Middle Name`), "", paste0(" ", `Lobbyist Middle Name`))),
  FirstName = `Lobbyist First Name`, MiddleName = `Lobbyist Middle Name`, LastName = `Lobbyist Last Name`,
  Association = `Client Name`, GroupName = `Group Name`, POName = `Public Officer Name`, Description,
  Date = format(as.IDate(`Transaction Date`, format = "%m/%d/%Y")), Amount = money(`Transaction Amount`),
  BillNumber = `Bill or Resolution or Regulations or Policy`, expenditure_type = `Expenditure Type`, purpose = Purpose,
  stance = Stance, other_recipient = `Other Recipient Name`, transaction_id = `Transaction ID`, amended = Amended,
  report_name = `Report Name`, report_filed_date = format(filed), source = "PeachFile bulk CSV 2026-12-04")]

# ---- combine ----
x <- rbind(keep_old, leg, efr, pfr, fill = TRUE)
x[, recipient := fcoalesce(POName, GroupName, other_recipient)]
cat("unparsed: date", x[is.na(Date), .N], " amount", x[is.na(Amount), .N], "\n")
SRC <- setdiff(names(x), c("source", "recipient"))
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(Name) | is.na(Date) | is.na(Amount)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), " no recipient", x[is.na(recipient), .N], "\n")
print(x[, .(rows = .N, with_recipient = sum(!is.na(recipient)), amount = round(sum(as.numeric(Amount), na.rm = TRUE))), keyby = .(ReportYear, source)])
NEW <- c("recipient", "expenditure_type", "purpose", "stance", "other_recipient", "transaction_id", "amended", "report_name",
         "report_filed_date", "client_address1", "client_address2", "client_city", "client_state", "client_zip", "na_flag", "source")
COLS <- c(OLD, NEW)
if (!all(names(x) %in% COLS)) stop("unexpected columns: ", paste(setdiff(names(x), COLS), collapse = ", "))
print(merge(old[, .(build_2023 = .N), keyby = ReportYear], x[, .(new = .N), keyby = ReportYear], all = TRUE))
setorder(x, Date, Name, na.last = TRUE)
f <- path(out_dir, sprintf("ga_lobby_exp_%s-%s.csv", min(x$ReportYear), max(x$ReportYear)))
fwrite(x[, ..COLS], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
