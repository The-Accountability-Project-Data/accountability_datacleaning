# Missouri lobbyist registrations (TAP dataset 285), December 2026.
#   Rscript state/mo/lobby/code/mo_lob_reg_2019.R   (from the accountability_datacleaning root)
# Two files in the columns of the 2020 file (mo_lob_reg_1999-2018.csv), new columns at the end:
#  1. mo_lob_reg_1991-2018.csv: the 2020 file as it was, with the new columns empty.
#  2. mo_lob_reg_2019-2023.csv: Missouri Ethics Commission bulk export of its lobbyist filing system,
#     https://mec.mo.gov/WebDocs/Downloads/LFS_Records.zip, saved 2026-12-03 through a browser (the site's bot check
#     blocks scripts) to data/raw/mec2026/lfs/. Its files are dated 2023-11-03: registration years 2019-2023, the last
#     registration 2023-11-02. The commission publishes no dated registration data for 2024 on (its current
#     Lobbyist/Principal report lists only current registrations, with no dates; it is not used).
#     Files are windows-1252.
#     - One row per lobbyist x principal x registration year: each annual registration (LFS_Lob_RegistrationRenewal)
#       joined to the lobbyist's principal relationships (LFS_Lob_PrincipalRelationship) active in that year
#       (RelationshipFrom on or before Dec. 31 and RelationshipTo empty or on or after Jan. 1). A registration with
#       no active relationship is kept once, with no principal, and flagged (na_flag).
#     - Lobbyist, principal and registration-type tables keep dated versions (StartDate/EndDate); each row takes the
#       version in effect at the end of the registration year (else the earliest). Relationship rows replaced by a
#       later version (EndDate set) and registrations marked deleted (Date_Deleted) are dropped.
#     - year = Registration_Year (the registration period: a 2019 registration is often dated December 2018).
#     - Old columns: lob_id = MECID_L; f_name = first + middle name; l_name = last name + suffix; add_date/delete_date
#       = relationship from/to; exec/gen/jud_branch, elec_loc, state_emp = isExecutive, isLegislative, isJudicial,
#       isLocal, isStateEmp; rec_date = Date_Registration; term_date = Date_Terminated. ent_date, zip4 and all3 are
#       not in the new system.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
mo <- here("state", "mo", "lobby")
raw <- path(mo, "data", "raw", "mec2026", "lfs")
out_dir <- dir_create(path(mo, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v %in% c("", "NULL")] <- NA_character_; v }
rd <- function(f) {
  x <- fread(path(raw, f), colClasses = "character", encoding = "Latin-1", na.strings = NULL)
  for (j in names(x)) set(x, j = j, value = na_blank(enc2utf8(iconv(x[[j]], "windows-1252", "UTF-8"))))
  x
}
mdy <- function(v) as.IDate(v, format = "%m/%d/%Y")

OLD <- c("lob_id", "p_name", "p_address_full", "p_address2", "p_city", "p_state", "p_zip", "add_date", "delete_date",
         "f_name", "l_name", "address_full", "address2", "city", "state", "zip", "zip4", "exec_branch", "gen_branch",
         "jud_branch", "all3", "elec_loc", "state_emp", "rec_date", "ent_date", "term_date", "year", "na_flag",
         "p_address_full_norm", "address_full_norm", "zip5", "p_zip5", "p_state_norm", "state_norm", "city_clean",
         "p_city_clean")
NEW <- c("registration_year", "date_lob_began", "relationship_removed_date", "mecid_p", "company_name", "phone",
         "email", "p_phone", "p_contact", "p_industry", "dupe_flag")

# 1. The 2020 file, new columns empty
old <- fread(path(mo, "data", "prev", "mo_lob_reg_1999-2018.csv"), colClasses = "character", na.strings = NULL,
             encoding = "UTF-8")
stopifnot(identical(names(old), OLD), nrow(old) == 23961)
for (j in NEW) set(old, j = j, value = "")
f1 <- path(out_dir, sprintf("mo_lob_reg_%s-%s.csv", min(old$year), max(old$year)))
fwrite(old[, c(OLD, NEW), with = FALSE], f1)
cat("wrote", f1, nrow(old), "rows\n")

# 2. 2019-2023 from LFS_Records
ren <- rd("LFS_Lob_RegistrationRenewal.csv")
cat("registrations:", nrow(ren), " marked deleted (dropped):", sum(!is.na(ren$Date_Deleted)), "\n")
ren <- ren[is.na(Date_Deleted)]
ren[, `:=`(y = as.integer(Registration_Year), rec_date = mdy(Date_Registration), term_date = mdy(Date_Terminated),
           date_lob_began = mdy(Date_Lob_Began))]
ren[, `:=`(y0 = as.IDate(sprintf("%d-01-01", y)), y1 = as.IDate(sprintf("%d-12-31", y)))]
ren[, rid := .I]
print(ren[, .N, keyby = y])

# version of a dated table in effect at the end of each registration year (else the earliest)
as_of <- function(tab, id) {
  tab <- copy(tab)[, `:=`(s = mdy(StartDate), e = mdy(EndDate))]
  setorderv(tab, c(id, "s"))
  yrs <- unique(ren[, .(y, y1)])
  g <- tab[, CJ(k = unique(get(id)), y = yrs$y)]
  setnames(g, "k", id)
  g <- merge(g, yrs, by = "y")
  hit <- tab[g, on = c(id, "s<=y1"), mult = "last", nomatch = NA]
  hit[, y := g$y]
  first <- tab[, .SD[1], by = id]
  miss <- hit[is.na(ID), c(id, "y"), with = FALSE]
  fill <- merge(miss, first, by = id)
  out <- rbind(hit[!is.na(ID)], fill, fill = TRUE)
  out[, c("s", "e") := NULL]
  out
}
lob <- as_of(rd("LFS_Lobbyist.csv"), "MECID_L")
typ <- as_of(rd("LFS_Lob_RegistrationType.csv"), "MECID_L")
pri <- as_of(rd("LFS_Lob_Principal.csv"), "MECID_P")
ind <- rd("LFS_Rule_Industry.csv")[, .(IndustryID = ID, p_industry = IndustryName)]

rel <- rd("LFS_Lob_PrincipalRelationship.csv")
cat("relationship rows:", nrow(rel), " replaced by a later version (EndDate set, dropped):", sum(!is.na(rel$EndDate)), "\n")
rel <- rel[is.na(EndDate)]
rel[, `:=`(rf = mdy(RelationshipFrom), rt = mdy(RelationshipTo), removed = mdy(RemovedDate))]

r <- merge(ren[, .(rid, MECID_L, y, y0, y1, rec_date, term_date, date_lob_began)],
           rel[, .(MECID_L, MECID_P, rf, rt, removed)], by = "MECID_L", allow.cartesian = TRUE, all.x = TRUE)
r <- r[is.na(MECID_P) | (rf <= y1 & (is.na(rt) | rt >= y0))]
nop <- ren[!rid %in% r[!is.na(MECID_P), rid]]
r <- rbind(r[!is.na(MECID_P)], nop[, .(rid, MECID_L, y, y0, y1, rec_date, term_date, date_lob_began)], fill = TRUE)
cat("rows (lobbyist x principal x year):", sum(!is.na(r$MECID_P)), " registrations with no active principal:", nrow(nop), "\n")

r <- merge(r, lob[, .(MECID_L, y, FName, MName, LName, Suffix, CompanyName, Address1, Address2, City, State, Zip,
                      Phone1, Email)], by = c("MECID_L", "y"), all.x = TRUE)
r <- merge(r, typ[, .(MECID_L, y, isExecutive, isLegislative, isJudicial, isLocal, isStateEmp)],
           by = c("MECID_L", "y"), all.x = TRUE)
r <- merge(r, pri[, .(MECID_P, y, PName, PAddress1 = Address1, PAddress2 = Address2, PCity = City, PState = State,
                      PZip = Zip, PPhone1 = Phone1, PFName = FName, PLName = LName, IndustryID)],
           by = c("MECID_P", "y"), all.x = TRUE)
r <- merge(r, ind, by = "IndustryID", all.x = TRUE)

x <- r[, .(lob_id = MECID_L, p_name = PName, p_address_full = PAddress1, p_address2 = PAddress2, p_city = PCity,
           p_state = PState, p_zip = PZip, add_date = rf, delete_date = rt,
           f_name = na_blank(paste(fcoalesce(FName, ""), fcoalesce(MName, ""))),
           l_name = na_blank(paste(fcoalesce(LName, ""), fcoalesce(Suffix, ""))),
           address_full = Address1, address2 = Address2, city = City, state = State, zip = Zip, zip4 = NA_character_,
           exec_branch = isExecutive, gen_branch = isLegislative, jud_branch = isJudicial, all3 = NA_character_,
           elec_loc = isLocal, state_emp = isStateEmp, rec_date, ent_date = NA_character_, term_date,
           year = as.character(y), registration_year = as.character(y), date_lob_began,
           relationship_removed_date = removed, mecid_p = MECID_P, company_name = CompanyName, phone = Phone1,
           email = Email, p_phone = PPhone1, p_contact = na_blank(paste(fcoalesce(PFName, ""), fcoalesce(PLName, ""))),
           p_industry, rid)]

# Addresses as in the 2020 build: campfin normal_address / normal_zip / normal_state / normal_city, then a city swap
# against campfin's zipcodes where the normal city is an abbreviation of, or one letter from, the ZIP code's city.
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
x[, address_full_norm := normal_address(na_blank(paste(fcoalesce(address_full, ""), fcoalesce(address2, ""))),
                                        abbs = usps_street, na_rep = TRUE)]
x[, p_address_full_norm := normal_address(na_blank(paste(fcoalesce(p_address_full, ""), fcoalesce(p_address2, ""))),
                                          abbs = usps_street, na_rep = TRUE)]
x[, `:=`(zip5 = normal_zip(zip, na_rep = TRUE), p_zip5 = normal_zip(p_zip, na_rep = TRUE),
         state_norm = normal_state(state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state),
         p_state_norm = normal_state(p_state, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))]
x[, city_clean := city_swap(normal_city(city, abbs = usps_city, states = c("MO", "DC", "MISSOURI"), na = invalid_city,
                                        na_rep = TRUE), state_norm, zip5)]
x[, p_city_clean := city_swap(normal_city(p_city, abbs = usps_city, states = c("MO", "DC", "MISSOURI"),
                                          na = invalid_city, na_rep = TRUE), p_state_norm, p_zip5)]

d <- setdiff(c(OLD, NEW), c("na_flag", "dupe_flag"))
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
x[, na_flag := is.na(lob_id) | is.na(l_name) | is.na(p_name) | is.na(rec_date)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")
setorder(x, year, lob_id, p_name)
f2 <- path(out_dir, sprintf("mo_lob_reg_%s-%s.csv", min(x$year), max(x$year)))
fwrite(x[, c(OLD, NEW), with = FALSE], f2, na = "")
cat("wrote", f2, nrow(x), "rows,", length(c(OLD, NEW)), "columns\n")
print(x[, .(rows = .N, lobbyists = uniqueN(lob_id), principals = uniqueN(mecid_p, na.rm = TRUE),
            no_principal = sum(is.na(p_name))), keyby = year])
