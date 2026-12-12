# Ohio lobbyists 2009-2026 (TAP dataset 262), December 2026.
#   Rscript state/oh/lobbying/code/oh_lobby_reg.R   (from the accountability_datacleaning root)
# Source: Ohio Legislative Inspector General (OLIG/JLEC), saved 2026-12-03 by
# datacleaning_agents/datasets/262-oh-lobbying/download_olig.py to data/raw/:
#  - ActiveAgentDetails<year>.csv: Excel_ActiveAgentDetails.aspx?y=<year>, every agent (lobbyist) active in the year,
#    one row per agent x employer x engagement type (Legislative / Executive / Retirement).
#  - ActiveEmployerSummary<year>.csv: Excel_ActiveEmployerSummary.aspx?d=6/30/<year>, employers active on June 30.
# One output row per agent-file row. year = the file's year.
# The source's "Agent L Name" column holds the first name and "Agent F Name" the last name; they are kept as published
# (agent_l_name, agent_f_name).
# Employer address: from the same year's June 30 employer list, by employer name; an employer not on that list takes
# its address from the nearest year's list (the later one on a tie). An employer name listed twice on a date keeps the
# first.
# Addresses as in the campaign finance builds: campfin normal_address / normal_zip / normal_state / normal_city, then a
# city swap against campfin's zipcodes where the normal city is an abbreviation of, or one letter from, the ZIP code's
# city.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
oh <- here("state", "oh", "lobbying")
raw_dir <- path(oh, "data", "raw")
out_dir <- dir_create(path(oh, "data", "clean"))
YEARS <- 2009:2026
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
# Every field is quoted and each line ends '",'. Quotes inside a field are not escaped (nicknames: William "Lion Man"),
# so a line is split on '","' rather than parsed as CSV. The employer files' last field ("Retirement") sometimes holds
# an HTML fragment ('<td>YES"'); only the first nine employer fields are used.
rd <- function(f, n) {
  l <- readLines(f, encoding = "UTF-8", warn = FALSE)
  l <- l[l != ""]
  p <- str_split_fixed(str_remove(str_remove(l, '^"'), '",$'), fixed('","'), n)
  x <- as.data.table(p[-1, , drop = FALSE])
  setnames(x, make.unique(p[1, ]))
  for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))
  x
}

a <- rbindlist(lapply(YEARS, function(y) rd(path(raw_dir, sprintf("ActiveAgentDetails%d.csv", y)), 10)[, year := as.character(y)]))
setnames(a, c("Agent L Name", "Agent F Name", "Address 1", "Address 2", "City", "State", "Zipcode", "Phone",
              "Employer Name", "Engagement Type"),
         c("agent_l_name", "agent_f_name", "address_1", "address_2", "city_raw", "state", "zipcode", "phone",
           "employer_name", "engagement_type"))
a[, rid := .I]
cat("agent rows:", nrow(a), "\n"); print(a[, .N, keyby = year])

e <- rbindlist(lapply(YEARS, function(y) rd(path(raw_dir, sprintf("ActiveEmployerSummary%d.csv", y)), 12)[, ey := y]))
e[, k := str_to_upper(`Employer Name`)]
e <- unique(e, by = c("k", "ey"))
e <- e[, .(k, ey, emp_address_1 = `Address 1`, emp_address_2 = `Address 2`, emp_city_raw = City, emp_state = State,
           emp_zipcode = Zipcode, emp_phone = Phone)]
cat("employer rows (name x year):", nrow(e), "\n")

a[, `:=`(k = str_to_upper(employer_name), y = as.integer(year))]
m <- merge(a[, .(rid, k, y)], e, by = "k", allow.cartesian = TRUE)
m[, `:=`(dist = abs(ey - y), later = ey > y)]
setorder(m, rid, dist, -later)
m <- m[, .SD[1], by = rid]
cat("rows with an employer address: same year", sum(m$dist == 0), " nearest other year", sum(m$dist > 0),
    " none", nrow(a) - nrow(m), "\n")
a <- merge(a, m[, !c("k", "y", "ey", "dist", "later")], by = "rid", all.x = TRUE)

zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
addr <- function(a1, a2) normal_address(na_blank(paste(fcoalesce(a1, ""), fcoalesce(a2, ""))), abbs = usps_street, na_rep = TRUE)
a[, address_clean := addr(address_1, address_2)]
a[, emp_address_clean := addr(emp_address_1, emp_address_2)]
a[, `:=`(zipcode_clean = normal_zip(zipcode, na_rep = TRUE), emp_zipcode_clean = normal_zip(emp_zipcode, na_rep = TRUE),
         state_clean = normal_state(state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state),
         emp_state_clean = normal_state(emp_state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))]
nc <- function(v) normal_city(v, abbs = usps_city, states = c("OH", "DC", "OHIO"), na = invalid_city, na_rep = TRUE)
a[, city_clean := city_swap(nc(city_raw), state_clean, zipcode_clean)]
a[, emp_city_clean := city_swap(nc(emp_city_raw), emp_state_clean, emp_zipcode_clean)]
a[, `:=`(phone_clean = normal_phone(phone), emp_phone_clean = normal_phone(emp_phone))]

COLS <- c("agent_l_name", "agent_f_name", "address_1", "address_2", "city_raw", "state", "zipcode", "phone",
          "employer_name", "engagement_type", "year", "emp_address_clean", "emp_city_raw", "emp_state", "emp_zipcode",
          "emp_phone", "na_flag", "dupe_flag", "address_clean", "zipcode_clean", "emp_zipcode_clean", "state_clean",
          "emp_state_clean", "city_clean", "emp_city_clean", "phone_clean", "emp_phone_clean")
src <- c("agent_l_name", "agent_f_name", "address_1", "address_2", "city_raw", "state", "zipcode", "phone",
         "employer_name", "engagement_type", "year")
a[, na_flag := is.na(agent_l_name) | is.na(employer_name) | is.na(zipcode)]
a[, dupe_flag := duplicated(a, by = src) | duplicated(a, by = src, fromLast = TRUE)]
cat("na_flag", sum(a$na_flag), " dupe_flag", sum(a$dupe_flag), "\n")
setorder(a, rid)
f <- path(out_dir, sprintf("oh_lobby_reg_%d-%d.csv", min(YEARS), max(YEARS)))
fwrite(a[, COLS, with = FALSE], f, na = "")
cat("wrote", f, nrow(a), "rows,", length(COLS), "columns\n")
print(a[, .(rows = .N, agents = uniqueN(paste(agent_l_name, agent_f_name)), employers = uniqueN(employer_name),
            no_emp_address = sum(is.na(emp_address_clean) & is.na(emp_city_clean))), keyby = year])
