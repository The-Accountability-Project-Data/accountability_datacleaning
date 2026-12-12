# Alaska lobbyists 2010-2027 (TAP dataset 252), December 2026.
#   Rscript state/ak/lobby/code/ak_lobby_reg.R > state/ak/lobby/code/ak_lobby_reg.log 2>&1   (from the repo root)
# Source: Alaska Public Offices Commission (APOC), Lobbyist Registration Filings
# (https://aws.state.ak.us/ApocReports/Lobbying/LORForms.aspx), Report Year "Any", Status "Complete, Not Amended",
# Export All Pages .CSV, saved 2026-12-04 in a browser: data/raw/apoc_2026-12-04/Lobbyist_Registration_Forms_12-04-2026.CSV
# (8,143 rows, the count the search showed). "Complete, Not Amended" leaves out registrations replaced by an amendment.
# One output row per registration (lobbyist x employer x report year). `Result` is the export's row number.
# Output columns: those of the previous file (csv/ak_lobby_reg.csv), in order, then date_qualified_as_lobbyist and
# dupe_flag. True/False -> TRUE/FALSE and dates -> YYYY-MM-DD, as in the previous file.
# Addresses as in the campaign finance builds: campfin normal_address / normal_zip / normal_state / normal_city, then a
# city swap against campfin's zipcodes where the normal city is an abbreviation of, or one letter from, the ZIP code's
# city.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
ak <- here("state", "ak", "lobby")
raw <- path(ak, "data", "raw", "apoc_2026-12-04", "Lobbyist_Registration_Forms_12-04-2026.CSV")
out_dir <- dir_create(path(ak, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

HEAD <- c("Result", "Report Year", "Submitted", "Status", "Amending", "First Name", "Last Name", "Middle Name", "Address",
  "City", "StateRegion", "Zip", "Country", "Email", "Phone", "Fax", "Legislative Address", "Legislative City",
  "Legislative StateRegion", "Legislative Zip", "Legislative Country", "Legislative Email", "Legislative Phone",
  "Legislative Fax", "Business Name", "Voter District Name", "Employer Name", "Employer Contact First Name",
  "Employer Contact Last Name", "Employer Contact Middle Name", "Employer Contact Address", "Employer Contact City",
  "Employer Contact StateRegion", "Employer Contact Zip", "Employer Contact Country", "Employer Contact Email",
  "Employer Contact Phone", "Employer Contact Fax", "Other Services Performed", "Other Services Performed Description",
  "Administrative Lobbying", "Legislative Lobbying", "Start Date", "Compensation Name", "Compensation Amount",
  "Reimbursement Of Expenses", "Other Compensation", "Other Compensation Description", "Lobbying Interests Description",
  "Not Qualified As Lobbyist", "Date Qualified As Lobbyist")
x <- fread(raw, colClasses = "character", encoding = "UTF-8", na.strings = NULL)
stopifnot(identical(names(x), HEAD))
for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))
stopifnot(!anyNA(x$Result), !anyDuplicated(x$Result), nrow(x) == 8143L)
cat("rows:", nrow(x), "\n")
setnames(x, snakecase::to_snake_case(names(x)))
setnames(x, "city", "city_raw")
SRC <- setdiff(names(x), "result")   # published columns, for dupe_flag
print(x[, .N, keyby = status]); print(x[, .N, keyby = .(amendment = !is.na(amending))])

dt <- function(v) { d <- as.IDate(v, format = "%m/%d/%Y"); stopifnot(sum(is.na(d)) == sum(is.na(v))); format(d) }
for (j in c("submitted", "start_date", "date_qualified_as_lobbyist")) set(x, j = j, value = dt(x[[j]]))
tf <- c("other_services_performed", "administrative_lobbying", "legislative_lobbying", "reimbursement_of_expenses",
        "other_compensation", "not_qualified_as_lobbyist")
for (j in tf) { stopifnot(all(x[[j]] %in% c("True", "False", NA))); set(x, j = j, value = toupper(x[[j]])) }
x[, compensation_amount := as.character(as.numeric(compensation_amount))]
x[, start_year := as.integer(substr(start_date, 1, 4))]
print(x[, .N, keyby = .(report_year)]); print(x[, .N, keyby = .(start_year)])

zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
nc <- function(v) normal_city(v, abbs = usps_city, states = c("AK", "DC", "ALASKA"), na = invalid_city, na_rep = TRUE)
na_addr <- function(v) normal_address(v, abbs = usps_street, na_rep = TRUE)
for (p in c("", "legislative_", "employer_contact_")) {
  set(x, j = paste0(p, "address_norm"), value = na_addr(x[[paste0(p, "address")]]))
  set(x, j = paste0(p, "zip_norm"), value = normal_zip(x[[paste0(p, "zip")]], na_rep = TRUE))
  set(x, j = paste0(p, "state_region_norm"),
      value = normal_state(x[[paste0(p, "state_region")]], abbreviate = TRUE, na_rep = TRUE, valid = NULL))
}
x[, state_region_norm := str_replace(state_region_norm, "^ALBERTA$", "AB")]
x[, city_swap := city_swap(nc(city_raw), state_region_norm, zip_norm)]
x[, employer_contact_city_swap := city_swap(nc(employer_contact_city), employer_contact_state_region_norm,
                                            employer_contact_zip_norm)]
for (v in c("zip_norm", "employer_contact_zip_norm", "state_region_norm", "employer_contact_state_region_norm"))
  cat(v, "valid:", round(mean(x[[v]] %in% c(valid_zip, valid_state), na.rm = TRUE), 4), "\n")
cat("city_swap valid:", round(mean(x$city_swap %in% c(valid_city, extra_city), na.rm = TRUE), 4),
    " employer_contact_city_swap valid:",
    round(mean(x$employer_contact_city_swap %in% c(valid_city, extra_city), na.rm = TRUE), 4), "\n")

x[, na_flag := is.na(last_name) | is.na(address) | is.na(employer_contact_last_name) | is.na(start_date)]
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
cat("na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")

COLS <- c("result", "report_year", "submitted", "status", "amending", "first_name", "last_name", "middle_name",
  "address", "city_raw", "state_region", "zip", "country", "email", "phone", "fax", "legislative_address",
  "legislative_city", "legislative_state_region", "legislative_zip", "legislative_country", "legislative_email",
  "legislative_phone", "legislative_fax", "business_name", "voter_district_name", "employer_name",
  "employer_contact_first_name", "employer_contact_last_name", "employer_contact_middle_name",
  "employer_contact_address", "employer_contact_city", "employer_contact_state_region", "employer_contact_zip",
  "employer_contact_country", "employer_contact_email", "employer_contact_phone", "employer_contact_fax",
  "other_services_performed", "other_services_performed_description", "administrative_lobbying",
  "legislative_lobbying", "start_date", "compensation_name", "compensation_amount", "reimbursement_of_expenses",
  "other_compensation", "other_compensation_description", "lobbying_interests_description",
  "not_qualified_as_lobbyist", "na_flag", "start_year", "address_norm", "legislative_address_norm",
  "employer_contact_address_norm", "zip_norm", "legislative_zip_norm", "employer_contact_zip_norm",
  "state_region_norm", "legislative_state_region_norm", "employer_contact_state_region_norm", "city_swap",
  "employer_contact_city_swap",
  "date_qualified_as_lobbyist", "dupe_flag")
stopifnot(all(COLS %in% names(x)))
x[, rid := as.integer(result)]
setorder(x, rid)
f <- path(out_dir, sprintf("ak_lobby_reg_%d-%d.csv", min(as.integer(x$report_year)), max(as.integer(x$report_year))))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(rows = .N, lobbyists = uniqueN(paste(first_name, last_name)), employers = uniqueN(employer_name),
            comp = sum(as.numeric(compensation_amount), na.rm = TRUE)), keyby = report_year])
