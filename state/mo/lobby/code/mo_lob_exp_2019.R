# Missouri lobbyist expenditures (TAP dataset 287), December 2026.
#   Rscript state/mo/lobby/code/mo_lob_exp_2019.R   (from the accountability_datacleaning root)
# Two files, both in the columns of the 2020 file (mo_lob_exp_combined_clean.csv), new columns at the end:
#  1. mo_lob_exp_2004-2018.csv: the 2020 file without its 827 rows from the new (2019) filing system, which carry a
#     report_group_id. They are replaced by file 2. Everything else as in the 2020 file.
#  2. mo_lob_exp_2019-2026.csv: Missouri Ethics Commission, Lobbyist Expenditure Search
#     (https://mec.mo.gov/MEC/Lobbying/LobExpSearch.aspx), all expenditure and recipient types, dates 01/01/2018 to
#     12/03/2026, "Export to CSV", saved 2026-12-03 as data/raw/mec2026/lob_exp_2018-01-01_2026-12-03.csv
#     (first expenditure 01/02/2019: the new system starts January 2019).
#     - The export does not escape quotes inside a field (one row: principal `Joseph D. "Chip" Sheppard, III`); a quote
#       with no comma on either side is doubled before parsing.
#     - Rows with a "Version To" are earlier versions replaced by an amended report: dropped.
#     - Recipient "Last, First - Title" -> recipient_name "First Last", recipient_title; Group rows (no title) -> group.
#       A spouse/child or staff title "Spouse/Child (Last, First )" -> recipient_title "Spouse/Child", public_official
#       "Last, First", public_official_name "First Last".
#     - year from expenditure_date. report, public_official_title, ind_id, gro_id and their amend_ ids are not in the export.
suppressPackageStartupMessages({ library(data.table); library(stringr); library(fs); library(here) })
mo <- here("state", "mo", "lobby")
out_dir <- dir_create(path(mo, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

COLS <- c("lob_id", "lob_first_name", "lob_last_name", "report", "public_official", "recipient", "expenditure_date",
          "expenditure_category", "description", "prin_amount", "principal_name", "amend_reason", "ind_id",
          "amend_ind_id", "expenditure_type", "year", "recipient_name", "recipient_title", "group", "gro_id",
          "amend_gro_id", "public_official_name", "public_official_title", "report_group_id", "dupe_flag")
NEW <- c("amended", "version_from", "version_to", "na_flag")

# 1. The 2020 file, minus its 2019 rows
old <- fread(path(mo, "data", "prev", "mo_lob_exp_combined_clean.csv"), colClasses = "character", na.strings = NULL,
             encoding = "UTF-8")
stopifnot(identical(names(old), COLS), nrow(old) == 171485)
is19 <- old$report_group_id != ""
cat("2020 file:", nrow(old), " rows from the 2019 system (report_group_id):", sum(is19), "\n")
old <- old[!is19]
for (j in NEW) set(old, j = j, value = "")
f1 <- path(out_dir, "mo_lob_exp_2004-2018.csv")
fwrite(old[, c(COLS, NEW), with = FALSE], f1)
cat("wrote", f1, nrow(old), "rows\n")

# 2. 2019-2026 from the Lobbyist Expenditure Search
raw <- readLines(path(mo, "data", "raw", "mec2026", "lob_exp_2018-01-01_2026-12-03.csv"), encoding = "UTF-8", warn = FALSE)
raw <- str_replace_all(raw, '(?<=[^,"])"(?=[^,"])', '""')
x <- fread(text = paste(raw, collapse = "\n"), colClasses = "character", na.strings = NULL)
stopifnot(ncol(x) == 13, nrow(x) == 1711)
setnames(x, c("lob_id", "lob_first_name", "lob_last_name", "recipient", "principal_name", "expenditure_type",
              "expenditure_category", "expenditure_date", "prin_amount", "amended", "description", "version_from",
              "version_to"))
for (j in names(x)) set(x, j = j, value = na_blank(str_replace_all(x[[j]], '""', '"')))
cat("export rows:", nrow(x), " earlier versions (Version To set) dropped:", sum(!is.na(x$version_to)), "\n")
x <- x[is.na(version_to)]
x[, expenditure_date := as.IDate(expenditure_date, format = "%m/%d/%Y")]
x[, year := as.character(year(expenditure_date))]
x[, prin_amount := str_remove_all(prin_amount, "[$,]")]
x[, amend_reason := na_blank(str_remove(amended, "^Yes\\s*-\\s*"))][amended == "No", amend_reason := NA]
grp <- x$expenditure_type == "Group"
x[grp, `:=`(group = recipient, recipient = NA)]
x[!grp, `:=`(who = na_blank(str_remove(recipient, "\\s+-\\s+[^-]*$")),
             recipient_title = na_blank(str_match(recipient, "\\s+-\\s+([^-]*)$")[, 2]))]
x[!grp, recipient_name := fifelse(str_detect(who, ","),
                                  na_blank(paste(str_match(who, ",(.*)$")[, 2], str_match(who, "^([^,]*),")[, 2])), who)]
# Spouse/child or staff of an official: "Spouse/Child (Last, First )" -> recipient_title, public_official_name
po <- str_match(x$recipient_title, "^(.*?)\\s*\\((.*)\\)$")
x[!is.na(po[, 1]), `:=`(recipient_title = na_blank(po[!is.na(po[, 1]), 2]),
                        public_official = na_blank(po[!is.na(po[, 1]), 3]))]
x[!is.na(public_official), public_official_name := fifelse(str_detect(public_official, ","),
  na_blank(paste(str_match(public_official, ",(.*)$")[, 2], str_match(public_official, "^([^,]*),")[, 2])), public_official)]
x[, who := NULL]
for (j in setdiff(c(COLS, NEW), names(x))) set(x, j = j, value = NA_character_)
d <- setdiff(c(COLS, NEW), c("dupe_flag", "na_flag"))
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
x[, na_flag := is.na(lob_id) | is.na(principal_name) | is.na(prin_amount) | is.na(expenditure_date) |
               (is.na(recipient_name) & is.na(group))]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")
f2 <- path(out_dir, sprintf("mo_lob_exp_%s-%s.csv", min(x$year), max(x$year)))
fwrite(x[, c(COLS, NEW), with = FALSE], f2, na = "")
cat("wrote", f2, nrow(x), "rows\n")
print(x[, .(rows = .N, amount = sum(as.numeric(prin_amount))), keyby = .(year, expenditure_type)])
