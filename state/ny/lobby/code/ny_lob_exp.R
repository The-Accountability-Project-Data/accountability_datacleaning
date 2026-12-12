# New York lobbyist bi-monthly compensation and expenses 2019-present (TAP dataset 488), December 2026.
#   Rscript state/ny/lobby/code/ny_lob_exp.R   (from the accountability_datacleaning root)
# Source: Commission on Ethics and Lobbying in Government (COELIG) Public Search Query,
# https://reports.ethics.ny.gov/PublicQuery : Search by Lobbying Focus > Subjects Lobbied, subject ALL, filer type
# Lobbyist, filing type Bi Monthlies, one search per year and two-month period. The page fills its table from
# POST /publicquery/Focus/GetSubjectsLobbied; that response (JSON, every row) was saved as
# state/ny/lobby/exp/data/raw/subjects_<year>_<period>.json on 2026-12-03.
# One record = one bi-monthly report (Form Submission ID) of a principal lobbyist for a contractual client and its
# beneficial client(s) in a period; an amended report appears once, as its latest amendment. Values as published,
# trimmed. A report with more than one principal lobbyist or client (rare) has their names, IDs and addresses
# joined with " ; ".
source(here::here("state", "ny", "lobby", "code", "ny_lobby_common.R"))
raw_dir <- here("state", "ny", "lobby", "exp", "data", "raw")
out_dir <- dir_create(here("state", "ny", "lobby", "exp", "data", "clean"))

`%||%` <- function(a, b) if (is.null(a)) b else a
j1 <- function(l, f) na_blank(paste(vapply(l, function(e) fcoalesce(as.character(e[[f]] %||% NA), ""), ""), collapse = " ; "))
party <- function(l, prefix) {
  s <- if (length(l)) split_addr(vapply(l, function(e) str_replace_all(e$Addr %||% "", "<BR ?/?>", "<BR/>"), "")) else split_addr("")
  j <- function(v) na_blank(paste(fcoalesce(v, ""), collapse = " ; "))
  out <- list(name = j1(l, "Name"), current_name = j1(l, "CurrentName"), id = j1(l, "Id"),
              addr = j(s$street), city = j(s$city), state = j(s$state), zip = j(s$zip))
  setNames(out, paste0(prefix, "_", names(out)))
}
dollars <- function(x) as.numeric(str_remove_all(x, "[$,\\s]"))
PERIODS <- c("JANUARY/FEBRUARY", "MARCH/APRIL", "MAY/JUNE", "JULY/AUGUST", "SEPTEMBER/OCTOBER", "NOVEMBER/DECEMBER")

rows <- list()
for (f in sort(dir_ls(raw_dir, regexp = "subjects_\\d{4}_[A-Z]{2}\\.json$"))) {
  d <- fromJSON(f, simplifyVector = FALSE)
  stopifnot(length(d$data) == d$recordsTotal)
  cat(basename(f), d$recordsTotal, "reports\n")
  rows[[f]] <- rbindlist(lapply(d$data, function(r) as.data.table(c(
    list(year = r$JLA_YEAR, period = r$JLA_FORM_SUB_PERIOD, form_submission_id = r$JLA_FORM_SUBMISSION_ID,
         form_conf_num = r$JLA_FORM_CONF_NUM, filing_type = r$FILING_TYPE, form_status = r$JLA_FORM_STATUS_CDE),
    party(r$PrincipalLobbyists$PrincipalLobbyist, "prin_lob"),
    party(r$ContractualClients$Client, "cont_client"),
    party(r$BeneClients$BeneClient, "ben_client"),
    list(compensation = r$TotalCompExpenses %||% NA_character_, total_expenses = r$TotalExpenses %||% NA_character_,
         lobbying_subjects = na_blank(paste(vapply(r$LobbyingSubjectList$Subject, function(e) str_squish(e$descr %||% ""), ""),
                                            collapse = " ; ")))))), fill = TRUE)
}
x <- rbindlist(rows, fill = TRUE); rm(rows)
for (j in names(x)) if (is.character(x[[j]])) set(x, j = j, value = na_blank(x[[j]]))
stopifnot(!anyDuplicated(x$form_submission_id), all(x$period %in% PERIODS))
x[, year := as.integer(year)]
x[, `:=`(compensation = dollars(compensation), total_expenses = dollars(total_expenses))]
x[, period_num := match(period, PERIODS)]
cat("rows:", nrow(x), "\n"); print(x[, .N, keyby = .(year, form_status)])

for (p in c("prin_lob", "cont_client", "ben_client")) clean_addr(x, p)
d <- setdiff(names(x), c("form_submission_id", "form_conf_num"))
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
x[, na_flag := is.na(cont_client_name) | is.na(prin_lob_name) | is.na(compensation)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

COLS <- c("year", "period", "prin_lob_name", "cont_client_name", "ben_client_name", "compensation", "total_expenses",
          "lobbying_subjects", "filing_type", "form_status", "form_submission_id", "form_conf_num",
          "prin_lob_id", "prin_lob_current_name", "prin_lob_addr", "prin_lob_city", "prin_lob_state", "prin_lob_zip",
          "cont_client_id", "cont_client_current_name", "cont_client_addr", "cont_client_city", "cont_client_state",
          "cont_client_zip", "ben_client_id", "ben_client_current_name", "ben_client_addr", "ben_client_city",
          "ben_client_state", "ben_client_zip",
          "prin_lob_addr_clean", "prin_lob_city_clean", "prin_lob_state_clean", "prin_lob_zip_clean",
          "cont_client_addr_clean", "cont_client_city_clean", "cont_client_state_clean", "cont_client_zip_clean",
          "ben_client_addr_clean", "ben_client_city_clean", "ben_client_state_clean", "ben_client_zip_clean",
          "dupe_flag", "na_flag")
stopifnot(all(COLS %in% names(x)))
setorder(x, year, period_num, prin_lob_name, cont_client_name, na.last = TRUE)
f <- path(out_dir, sprintf("ny_lob_exp_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(reports = .N, compensation = sum(compensation, na.rm = TRUE), expenses = sum(total_expenses, na.rm = TRUE)),
        keyby = year])
