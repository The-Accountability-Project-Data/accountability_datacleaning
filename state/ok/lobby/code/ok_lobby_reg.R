# Oklahoma lobbyist principals, snapshot of 2026-12-10 (new TAP dataset), December 2026.
#   Rscript state/ok/lobby/code/ok_lobby_reg.R > state/ok/lobby/code/ok_lobby_reg.log 2>&1   (from the repo root)
# Source: Oklahoma Ethics Commission, The Guardian electronic reporting system (guardian.ok.gov), public search pages,
# CSV export of a blank search (everyone), 2026-12-10 (data/raw/guardian_2026-12-10/):
# - "Lobbyist Principals" (search_principals_export.csv): principal name, lobbyist name, status.
# - "Lobbyists" (search_lobbyists_export.csv): lobbyist name, type, status, email; joined by the lobbyist's name where
#   that name is listed once.
# The exports have no dates, IDs or addresses. One row per principal x lobbyist as published.
suppressPackageStartupMessages({ library(data.table); library(stringr); library(fs); library(here) })
ok <- here("state", "ok", "lobby")
raw <- path(ok, "data", "raw", "guardian_2026-12-10")
out_dir <- dir_create(path(ok, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
# one lobbyist's name has unescaped quotes (GILL, LOYED "TREY'"); fread reads it whole
p <- fread(path(raw, "search_principals_export.csv"), colClasses = "character", na.strings = NULL, encoding = "UTF-8")
l <- fread(path(raw, "search_lobbyists_export.csv"), colClasses = "character", na.strings = NULL, encoding = "UTF-8")
stopifnot(identical(names(p), c("Principal Name", "Lobbyist Name", "Status")),
          identical(names(l), c("Name", "Type", "Status", "Email", "Report", "Filed", "HasAmendment")))
cat("principal rows", nrow(p), "; lobbyist rows", nrow(l), "\n")
cat("lobbyist export: Report/Filed/HasAmendment filled:", l[Report != "" | Filed != "" | HasAmendment != "", .N], "\n")
setnames(p, c("principal", "lobbyist", "status"))
for (j in names(p)) set(p, j = j, value = na_blank(p[[j]]))
l <- l[, .(lobbyist = na_blank(Name), lobbyist_type = na_blank(Type), lobbyist_status = na_blank(Status), lobbyist_email = na_blank(Email))]
once <- l[, if (.N == 1) .SD, by = lobbyist]
cat("lobbyist names listed more than once (not joined):", l[, .N, by = lobbyist][N > 1, .N], "\n")
x <- merge(p, once, by = "lobbyist", all.x = TRUE, sort = FALSE)
cat("principal rows with the lobbyist's type and email:", x[!is.na(lobbyist_type), .N], "of", nrow(x), "\n")
# "LAST, FIRST" or "LAST, SUFFIX, FIRST" ("LAM, III, JESS", "GONZALEZ, PH.D., MANNY")
nm <- str_match(x$lobbyist, "^([^,]+?)\\s*,\\s*(?:([^,]+?)\\s*,\\s*)?([^,]*)$")
x[, `:=`(lobbyist_last_name = na_blank(nm[, 2]), lobbyist_suffix = na_blank(nm[, 3]), lobbyist_first_name = na_blank(nm[, 4]))]
x[, lobbyist_name := na_blank(paste(fcoalesce(lobbyist_first_name, ""), fcoalesce(lobbyist_last_name, ""), fcoalesce(lobbyist_suffix, "")))]
x[is.na(nm[, 1]), lobbyist_name := lobbyist]
print(x[, .N, keyby = status]); print(x[, .N, keyby = lobbyist_type])
x[, dupe_flag := duplicated(x, by = c("principal", "lobbyist", "status")) | duplicated(x, by = c("principal", "lobbyist", "status"), fromLast = TRUE)]
x[, na_flag := is.na(principal) | is.na(lobbyist)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "; principals", uniqueN(x$principal), "; lobbyists", uniqueN(x$lobbyist), "\n")
COLS <- c("principal", "lobbyist", "status", "lobbyist_last_name", "lobbyist_first_name", "lobbyist_suffix", "lobbyist_name",
          "lobbyist_type", "lobbyist_status", "lobbyist_email", "dupe_flag", "na_flag")
setorder(x, principal, lobbyist, na.last = TRUE)
f <- path(out_dir, "ok_lobby_principals_snapshot_2026.csv")
fwrite(x[, ..COLS], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
