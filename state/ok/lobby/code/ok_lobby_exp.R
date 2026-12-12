# Oklahoma lobbyist expenditures, 2015-2026 (new TAP dataset), December 2026.
#   Rscript state/ok/lobby/code/ok_lobby_exp.R > state/ok/lobby/code/ok_lobby_exp.log 2>&1   (from the repo root)
# Source: Oklahoma Ethics Commission, The Guardian electronic reporting system, "Download Data"
# (guardian.ok.gov/PublicSite/DataDownload.aspx): <year>_LobbyistExpenditures.csv.zip for 2014-2026 and the file
# layout (OKLobbyistExpendituresFileLayout.pdf), downloaded 2026-12-10 to data/raw/guardian_2026-12-10/. The 2014
# file has a header only. Files are windows-1252; output is UTF-8.
# One row per expenditure as published (Expenditure ID is unique), including the negative offsets that cancel an
# updated item (flagged `offset`). Values as published.
suppressPackageStartupMessages({ library(data.table); library(stringr); library(fs); library(here) })
ok <- here("state", "ok", "lobby")
raw <- path(ok, "data", "raw", "guardian_2026-12-10", "csv")
out_dir <- dir_create(path(ok, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
HEAD <- c("Expenditure ID", "LobbyistID", "Lobbyist FirstName", "Lobbyist MiddleName", "Lobbyist LastName",
          "Lobbyist Suffix", "Expenditure Type", "Expenditure Date", "Expenditure Cost", "Meal Type",
          "Other Meal Description", "Explanation", "Recipient First Name", "Recipient Middle Name", "Recipient Last Name",
          "Recipient Suffix", "Recipient Type", "Recipient Title", "Recipient Agency/Office",
          "Relationship to State Officer or Employee", "Family Member Name", "Principal Name",
          "Principal's Percentage Cost", "Caucus", "Committee/Subcommittee", "Event Location", "Event City", "Event State")
NEW <- c("expenditure_id", "lobbyist_id", "lobbyist_first_name", "lobbyist_middle_name", "lobbyist_last_name",
         "lobbyist_suffix", "expenditure_type", "expenditure_date_raw", "amount", "meal_type", "other_meal_description",
         "explanation", "recipient_first_name", "recipient_middle_name", "recipient_last_name", "recipient_suffix",
         "recipient_type", "recipient_title", "recipient_agency", "relationship", "family_member_name", "principal_name",
         "principal_percentage_cost", "caucus", "committee", "event_location", "event_city", "event_state")
files <- dir_ls(raw, regexp = "\\d{4}_LobbyistExpenditures\\.csv$")
x <- rbindlist(lapply(files, function(f) {
  txt <- iconv(readLines(f, warn = FALSE, encoding = "bytes"), from = "windows-1252", to = "UTF-8")
  stopifnot(!anyNA(txt))
  d <- fread(text = paste(txt, collapse = "\n"), colClasses = "character", na.strings = NULL, sep = ",", quote = "\"")
  stopifnot(identical(names(d), HEAD))
  cat(path_file(f), nrow(d), "rows\n")
  d[, file := path_file(f)]
  d
}))
setnames(x, HEAD, NEW)
for (j in NEW) set(x, j = j, value = na_blank(x[[j]]))
stopifnot(!anyDuplicated(x$expenditure_id))
x[, expenditure_date := format(as.IDate(expenditure_date_raw, format = "%m/%d/%Y"))]
cat("unparsed dates:", x[!is.na(expenditure_date_raw) & is.na(expenditure_date), .N], "\n")
x[, year := substr(expenditure_date, 1, 4)]
cat("rows whose year differs from the file's year:", x[year != substr(file, 1, 4), .N], "\n")
cat("unparsed amounts:", x[!is.na(amount) & is.na(suppressWarnings(as.numeric(amount))), .N], "\n")
cat("negative amounts:", x[as.numeric(amount) < 0, .N], "\n")
print(x[as.numeric(amount) < 0, .N, keyby = expenditure_type])
print(head(x[as.numeric(amount) < 0, .(expenditure_id, lobbyist_last_name, expenditure_date, amount, explanation)], 6))
# offsets: a filed item that was later updated is cancelled by a negative row ("Offset due to update of filed item");
# the offset has its own ID and no link to the item it cancels, so all rows are kept and offsets are flagged
x[, offset := str_detect(fcoalesce(explanation, ""), "^Offset due to")]
cat("offset rows:", sum(x$offset), "; negative rows not marked offset:", x[as.numeric(amount) < 0 & !offset, .N],
    "; offsets not negative:", x[offset & as.numeric(amount) >= 0, .N], "\n")
joinn <- function(...) na_blank(do.call(paste, c(lapply(list(...), function(v) fcoalesce(v, "")), sep = " ")))
x[, lobbyist_name := joinn(lobbyist_first_name, lobbyist_middle_name, lobbyist_last_name, lobbyist_suffix)]
x[, recipient_name := joinn(recipient_first_name, recipient_middle_name, recipient_last_name, recipient_suffix)]
print(x[, .N, keyby = expenditure_type]); print(x[, .N, keyby = recipient_type]); print(x[, .N, keyby = meal_type])
SRC <- setdiff(names(x), c("file", "expenditure_id", "offset"))
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(lobbyist_name) | is.na(recipient_name) | is.na(amount) | is.na(expenditure_date)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "; no recipient", x[is.na(recipient_name), .N], "\n")
print(x[, .(rows = .N, lobbyists = uniqueN(lobbyist_id), recipients = uniqueN(recipient_name),
            amount = round(sum(as.numeric(amount), na.rm = TRUE))), keyby = year])
COLS <- c("year", "expenditure_date", NEW[NEW != "expenditure_date_raw"], "lobbyist_name", "recipient_name",
          "offset", "dupe_flag", "na_flag")
COLS <- c(COLS[1:2], setdiff(COLS[-(1:2)], c("year", "expenditure_date")))
setorder(x, expenditure_date, lobbyist_last_name, na.last = TRUE)
f <- path(out_dir, sprintf("ok_lobby_exp_%s-%s.csv", min(x$year, na.rm = TRUE), max(x$year, na.rm = TRUE)))
fwrite(x[, ..COLS], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
