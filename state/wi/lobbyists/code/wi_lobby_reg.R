# Wisconsin lobbyist authorizations, legislative sessions 2003-2004 to 2027-2028 (TAP dataset 209), December 2026.
#   Rscript state/wi/lobbyists/code/wi_lobby_reg.R > state/wi/lobbyists/code/wi_lobby_reg.log 2>&1   (from the repo root)
# One output row per lobbyist x principal authorization per session, from each licensed lobbyist's page
# ("Principals Represented"). The 2019 file (a records request, sessions 2013-2019) is replaced: the site has every
# session since 2003.
# - Lobbyist: name, employer (organization), address, phone, email, license dates from the lobbyist's page; last and
#   first name split from the session's lobbyist list ("Last, First"), with the license type.
# - Principal: address, phone, email, contact and dates from the session's Principals Excel export, by principal ID.
#   Principals not in the export keep the name shown on the lobbyist page and have no address.
# - year / authorized_year = year of the authorized date (the session's first year where there is none).
# - Lobbyist pages the site would not serve (site_errors.txt) are listed in the log; those lobbyists have no rows.
source(here::here("state", "wi", "lobbyists", "code", "wi_lobby_common.R"))

lobs <- list(); auths <- list(); lists <- list(); prins <- list(); errs <- list()
for (s in SESSIONS) {
  lists[[s]] <- read_lobbyist_list(s)
  fs <- dir_ls(path(raw_dir, s, "lobbyists"), glob = "*.html")
  r <- lapply(fs, read_lobbyist_page, s = s)
  lobs[[s]] <- rbindlist(lapply(r, `[[`, "lob"))
  auths[[s]] <- rbindlist(lapply(r, `[[`, "auth"))
  prins[[s]] <- read_principals(s)
  ef <- path(raw_dir, s, "site_errors.txt")
  errs[[s]] <- if (file_exists(ef)) data.table(session = s, lobbyist_id = readLines(ef)) else NULL
  cat(s, ": listed", nrow(lists[[s]]), " pages", length(fs), " authorizations", nrow(auths[[s]]),
      " principals in export", nrow(prins[[s]]), "\n")
}
lst <- rbindlist(lists); lob <- rbindlist(lobs); au <- rbindlist(auths); pr <- rbindlist(prins, fill = TRUE)
er <- rbindlist(errs)
stopifnot(!anyDuplicated(lst, by = c("session", "lobbyist_id")), !anyDuplicated(lob, by = c("session", "lobbyist_id")),
          all(paste(lob$session, lob$lobbyist_id) %in% paste(lst$session, lst$lobbyist_id)),
          !anyNA(au$principal_id))
cat("authorizations with no authorized date (kept; year = session's first year):", sum(is.na(au$authorized_date)), "\n")
cat("lobbyists listed:", nrow(lst), " pages:", nrow(lob), " not served by the site:", nrow(er), "\n")
print(merge(lst, er, by = c("session", "lobbyist_id"))[, .(session, lobbyist_id, list_name, list_employer)])
cat("lobbyists with no principals represented:", sum(!paste(lob$session, lob$lobbyist_id) %in%
                                                       paste(au$session, au$lobbyist_id)), "\n")

x <- merge(au, lob, by = c("session", "lobbyist_id"), all.x = TRUE, sort = FALSE)
x <- merge(x, lst[, .(session, lobbyist_id, list_name, license_type)], by = c("session", "lobbyist_id"),
           all.x = TRUE, sort = FALSE)
x[, `:=`(lobbyist_last_name = na_blank(str_remove(list_name, ",.*$")),
         lobbyist_first_name = na_blank(str_match(list_name, ",(.*)$")[, 2]))]

# principals, by session and ID
stopifnot(!anyDuplicated(pr, by = c("session", "id")))
p <- pr[, .(session, principal_id = id, principal_export_name = name, principal_mailing_address = mailing_address,
            principal_mailing_city = mailing_city, principal_mailing_state = mailing_state,
            principal_mailing_zip = mailing_zip, principal_phone1 = phone1, principal_email = email,
            principal_registration_date = xl_iso(registration_date), principal_cessation_date = xl_iso(cessation_date),
            principal_contact = na_blank(paste(fcoalesce(contact_first_name, ""), fcoalesce(contact_middle_name, ""),
                                               fcoalesce(contact_last_name, ""))),
            principal_contact_title = contact_title)]
x <- merge(x, p, by = c("session", "principal_id"), all.x = TRUE, sort = FALSE)
cat("authorizations whose principal is not in the session's export:", sum(is.na(x$principal_export_name)), "\n")
cat("principal name differs between the lobbyist page and the export:",
    sum(!is.na(x$principal_export_name) & x$principal_export_name != x$principal_page_name), "\n")
x[, principal := fcoalesce(principal_export_name, principal_page_name)]

x[, legislative_session := paste(substr(session, 1, 4), "REGULAR SESSION")]
x[, session_years := session_years(session)]
x[, year := fcoalesce(as.integer(substr(authorized_date, 1, 4)), as.integer(substr(session, 1, 4)))]
x[, authorized_year := year]

x[, `:=`(principal_phone1_norm = norm_phone(principal_phone1), lobbyist_phone_norm = norm_phone(lobbyist_phone),
         principal_mailing_address_norm = norm_addr(principal_mailing_address),
         lobbyist_address_norm = norm_addr(lobbyist_address),
         principal_mailing_zip_norm = normal_zip(principal_mailing_zip, na_rep = TRUE),
         lobbyist_zip_norm = normal_zip(lobbyist_zip, na_rep = TRUE))]
x[, principal_mailing_state := normal_state(principal_mailing_state, abbreviate = TRUE, na_rep = TRUE)]
x[, lobbyist_city_clean := city_swap(norm_city(lobbyist_city), lobbyist_state, lobbyist_zip_norm)]
x[, principal_mailing_city_clean := city_swap(norm_city(principal_mailing_city), principal_mailing_state,
                                              principal_mailing_zip_norm)]
for (q in c("lobbyist", "principal_mailing"))
  cat(q, "zip valid:", round(mean(x[[paste0(q, "_zip_norm")]] %in% valid_zip, na.rm = TRUE), 4),
      " city valid:", round(mean(x[[paste0(q, "_city_clean")]] %in% c(valid_city, extra_city), na.rm = TRUE), 4), "\n")

SRC <- c("session", "lobbyist_id", "principal_id", "authorized_date", "withdrawn_date", "reauthorized_date", "exclusive")
x[, dupe_flag := flag_dupes(x, SRC)]
x[, na_flag := is.na(lobbyist_last_name) | is.na(principal) | is.na(authorized_date)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")

OLD <- c("principal_mailing_state", "lobbyist_state", "principal", "principal_email", "principal_mailing_address",
  "principal_mailing_city", "principal_mailing_zip", "principal_phone1", "lobbyist_first_name", "lobbyist_last_name",
  "licensed_date", "authorized_date", "withdrawn_date", "surrendered_date", "organization", "lobbyist_email",
  "lobbyist_address", "lobbyist_city", "lobbyist_zip", "lobbyist_phone", "legislative_session", "authorized_year",
  "principal_phone1_norm", "lobbyist_phone_norm", "principal_mailing_address_norm", "lobbyist_address_norm",
  "principal_mailing_zip_norm", "lobbyist_zip_norm", "lobbyist_city_clean", "principal_mailing_city_clean")
NEW <- c("session", "session_years", "year", "principal_id", "lobbyist_id", "lobbyist_name", "license_type",
  "exclusive", "reauthorized_date", "reinstated_date", "lobbyist_fax", "principal_registration_date",
  "principal_cessation_date", "principal_contact", "principal_contact_title", "na_flag", "dupe_flag")
old <- fread(path(wi, "data", "prev", "wi_lobby_reg_clean.csv"), colClasses = "character", na.strings = "")
stopifnot(identical(names(old), OLD), all(c(OLD, NEW) %in% names(x)))

# comparison with the 2019 file (2013-2019, uppercase): authorizations per session
cmp <- merge(old[, .(file_2019 = .N), keyby = .(session = paste0(substr(legislative_session, 1, 4), "REG"))],
             x[, .(site = .N), keyby = session], all = TRUE)
print(cmp)
k_old <- unique(old[, .(session = paste0(substr(legislative_session, 1, 4), "REG"), p = str_to_upper(principal),
                        l = str_to_upper(paste(lobbyist_first_name, lobbyist_last_name)), d = authorized_date)])
k_new <- unique(x[session %in% k_old$session, .(session, p = str_to_upper(principal),
                                                 l = str_to_upper(paste(lobbyist_first_name, lobbyist_last_name)),
                                                 d = authorized_date)])
cat("2019-file authorizations (session, principal, lobbyist, date) also in the site build:",
    nrow(k_old[k_new, on = names(k_old), nomatch = 0]), "of", nrow(k_old),
    "; by session and date only on lobbyist and principal names:",
    nrow(unique(k_old[, .(session, p, l)])[unique(k_new[, .(session, p, l)]), on = c("session", "p", "l"), nomatch = 0]),
    "of", nrow(unique(k_old[, .(session, p, l)])), "\n")

setorder(x, session, authorized_date, principal, lobbyist_last_name, na.last = TRUE)
f <- write_out(x, "wi_lobby_reg", c(OLD, NEW), min(x$year))
print(x[, .(rows = .N, lobbyists = uniqueN(lobbyist_id), principals = uniqueN(principal_id)), keyby = session])
print(x[, .N, keyby = year])
