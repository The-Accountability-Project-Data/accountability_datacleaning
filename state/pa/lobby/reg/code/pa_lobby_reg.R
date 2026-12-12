# Pennsylvania lobbyists 2007-2026 (TAP dataset 265), December 2026.
#   Rscript state/pa/lobby/reg/code/pa_lobby_reg.R   (from the accountability_datacleaning root)
# Source: Pennsylvania Department of State lobbying disclosure, https://www.palobbyingservices.pa.gov/Public/wfSearch.aspx,
# Quick Search > Registration Period > "Export All", one export per registration period 2007-2008 to 2025-2026, saved
# 2026-12-03 through a browser to data/raw/export_2026-12-03/p<period id>/ (zip with one CSV, 62 columns).
# - Each row is a registrant (lobbyist, principal or firm) and one affiliation, with the affiliation's start and end
#   dates. A registration appears in one period's export only (the period it ended in, or the open period if active)
#   and lists its whole affiliation history. The ten exports are stacked; only Lobbyist registrants are kept.
# - Reading: the files are UTF-8 with a few bytes from an old DOS code page (0xA4 = n with tilde, 0xA3 = u with acute,
#   0xFF = non-breaking space), repaired where they are not valid UTF-8. One address is exported unescaped
#   ("1776 "I" Street, NW"); its inner quotes are doubled before parsing.
# - Column names as in the 2023 build (lob_ = the lobbyist, pri_ = the affiliation). Affirmation columns and
#   IsRepresentThirdParty are dropped, as in 2023; Acronym, BusinessType, BusinessDescription and CalendarYear too.
# - year: pri_start_year = the year of the affiliation's start date (AffiliatedStartDate). sub_year (the year the
#   registration was first submitted, the 2023 build's year) is kept.
# Addresses as in the campaign finance builds: campfin normal_address / normal_zip / normal_city, then a city swap
# against campfin's zipcodes.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here) })
pa <- here("state", "pa", "lobby", "reg")
raw <- path(pa, "data", "raw", "export_2026-12-03")
out_dir <- dir_create(path(pa, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
mdy <- function(v) as.IDate(v, format = "%m/%d/%Y")

read_period <- function(p) {
  f <- dir_ls(path(raw, sprintf("p%d", p)), glob = "*.csv")
  stopifnot(length(f) == 1)
  l <- readLines(f, encoding = "UTF-8", warn = FALSE)
  bad <- !validUTF8(l)
  if (any(bad)) {
    x <- iconv(l[bad], "UTF-8", "UTF-8", sub = "byte")
    x <- str_replace_all(x, c("<a4>" = "ñ", "<a3>" = "ú", "<ff>" = " "))
    stopifnot(!str_detect(x, "<[0-9a-f]{2}>"))
    l[bad] <- x
  }
  l <- str_replace_all(l, '"1776 "I" (Street|STREET), NW"', '"1776 ""I"" \\1, NW"')
  x <- fread(text = l, colClasses = "character", na.strings = NULL, encoding = "UTF-8")
  stopifnot(ncol(x) == 62)
  cat(sprintf("p%d: %d rows (%d repaired lines)\n", p, nrow(x), sum(bad)))
  x
}
x <- rbindlist(lapply(1:10, read_period))
cat("all registrant rows:", nrow(x), "\n"); print(x[, .N, keyby = .(RegistrationPeriod, RegistrationType)][RegistrationType == "Lobbyist"])
x <- x[RegistrationType == "Lobbyist"]
for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))

ren <- c(RegistrationNumber = "lob_id", RegistrationName = "lob", RegistrationType = "lob_type",
         RegistrationStatus = "lob_status", RegistrationPeriod = "lob_period", Phone = "lob_phone", PhoneExt = "lob_phone_ext",
         Fax = "lob_fax", Email = "lob_email", Line1 = "lob_line1", Line2 = "lob_line2", City = "lob_city",
         State = "lob_state", PostalCode = "lob_zip", IsRelatedToPrincipal = "is_rel_to_pri", IsRelatedToFirm = "is_rel_to_firm",
         IsRelatedToLobbyist = "is_rel_to_lob", IsRelatedToPAC = "is_rel_to_pac", IsOfficerCandidatePAC = "is_officer_cand_pac",
         IsLicensedAttorney = "is_licensed_attorney", IsLicensedInPA = "is_licensed_in_pa", IsAssociation = "is_association",
         DuePayingMembers = "due_paying_members", IsLobbyingFirm = "is_lob_firm", IsLawFirm = "is_law_firm",
         IsOtherFirm = "is_other_firm", LastUpdatedDate = "last_updated_date", SubmittedDate = "sub_date",
         RenewalDate = "renewal_date", LobbyingCommencedDate = "lob_commenced_date", ExpirationDate = "expire_date",
         TerminatedDate = "term_date", AffiliationRegistrationType = "pri_reg_type", AffiliationRegistrationNum = "pri_reg_id",
         AffiliationRegistrationName = "pri_reg", AffiliationAcronym = "pri_acronym", AffiliationPhone = "pri_phone",
         AffiliationPhoneExtn = "pri_phone_extn", AffiliationFax = "pri_fax", IsNeverAffiliated = "is_never_pri",
         AffiliatedStartDate = "pri_start_date", AffiliatedEndDate = "pri_end_date", AffiliationLine1 = "pri_line1",
         AffiliationLine2 = "pri_line2", AffiliationCity = "pri_city", AffiliationState = "pri_state",
         AffiliationPostalCode = "pri_zip")
setnames(x, names(ren), unname(ren))
# logicals as in the 2023 file (TRUE/FALSE)
for (j in grep("^is_", names(x), value = TRUE)) set(x, j = j, value = fifelse(x[[j]] %in% c("1", "True", "TRUE", "true"), "TRUE",
                                                                           fifelse(x[[j]] %in% c("0", "False", "FALSE", "false"), "FALSE", x[[j]])))
for (j in c("last_updated_date", "sub_date", "renewal_date", "lob_commenced_date", "expire_date", "term_date",
            "pri_start_date", "pri_end_date")) set(x, j = j, value = as.character(mdy(x[[j]])))
x[, sub_year := as.character(year(as.IDate(sub_date)))]
x[, pri_start_year := as.character(year(as.IDate(pri_start_date)))]

x[, lob_addr := na_blank(paste(fcoalesce(lob_line1, ""), fcoalesce(lob_line2, "")))]
x[, pri_addr := na_blank(paste(fcoalesce(pri_line1, ""), fcoalesce(pri_line2, "")))]
ph <- function(a, b) normal_phone(na_blank(paste(fcoalesce(a, ""), fifelse(is.na(b), "", paste0("x", b)))))
x[, `:=`(lob_phone_clean = ph(lob_phone, lob_phone_ext), pri_phone_clean = ph(pri_phone, pri_phone_extn),
         lob_fax_clean = normal_phone(lob_fax), pri_fax_clean = normal_phone(pri_fax))]
x[, `:=`(lob_addr_clean = normal_address(lob_addr, abbs = usps_street, na_rep = TRUE),
         pri_addr_clean = normal_address(pri_addr, abbs = usps_street, na_rep = TRUE),
         lob_zip_clean = normal_zip(lob_zip, na_rep = TRUE), pri_zip_clean = normal_zip(pri_zip, na_rep = TRUE))]
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
x[, lob_city_clean := city_swap(normal_city(lob_city, abbs = usps_city, na = invalid_city), lob_state, lob_zip_clean)]
x[, pri_city_clean := city_swap(normal_city(pri_city, abbs = usps_city, na = invalid_city), pri_state, pri_zip_clean)]

OLD <- c("lob_id", "lob", "lob_type", "lob_status", "lob_period", "lob_phone", "lob_phone_ext", "lob_fax", "lob_email",
         "lob_addr", "lob_line1", "lob_line2", "lob_city", "lob_state", "lob_zip", "is_rel_to_pri", "is_rel_to_firm",
         "is_rel_to_lob", "is_rel_to_pac", "is_officer_cand_pac", "is_licensed_attorney", "is_licensed_in_pa",
         "is_association", "due_paying_members", "is_lob_firm", "is_law_firm", "is_other_firm", "last_updated_date",
         "sub_date", "renewal_date", "lob_commenced_date", "expire_date", "term_date", "pri_reg_type", "pri_reg_id",
         "pri_reg", "pri_acronym", "pri_phone", "pri_phone_extn", "pri_fax", "is_never_pri", "pri_start_date",
         "pri_end_date", "pri_addr", "pri_line1", "pri_line2", "pri_city", "pri_state", "pri_zip", "sub_year",
         "lob_phone_clean", "pri_phone_clean", "lob_fax_clean", "pri_fax_clean", "lob_addr_clean", "pri_addr_clean",
         "lob_zip_clean", "pri_zip_clean", "lob_city_clean", "pri_city_clean")
NEW <- c("pri_start_year", "dupe_flag", "na_flag")
x[, dupe_flag := duplicated(x, by = OLD) | duplicated(x, by = OLD, fromLast = TRUE)]
x[, na_flag := is.na(lob) | is.na(pri_reg) | is.na(pri_start_date)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), " no affiliation", sum(is.na(x$pri_reg)), "\n")
setorder(x, lob_period, lob_id, pri_start_date, pri_reg_id, na.last = TRUE)
f <- path(out_dir, "pa_lobby_reg_2007-2026.csv")
fwrite(x[, c(OLD, NEW), with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(c(OLD, NEW)), "columns\n")
print(x[, .N, keyby = pri_start_year])
