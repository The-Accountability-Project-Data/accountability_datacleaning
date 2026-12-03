# Tennessee campaign contributions (TAP dataset 395), December 2026: every row of the contributions search for report
# years 2021-2026, without the rows already in the dataset's first file (tn_contribs_2002-20210824.csv, downloaded
# 2021-08-24, which held report year 2021 through June 2021), and without contributions with no contributor name.
# Replaces the second file, tn_contribs_20210825-20230917.csv. Columns keep the earlier build's names and order.
# See tn_common.R.
#   Rscript state/tn/code/tn_contribs.R   (from the accountability_datacleaning root)
source(here::here("state", "tn", "code", "tn_common.R"))
out_dir <- dir_create(here("state", "tn", "contribs", "data", "clean"))
src <- c("Type", "Adj", "Amount", "Date", "Election Year", "Report Name", "Recipient Name", "Contributor Name",
         "Contributor Address", "Contributor Occupation", "Contributor Employer", "Description")
x <- read_raw("con", src)
pub <- snake(src)
x[, date := to_date(date)]
x[, amount := to_amount(amount)]
x[, election_year := as.integer(election_year)]
print(x[, .N, keyby = .(type, adj)])

# report year 2021 was partly in the first file
old <- fread(here("state", "tn", "data", "previous", "tn_contribs_2002-20210824.csv"), colClasses = "character",
             encoding = "UTF-8", select = pub)
old[, date := as.IDate(date, format = "%Y-%m-%d")]
x <- rbind(drop_published(x[report_year == 2021], old, pub), x[report_year != 2021])
rm(old)

x[, noname := no_name(contributor_name)]
cat("no contributor name, left out:", sum(x$noname), "\n")
print(x[noname == TRUE, .N, by = contributor_name][order(-N)], nrows = 100)
x <- x[noname == FALSE][, noname := NULL]

x[, dupe_flag := duplicated(x, by = pub) | duplicated(x, by = pub, fromLast = TRUE)]
x[, na_flag := is.na(date) | is.na(amount) | is.na(contributor_name) | is.na(recipient_name)]
x[, year := year(date)]
clean_address(x, "contributor_address")
LAYOUT <- c(pub, "addr_clean", "city_clean", "state_clean", "zip_clean", "na_flag", "dupe_flag", "year")
write_build(x, LAYOUT, "tn_contribs", out_dir)
