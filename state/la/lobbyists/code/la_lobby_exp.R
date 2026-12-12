# Louisiana lobbyist expenditures, 2009-2026 (TAP dataset 228), December 2026.
#   Rscript state/la/lobbyists/code/la_lobby_exp.R > state/la/lobbyists/code/la_lobby_exp.log 2>&1   (from the repo root)
# Sources (Louisiana Board of Ethics):
# - Report periods 2009-2018: the rows of the 2020 build (data/prev/la_exp_clean.csv, from a December 2020 records
#   request), values as published there, including the "no expense" filings ($0, no recipient).
# - Report periods 2019-2026: the Board's lobbyist expenditure search (ethics.la.gov/LobbyistData), "Export to CSV"
#   by report period, downloaded 2026-12-09 to data/raw/ethics_2026-12-09/exp/ (2009-2021 by year; 2022-2026 in
#   Jan-Jun, Jul-Sep and Oct-Dec pieces). Expenditures only (no $0 filings); no lobbyist ID, address or filing date.
#   2019 comes from the website: it has 4,031 expenditures against the 2020 build's 3,566.
# - Lobbyist address, phone and employer for 2019-2026 rows: each lobbyist's detail page (LobbyistDetail.aspx), scraped
#   2026-12-09 (data/raw/ethics_2026-12-09/det/details.jsonl), matched by the lobbyist's name as listed.
# The website's text is HTML-escaped ("&#39;"); it is unescaped. year = the report period's year for website rows
# (the 2020 build's year is the year filed).
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(jsonlite); library(xml2) })
la <- here("state", "la", "lobbyists")
raw <- path(la, "data", "raw", "ethics_2026-12-09")
out_dir <- dir_create(path(la, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
unesc <- function(v) { u <- unique(v[!is.na(v) & str_detect(v, "&")]); if (!length(u)) return(v)
  m <- vapply(u, function(s) xml_text(read_html(paste0("<p>", s, "</p>"))), ""); i <- match(v, u); v[!is.na(i)] <- m[i[!is.na(i)]]; v }

old <- fread(path(la, "data", "prev", "la_exp_clean.csv"), colClasses = "character", na.strings = "")
OLD <- copy(names(old))   # copy: names() is changed in place by := below
old[, rp_year := str_extract(report_period, "\\d+$")][, rp_year := fifelse(nchar(rp_year) == 2, paste0("20", rp_year), rp_year)]
cat("2020 build rows", nrow(old), "\n"); print(old[, .(rows = .N, expenditures = sum(!expence_type %in% c("NOEXPENSE", "NOEXPENSEPRIOR"))), keyby = rp_year])
keep_old <- old[rp_year <= "2018"][, c("rp_year", "dupe_flag", "na_flag") := NULL]
keep_old[, source := "2020 build (records request)"]

# ---- website exports, 2019-2026 ----
files <- dir_ls(path(raw, "exp"), regexp = "la_lobby_exp_\\d{4}(_(H1|Q3|Q4))?\\.csv$")
w <- rbindlist(lapply(files, function(f) { d <- fread(f, colClasses = "character", na.strings = "", encoding = "UTF-8"); d[, file := path_file(f)]; d }))
setnames(w, c("LobbyistName", "Report Period", "Branch", "Amount", "Expenditure Type", "Recipient Name (Individual Only)",
              "Department (Executive Branch Individual Only)", "Agency (Executive Branch Individual Only)",
              "Group Name (Group Only)", "Group Event Description (Group Only)"),
         c("lobbyist", "report_period", "branch", "amount", "expence_type", "recipient", "department", "agency",
           "group_name", "group_description"))
for (j in setdiff(names(w), "file")) set(w, j = j, value = na_blank(unesc(w[[j]])))
w[, rp_year := str_extract(report_period, "\\d{4}$")]
cat("website rows", nrow(w), "\n"); print(w[, .N, keyby = rp_year])
w <- w[rp_year >= "2019"]

# ---- lobbyist details ----
det <- rbindlist(lapply(readLines(path(raw, "det", "details.jsonl")), function(l) {
  x <- fromJSON(l)
  a <- x$address; e <- x$employer
  csz <- function(v) if (length(v)) v[length(v)] else NA_character_
  data.table(list_name = x$list_name, detail_name = x$name, lobbyist_status = x$status,
             street = if (length(a) > 1) paste(a[-length(a)], collapse = " ") else NA_character_, csz = csz(a),
             lobbyist_phone = x$phone, lobbyist_employer = if (length(e)) e[1] else NA_character_,
             employer_street = if (length(e) > 2) paste(e[2:(length(e) - 1)], collapse = " ") else NA_character_,
             employer_csz = if (length(e) > 1) e[length(e)] else NA_character_)
}), fill = TRUE)
nk <- function(s) str_to_upper(str_squish(str_replace_all(s, "\\s*,\\s*", ", ")))
det[, k := nk(list_name)]
det <- det[!is.na(detail_name)]          # drop the pages the site answered with its error page
det <- unique(det, by = c("k", "detail_name", "street", "csz", "lobbyist_employer"))   # fetched twice across runs
cat("detail pages", nrow(det), "; names with different details (two lobbyists, one name):", det[, .N, by = k][N > 1, .N], "\n")
det <- det[, if (.N == 1) .SD, by = k]
split_csz <- function(v) { m <- str_match(v, "^(.*),\\s*(.*?)\\s+([0-9-]{5,10})$"); data.table(city = m[, 2], state = m[, 3], zip = m[, 4]) }
a <- split_csz(det$csz); e <- split_csz(det$employer_csz)
det[, `:=`(m_city = a$city, m_state = a$state, m_zip = a$zip, employer_city = e$city, employer_state = e$state, employer_zip = e$zip)]
w[, k := nk(lobbyist)]
w <- merge(w, det, by = "k", all.x = TRUE, sort = FALSE)
cat("website rows with the lobbyist's detail page:", w[!is.na(detail_name), .N], "of", nrow(w), "\n")

nm <- str_match(w$lobbyist, "^([^,]+?)\\s*,\\s*(\\S+)\\s*(.*)$")
rc <- str_match(w$recipient, "^([^,]+?)\\s*,\\s*(.*)$")
memo <- function(f) function(v) { u <- unique(v); f(u)[match(v, u)] }
wr <- w[, .(last_name_first_name = lobbyist, lob_last_name = na_blank(nm[, 2]), lob_first_name = na_blank(nm[, 3]),
            lob_middle = na_blank(nm[, 4]), report_period, branch, expence_type,
            last_name = na_blank(rc[, 2]), first_name = na_blank(rc[, 3]), department, agency, group_name, group_description,
            amount = as.character(as.numeric(str_remove_all(amount, "[$,]"))), year = rp_year,
            m_street_norm = memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))(street),
            m_city_clean = memo(function(v) normal_city(v, abbs = usps_city, states = c("LA", "DC", "LOUISIANA"), na = invalid_city, na_rep = TRUE))(m_city),
            m_state_norm = normal_state(m_state, abbreviate = TRUE, na_rep = TRUE), m_zip5 = normal_zip(m_zip, na_rep = TRUE),
            lobbyist_phone, lobbyist_status, lobbyist_employer, employer_street, employer_city, employer_state, employer_zip,
            source = paste("Board of Ethics website 2026-12-09:", file))]
cat("unparsed amounts:", wr[is.na(amount), .N], "\n")

x <- rbind(keep_old, wr, fill = TRUE)
SRC <- setdiff(names(x), c("source", "dupe_flag", "na_flag"))
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(last_name_first_name) | is.na(report_period) | is.na(amount)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")
x[, ry := str_extract(report_period, "\\d+$")][, ry := fifelse(nchar(ry) == 2, paste0("20", ry), ry)]
print(x[, .(rows = .N, expenditures = sum(!expence_type %in% c("NOEXPENSE", "NOEXPENSEPRIOR")),
            with_address = sum(!is.na(m_street_norm)), amount = round(sum(as.numeric(amount), na.rm = TRUE))), keyby = .(report_year = ry)])
x[, ry := NULL]
NEW <- c("lobbyist_phone", "lobbyist_status", "lobbyist_employer", "employer_street", "employer_city", "employer_state",
         "employer_zip", "source")
COLS <- c(OLD, NEW)
if (!all(names(x) %in% COLS)) stop("unexpected columns: ", paste(setdiff(names(x), COLS), collapse = ", "))
f <- path(out_dir, "la_lobby_exp_2009-2026.csv")
fwrite(x[, ..COLS], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
