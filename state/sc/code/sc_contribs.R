# South Carolina campaign contributions (TAP dataset 434), November 2026: every candidate contribution in the State
# Ethics Commission's public search, 2000-2026, one row per contribution ID. Columns keep the earlier build's names.
# See sc_common.R.
#   Rscript state/sc/code/sc_contribs.R   (from the accountability_datacleaning root)
source(here::here("state", "sc", "code", "sc_common.R"))
out_dir <- dir_create(here("state", "sc", "contribs", "data", "clean"))
x <- read_raw("con", "contributionId")
setnames(x, c("contributionId", "officeRunId", "candidateId", "date", "amount", "candidateName", "officeName",
              "electionDate", "contributorName", "contributorOccupation", "group", "contributorAddress", "description"),
         c("contribution_id", "office_run_id", "candidate_id", "date", "amount", "candidate_name", "office_name",
           "election_date", "contributor_name", "contributor_occupation", "group", "contributor_address", "description"))
src <- c("contribution_id", "office_run_id", "candidate_id", "date", "amount", "candidate_name", "office_name",
         "election_date", "contributor_name", "contributor_occupation", "group", "contributor_address", "description")
stopifnot(setequal(names(x), src))
x[, date := to_date(date)]; x[, election_date := to_date(election_date)]
x[, amount := round(as.numeric(amount), 2)]
# duplicates: the same in every column but the ID
x[, dupe_flag := duplicated(x, by = setdiff(src, "contribution_id")) |
    duplicated(x, by = setdiff(src, "contribution_id"), fromLast = TRUE)]
clean_party(x, "contributor_address", "contributor")
x[, na_flag := is.na(date) | is.na(amount) | is.na(contributor_name) | is.na(candidate_name)]
x[, year := year(date)]
print(x[, .N, keyby = group])
LAYOUT <- c(src, "contributor_street", "contributor_city", "contributor_state", "contributor_zip",
            "na_flag", "dupe_flag", "year", "address_clean", "city_clean", "state_clean", "zip_clean")
write_build(x, LAYOUT, "sc_contribs", out_dir, "date")
