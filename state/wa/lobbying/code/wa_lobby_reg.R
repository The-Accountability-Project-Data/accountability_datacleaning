# Washington lobbyist employment registrations 2007-2028 (TAP dataset 470), December 2026.
#   Rscript state/wa/lobbying/code/wa_lobby_reg.R > state/wa/lobbying/code/wa_lobby_reg.log 2>&1   (from the repo root)
# Source: Washington Public Disclosure Commission (PDC) on data.wa.gov, downloaded 2026-12-05 to data/raw/pdc_2026-12-05/:
#   Lobbyist Employment Registrations (xhn7-64im), 2016 on; Pre-2016 Lobbyist Employment Registrations (x2x6-7bd8);
#   Lobbyist Agent Employers (e7sd-jbuy), for firm addresses and agent names.
# One row per lobbyist (firm) x employer (client) x employment year, as published. year = employment_year.
# Pre-2016 ids are the old PDC codes ("NAZZP  4011"); new_filer_id / new_employer_id give the current ids.
# Firm address, phone and email from the agent table (latest year per filer id; pre-2016 rows by new_filer_id).
# firm_agents: the firm's agents registered for that year (agent table, 2016 on), joined with " ; ".
# employment_months: the months of employment_period (JSON in the source), e.g. "1-6" or "1,3,5".
source(here::here("state", "wa", "lobbying", "code", "wa_lobby_common.R"))

n <- read_pdc("wa_lobby_employment_2016on.csv", c("id", "report_number", "lobbyist_id", "lobbyist_name", "lobbyist_url",
  "employer_id", "employer_name", "employer_url", "employment_year", "contractor_id", "contractor_name", "contractor_url",
  "employment_url", "employment_period"))
o <- read_pdc("wa_lobby_employment_pre2016.csv", c("id", "lobbyist_id", "lobbyist_name", "employer_id", "employer_name",
  "employment_year", "contractor", "contractor_name", "new_filer_id", "new_employer_id"))
stopifnot(all(is.na(n$lobbyist_url)), all(is.na(n$employer_url)), all(is.na(n$contractor_url)),
          all(is.na(o$contractor)), all(is.na(o$contractor_name)))
cat("2016 on:", nrow(n), " pre-2016:", nrow(o), "\n")
print(n[, .N, keyby = employment_year]); print(o[, .N, keyby = employment_year])

months <- function(js) vapply(js, function(s) {
  if (is.na(s)) return(NA_character_)
  m <- sort(as.integer(fromJSON(s)$month)); if (!length(m)) return(NA_character_)
  if (all(diff(m) == 1)) { if (length(m) == 1) as.character(m) else paste0(m[1], "-", m[length(m)]) } else paste(m, collapse = ",")
}, "", USE.NAMES = FALSE)
n[, employment_months := months(employment_period)]
print(n[, .N, keyby = employment_months][order(-N)][1:10])

x <- rbind(
  n[, .(source_table = "xhn7-64im", id, report_number, lobbyist_id, lobbyist_id_new = lobbyist_id, lobbyist_name,
        employer_id, employer_id_new = employer_id, employer_name, employment_year, employment_months, contractor_id,
        contractor_name, employment_url)],
  o[, .(source_table = "x2x6-7bd8", id, report_number = NA_character_, lobbyist_id, lobbyist_id_new = new_filer_id,
        lobbyist_name, employer_id, employer_id_new = new_employer_id, employer_name, employment_year,
        employment_months = NA_character_, contractor_id = NA_character_, contractor_name = NA_character_,
        employment_url = NA_character_)])
x[, year := as.integer(employment_year)]
stopifnot(!anyNA(x$year))

fc <- firm_contacts()
x <- merge(x, fc$firms, by.x = "lobbyist_id_new", by.y = "filer_id", all.x = TRUE, sort = FALSE)
cat("rows with a firm address:", x[!is.na(lobbyist_address), .N], "of", nrow(x), "\n")
print(x[, .(rows = .N, with_address = sum(!is.na(lobbyist_address))), keyby = source_table])
ag <- unique(fc$agents[!is.na(agent_name), .(filer_id, employment_year, agent_name)])
ag <- ag[order(agent_name)][, .(firm_agents = paste(agent_name, collapse = " ; ")), by = .(filer_id, employment_year)]
x <- merge(x, ag, by.x = c("lobbyist_id", "employment_year"), by.y = c("filer_id", "employment_year"), all.x = TRUE, sort = FALSE)
cat("2016-on rows with firm_agents:", x[source_table == "xhn7-64im" & !is.na(firm_agents), .N], "\n")

x[, na_flag := is.na(lobbyist_name) | is.na(employer_name)]
SRC <- c("source_table", "lobbyist_id", "lobbyist_name", "employer_id", "employer_name", "employment_year",
         "employment_months", "contractor_id", "contractor_name")
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
cat("na_flag", sum(x$na_flag), " dupe_flag", sum(x$dupe_flag), "\n")
print(x[na_flag == TRUE, .N, by = .(source_table, year)])

COLS <- c("source_table", "id", "report_number", "year", "employment_year", "employment_months",
  "lobbyist_id", "lobbyist_id_new", "lobbyist_name", "employer_id", "employer_id_new", "employer_name",
  "contractor_id", "contractor_name", "firm_agents", "lobbyist_address", "lobbyist_street", "lobbyist_city",
  "lobbyist_state", "lobbyist_zip", "lobbyist_phone", "lobbyist_email",
  "address_clean", "city_clean", "state_clean", "zip_clean", "employment_url", "na_flag", "dupe_flag")
setorder(x, year, lobbyist_name, employer_name)
f <- path(out_dir, sprintf("wa_lobby_reg_%d-%d.csv", min(x$year), max(x$year)))
fwrite(x[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
print(x[, .(rows = .N, firms = uniqueN(lobbyist_id), employers = uniqueN(employer_id),
            subcontracts = sum(!is.na(contractor_name))), keyby = year])
