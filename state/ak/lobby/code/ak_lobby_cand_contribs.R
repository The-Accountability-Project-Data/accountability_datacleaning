# Alaska lobbyist contributions to legislative candidates (APOC form 15-5A), 2014-2026. December 2026.
#   Rscript state/ak/lobby/code/ak_lobby_cand_contribs.R > state/ak/lobby/code/ak_lobby_cand_contribs.log 2>&1
# Source: Alaska Public Offices Commission, Lobbyist Contributions to Candidate (15-5a) Filings
# (https://aws.state.ak.us/ApocReports/Lobbying/LOCCForms.aspx), Report Year "Any", Status "Complete, Not Amended":
# 230 reports. The search export (Lobbyist_Candidate_Contributions_12-04-2026.CSV) has one row per report with a count
# and a sum; the contributions are listed only on each report's page (Common/View.aspx?ID=<id>&ViewType=LOCC). On
# 2026-12-04 the 230 report IDs were read from the search grid and each report page was opened in a web browser; the
# page text, its contributions table and the grid row were saved to ak_locc_pages_2026-12-04.json.
# One output row per contribution. Lobbyist name and addresses from the report page; report year, submitted date and
# status from the search grid. The candidate cell ("2018 - Kiehl, Jesse (State Primary Election , State General
# Election )") is kept as published and split into candidate_election_year, candidate_name and election.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here)
  library(jsonlite) })
ak <- here("state", "ak", "lobby")
raw_dir <- path(ak, "data", "raw", "apoc_2026-12-04")
out_dir <- dir_create(path(ak, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
money <- function(v) as.numeric(str_remove_all(v, "[$,]"))

j <- fromJSON(path(raw_dir, "ak_locc_pages_2026-12-04.json"), simplifyVector = FALSE)
stopifnot(length(j$pages) == 230L, setequal(names(j$pages), names(j$grid)))

field <- function(txt, label, n = 1) {   # n-th "Label: value" line
  m <- str_match_all(txt, regex(paste0("(?m)^", label, ":[ \\t]*(.*)$")))[[1]]
  if (nrow(m) < n) NA_character_ else na_blank(m[n, 2])
}
csz <- function(v) {   # "Anchorage, Alaska 99517"
  m <- str_match(v, "^(.*?),\\s*(.*?)\\s+([0-9A-Za-z -]+)$")
  list(city = na_blank(m[, 2]), state = na_blank(m[, 3]), zip = na_blank(m[, 4]))
}

rep <- rbindlist(lapply(names(j$pages), function(id) {
  p <- j$pages[[id]]; g <- unlist(j$grid[[id]]); t <- p$text
  pc <- csz(field(t, "City, State Zip", 1)); lc <- csz(field(t, "City, State Zip", 2))
  data.table(report_id = id, report_year = g[1], grid_lobbyist = g[2], grid_count = as.integer(g[3]),
    grid_sum = money(g[4]), submitted = g[14], status = g[15],
    form_status = na_blank(str_match(t, "\\(15-5A\\) Form\\s*\\n\\s*(.+)")[, 2]),
    signed = field(t, "Signed"), year = field(t, "Year"),
    first_name = field(t, "First Name"), middle_name = field(t, "Middle Name"), last_name = field(t, "Last Name"),
    business_name = field(t, "Business Name"), voter_district_name = field(t, "Voter Registration District"),
    address = field(t, "Permanent Mailing Address"), city = pc$city, state = pc$state, zip = pc$zip,
    phone = field(t, "Phone", 1), email = field(t, "E-Mail", 1), fax = field(t, "Fax", 1),
    legislative_address = field(t, "Legislative Mailing Address"), legislative_city = lc$city,
    legislative_state = lc$state, legislative_zip = lc$zip,
    total_reported = money(str_match(t, "Total Contributions Reported:\\s*(\\S+)")[, 2]))
}))
rep[, signed := str_remove(signed, "^Signed ")]
cat("reports:", nrow(rep), "\n"); print(rep[, .N, keyby = .(report_year, status)])
print(rep[, .N, keyby = form_status])

it <- rbindlist(lapply(names(j$pages), function(id) {
  r <- j$pages[[id]]$rows
  stopifnot(identical(unlist(r[[1]]), c("Date", "Candidate Name", "Type", "Details", "Amount")))
  r <- r[-1]; r <- Filter(function(x) length(x) == 5, r)
  rbindlist(lapply(r, function(x) as.data.table(setNames(as.list(na_blank(unlist(x))),
    c("date_raw", "candidate", "type", "details", "amount_raw"))))) [, report_id := id]
}))
it[, item := seq_len(.N), by = report_id]
it[, date := format(as.IDate(date_raw, format = "%m/%d/%Y"))]
it[, amount := money(amount_raw)]
stopifnot(sum(is.na(it$date)) == sum(is.na(it$date_raw)), !anyNA(it$amount))
cm <- str_match(it$candidate, "^(\\d{4}) - (.*?)(?: \\((.*)\\))?$")
it[, `:=`(candidate_election_year = cm[, 2], candidate_name = na_blank(cm[, 3]),
          election = na_blank(str_replace_all(cm[, 4], "\\s+,", ",")))]
cat("contributions:", nrow(it), " candidate cells not split:", sum(is.na(it$candidate_name)), "\n")

chk <- it[, .(n = .N, s = sum(amount)), by = report_id][rep, on = "report_id"]
chk[is.na(n), `:=`(n = 0L, s = 0)]
cat("reports where items != grid count:", chk[n != grid_count, .N], " sum != grid sum:", chk[abs(s - grid_sum) > 0.005, .N],
    " sum != total on page:", chk[abs(s - total_reported) > 0.005, .N], "\n")
print(chk[n != grid_count | abs(s - grid_sum) > 0.005, .(report_id, report_year, grid_lobbyist, grid_count, n, grid_sum, s)])

x <- merge(it, rep[, !c("grid_count", "grid_sum", "total_reported")], by = "report_id", sort = FALSE)
x[, submitted := format(as.IDate(submitted, format = "%m/%d/%Y"))]
x[, signed := format(as.IDate(signed, format = "%m/%d/%Y"))]
x[, year := as.integer(substr(date, 1, 4))]
x[, state_clean := normal_state(state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state)]
x[, zip_clean := normal_zip(zip, na_rep = TRUE)]
x[, address_clean := normal_address(address, abbs = usps_street, na_rep = TRUE)]
x[, city_clean := normal_city(city, abbs = usps_city, states = c("AK", "DC", "ALASKA"), na = invalid_city, na_rep = TRUE)]
x[, na_flag := is.na(last_name) | is.na(candidate_name) | is.na(date) | is.na(amount)]
x[, dupe_flag := duplicated(x, by = c("first_name", "last_name", "date_raw", "candidate", "type", "details", "amount_raw")) |
                 duplicated(x, by = c("first_name", "last_name", "date_raw", "candidate", "type", "details", "amount_raw"), fromLast = TRUE)]
cat("na_flag", sum(x$na_flag), " dupe_flag (same lobbyist, date, candidate, type, details, amount; any report)", sum(x$dupe_flag), "\n")

COLS <- c("report_id", "report_year", "submitted", "signed", "status", "item", "date", "year", "candidate",
  "candidate_election_year", "candidate_name", "election", "type", "details", "amount",
  "first_name", "middle_name", "last_name", "business_name", "voter_district_name", "address", "city", "state", "zip",
  "phone", "email", "fax", "legislative_address", "legislative_city", "legislative_state", "legislative_zip",
  "address_clean", "city_clean", "state_clean", "zip_clean", "na_flag", "dupe_flag")
setorder(x, date, report_id, item)
f <- path(out_dir, sprintf("ak_lobby_cand_contribs_%d-%d.csv", min(x$year, na.rm = TRUE), max(x$year, na.rm = TRUE)))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(contributions = .N, amount = sum(amount), lobbyists = uniqueN(paste(first_name, last_name)),
            candidates = uniqueN(candidate_name)), keyby = year])
print(x[, .N, keyby = type])
