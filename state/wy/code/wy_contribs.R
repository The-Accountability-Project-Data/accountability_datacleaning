# Wyoming campaign contributions (TAP dataset 412), November 2026: every contribution in the WYCFIS public search,
# 2008 to November 2026. Columns keep the 2023 build's names. See wy_common.R.
#   Rscript state/wy/code/wy_contribs.R   (from the accountability_datacleaning root)
# The search shows each contributor as "NAME (CITY)", the city of the contributor's address; the name and that city
# are split into contributor_name and contributor_city, as in the 2023 build. Rows with no contributor name
# (un-itemized and anonymous totals) are dropped.
source(here::here("state", "wy", "code", "wy_common.R"))
out_dir <- dir_create(here("state", "wy", "contribs", "data", "clean"))
x <- read_raw("con")
src <- c("contributor_name", "recipient_name", "recipient_type", "contribution_type", "date", "filing_status",
         "amount", "city_state_zip")
stopifnot(setequal(setdiff(names(x), "raw_file"), src))
print(x[, .N, keyby = filing_status]); print(x[, .N, keyby = contribution_type])
x[, dupe_flag := duplicated(x, by = src) | duplicated(x, by = src, fromLast = TRUE)]
cat("no contributor name (dropped):", sum(is.na(x$contributor_name)), "\n")
print(x[is.na(contributor_name), .N, keyby = contribution_type])
x <- x[!is.na(contributor_name)]
m <- str_match(str_squish(x$contributor_name), "^(.*)\\s\\((.*)\\)$")
cat("names with (city):", sum(!is.na(m[, 1])), "of", nrow(x), "\n")
x[, contributor_city := na_blank(str_squish(m[, 3]))]
x[, contributor_name := fifelse(is.na(m[, 1]), contributor_name, str_squish(m[, 2]))]
x[, date := to_date(date)]; x[, amount := to_amount(amount)]
x[, na_flag := is.na(date) | is.na(amount) | is.na(contributor_name) | is.na(recipient_name)]
x[, year := year(date)]
clean_csz(x, "city_state_zip")
LAYOUT <- c("contributor_name", "contributor_city", "recipient_name", "recipient_type", "contribution_type", "date",
            "filing_status", "amount", "city_state_zip", "na_flag", "dupe_flag", "year", "city_clean", "state_clean",
            "zip_clean")
write_build(x, LAYOUT, "wy_contribs", out_dir, "date")
