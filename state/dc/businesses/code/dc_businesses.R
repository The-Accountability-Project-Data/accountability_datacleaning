# DC certificates of occupancy ("DC Businesses") -- rebuild from Open Data DC, December 2026
# (replaces dc_business_clean.csv, May 2023). From the repo root:
#   Rscript state/dc/businesses/code/dc_businesses.R > state/dc/businesses/code/dc_businesses.log 2>&1
# Input: state/dc/businesses/data/raw/Certificate_of_Occupancy.csv, the CSV download of the Certificate of
#   Occupancy layer (https://opendata.dc.gov/datasets/DCGIS::certificate-of-occupancy, item
#   fbc9363a728d4c008eeb98f9ac62a35a, layer 46 of Business_Licensing_and_Grants_WebMercator).
# Output: state/dc/businesses/data/clean/dc_businesses_2001-2026.csv, UTF-8.
#
# - Every column read as text; values as published (issue_date keeps its "YYYY/MM/DD hh:mm:ss+00" form).
# - X and Y (Web Mercator) dropped; the layer's own x_coordinate, y_coordinate, latitude and longitude are kept.
# - Layout: the May 2023 file's columns in its order, then the 10 columns the layer has added since, then dupe_flag,
#   then owner_street, owner_city, owner_state, owner_zip, granted_to_clean.
# - granted_to_clean: permission_granted_to with each ";" between names written as " ; ".
# - na_flag: issue_date, property_owner or address missing. dupe_flag: every copy of a row identical in all columns
#   but objectid. issue_year = the year of issue_date.
# - address_sep: address without a trailing ZIP and a trailing ", WASHINGTON, DC" (or ", WASH, DC", ", DC");
#   city_sep "WASHINGTON", state_sep "DC"; zip_norm the first five digits of a ZIP at the end of address.
# - owner_address split: "[<street>, ]<city>, <ST> [ZIP]" -> owner_street (everything before the city, as published),
#   owner_city, owner_state, owner_zip (first five digits); a bare "<ST> [ZIP]" gives only state and ZIP. The state
#   must be a USPS abbreviation; anything else leaves the four columns blank.
suppressMessages({library(here); library(data.table); library(stringr)})
here::i_am("state/dc/businesses/code/dc_businesses.R")

raw_csv <- here("state", "dc", "businesses", "data", "raw", "Certificate_of_Occupancy.csv")
out_dir <- here("state", "dc", "businesses", "data", "clean")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

x <- fread(raw_csv, colClasses = "character", encoding = "UTF-8", na.strings = "")
cat("read", nrow(x), "rows,", ncol(x), "columns\n")
setnames(x, tolower(names(x)))
x[, c("x", "y") := NULL]

OLD <- c("permit_number", "issue_date", "address", "ward", "description_of_occupancy", "permission_granted_to",
         "trading_as", "floors_occupied", "occupancy_load", "property_owner", "owner_address", "b_z_a_number",
         "approved_building_code_use", "approved_zoning_use", "application_comments", "expiration_date", "mar_id",
         "x_coordinate", "y_coordinate", "latitude", "longitude", "dcs_last_mod_dttm", "objectid")
DERIVED <- c("na_flag", "issue_year", "address_sep", "city_sep", "state_sep", "zip_norm")
stopifnot(all(OLD %in% names(x)))
NEW <- setdiff(names(x), OLD)
cat("columns new since 2023:", paste(NEW, collapse = ", "), "\n")

blank <- function(v) is.na(v) | str_trim(v) == ""
x[, na_flag := blank(issue_date) | blank(property_owner) | blank(address)]
src <- setdiff(names(x), c("objectid", "na_flag"))
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
x[, issue_year := str_extract(issue_date, "^\\d{4}")]

zip_re <- "\\s*\\b(\\d{5})(?:-?\\d{4})?$"
x[, zip_norm := str_match(address, zip_re)[, 2]]
x[, address_sep := address |>
      str_remove(zip_re) |>
      str_remove("(,\\s*(WASHINGTON|WASH\\.?))?,\\s*D\\.?C\\.?$") |>
      str_remove("(?<=\\d)-$") |>
      str_trim()]
x[, `:=`(city_sep = "WASHINGTON", state_sep = "DC")]

USPS <- c(state.abb, "DC", "PR", "VI", "GU", "AS", "MP", "AE", "AP", "AA")
full_re <- "^(?:(.*?),\\s*)?([A-Z][A-Z .'-]*?)\\s*,?\\s+([A-Z]{2})\\.?(?:,?\\s+(\\d{5})(?:-?\\d{4})?-?)?$"
bare_re <- "^([A-Z]{2})\\.?(?:,?\\s+(\\d{5})(?:-?\\d{4})?-?)?$"
oa <- str_squish(toupper(x$owner_address))
m <- str_match(oa, full_re)
m[!is.na(m[, 4]) & !(m[, 4] %in% USPS), ] <- NA
bm <- str_match(oa, bare_re)
bm[!is.na(bm[, 2]) & !(bm[, 2] %in% USPS), ] <- NA
x[, owner_street := str_trim(str_remove(m[, 2], ",$"))]
x[, owner_city := m[, 3]]
x[, owner_state := fcoalesce(m[, 4], bm[, 2])]
x[, owner_zip := fcoalesce(m[, 5], bm[, 3])]
cat("owner_address present", sum(!blank(x$owner_address)), "| split with street and city", sum(!is.na(x$owner_city)),
    "| state only (bare)", sum(is.na(x$owner_city) & !is.na(x$owner_state)), "| not split",
    sum(!blank(x$owner_address) & is.na(x$owner_state)), "| owner_zip", sum(!is.na(x$owner_zip)), "\n")
print(head(sort(table(x$owner_state), decreasing = TRUE), 10))

x[, granted_to_clean := str_trim(str_replace_all(permission_granted_to, "\\s*;\\s*", " ; "))]
cat("permission_granted_to with ';':", sum(str_detect(x$permission_granted_to, ";"), na.rm = TRUE), "\n")
for (v in c("property_owner", "trading_as")) cat(v, "with ';':", sum(str_detect(x[[v]], ";"), na.rm = TRUE), "\n")

setcolorder(x, c(OLD, DERIVED, NEW, "dupe_flag", "owner_street", "owner_city", "owner_state", "owner_zip",
                 "granted_to_clean"))
x[, `:=`(na_flag = toupper(na_flag), dupe_flag = toupper(dupe_flag))]

cat("rows", nrow(x), "columns", ncol(x), "\n")
cat("issue_date range", min(x$issue_date), "to", max(x$issue_date), "\n")
cat("na_flag", sum(x$na_flag == "TRUE"), "(no property_owner", sum(blank(x$property_owner)), ")\n")
cat("dupe_flag", sum(x$dupe_flag == "TRUE"), "\n")
cat("zip_norm present", sum(!is.na(x$zip_norm)), "\n")
cat("address_sep still ending in DC:", sum(str_detect(x$address_sep, ",\\s*DC$")), "\n")
print(x[, .N, by = issue_year][order(issue_year)])

out_csv <- file.path(out_dir, "dc_businesses_2001-2026.csv")
fwrite(x, out_csv, na = "")
cat("wrote", out_csv, file.size(out_csv), "bytes\n")
