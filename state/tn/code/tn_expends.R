# Tennessee campaign expenditures (TAP dataset 428), December 2026: every row of the expenditures search for report
# years 2021-2026, without the rows already in the dataset's first file (tn_expends_2004-20210930.csv, which held
# report year 2021 through June 2021). Replaces the second file, tn_expends_2022-20230714.csv. Columns keep the
# earlier build's names and order. See tn_common.R.
#   Rscript state/tn/code/tn_expends.R   (from the accountability_datacleaning root)
source(here::here("state", "tn", "code", "tn_common.R"))
out_dir <- dir_create(here("state", "tn", "expends", "data", "clean"))
src <- c("Type", "Adj", "Amount", "Date", "Election Year", "Report Name", "Candidate/PAC Name", "Vendor Name",
         "Vendor Address", "Purpose", "Candidate For", "S/O")
x <- read_raw("exp", src)
pub <- snake(src)
stopifnot(identical(pub[7], "candidate_pac_name"), identical(pub[12], "s_o"))
x[, date := to_date(date)]
x[, amount := to_amount(amount)]
x[, election_year := as.integer(election_year)]
print(x[, .N, keyby = .(type, adj)])

# report year 2021 was partly in the first file
old <- fread(here("state", "tn", "data", "previous", "tn_expends_2004-20210930.csv"), colClasses = "character",
             encoding = "UTF-8", select = pub)
old[, date := as.IDate(date, format = "%Y-%m-%d")]
x <- rbind(drop_published(x[report_year == 2021], old, pub), x[report_year != 2021])
rm(old)

x[, dupe_flag := duplicated(x, by = pub) | duplicated(x, by = pub, fromLast = TRUE)]
x[, na_flag := is.na(date) | is.na(amount) | is.na(candidate_pac_name) | is.na(vendor_name)]
x[, year := year(date)]
clean_address(x, "vendor_address")
LAYOUT <- c(pub, "addr_clean", "city_clean", "state_clean", "zip_clean", "na_flag", "dupe_flag", "year")
write_build(x, LAYOUT, "tn_expends", out_dir)
