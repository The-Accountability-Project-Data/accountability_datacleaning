# Wisconsin principals' Statements of Lobbying Activities and Expenditures, legislative sessions 2003-2004 to
# 2025-2026 (two new TAP datasets), December 2026.
#   Rscript state/wi/lobbyists/code/wi_lobby_statements.R > state/wi/lobbyists/code/wi_lobby_statements.log 2>&1
# Source: one PDF statement per principal per six-month period (P1 January-June of the session's first year, P2
# July-December, P3 and P4 the same for the second year), lobbying.wi.gov
# /Efforts/VerificationAndCertificationReport/<session>/ReportTotalsandCertification/<principal id>?period=<P>,
# downloaded 2026-12-06/07 for every principal in each session's list. Text from `pdftotext -layout`.
# Outputs:
#   wi_lobby_payments_<years>.csv  one row per lobbyist line and per firm (employer) line of the statement's lobbyist
#       section: the lobbyist's hours communicating, other hours and dollars; a firm line's dollars (amounts reported
#       for a firm rather than for its lobbyists); and, where the statement lists payments to officials by name, one
#       row per official (line_type "official"). payee_name = the lobbyist, firm or official. Lines with zero hours
#       and $0 are kept, as published.
#   wi_lobby_statement_totals_<years>.csv  one row per statement: lobbyist, non-lobbyist employee, fringe, overhead,
#       payments to officials, travel, other and total hours and dollars; the allocation of lobbying effort (category
#       percents and the subjects listed); comments; certification.
# - Statements that are not certified and report nothing (all totals zero) are empty and left out. Statements not
#   certified that report amounts are kept, with certified = FALSE.
# - From 2019REG the travel line "a) Lobbyist Employees" repeats the lobbyists' dollars and is not part of the total;
#   travel_lobbyist_employees is left blank for those sessions.
# - year = the period's first year. Lobbyist IDs are matched by name to the lobbyists authorized by the principal in
#   that session (lobbyist pages), then to the session's lobbyist list where the name is unique.
source(here::here("state", "wi", "lobbyists", "code", "wi_lobby_common.R"))
library(parallel)

done <- names(jsonlite::fromJSON(path(raw_dir, "manifest_statements.json")))
cat("sessions with complete statements:", paste(done, collapse = " "), "\n")

# ---- text ----
for (s in done) {
  pdfs <- dir_ls(path(raw_dir, s, "statements"), glob = "*.pdf")
  td <- dir_create(path(txt_dir, s))
  txt <- path(td, path_ext_set(path_file(pdfs), "txt"))
  todo <- which(!file_exists(txt))
  invisible(mclapply(todo, function(i) system2("pdftotext", c("-layout", shQuote(pdfs[i]), shQuote(txt[i]))),
                     mc.cores = 8))
  stopifnot(all(file_exists(txt)))
}

H <- "-?[\\d,]+(?:\\.\\d+)?"; M <- "(?:\\$-?[\\d,]+(?:\\.\\d+)?|\\(\\$[\\d,]+(?:\\.\\d+)?\\))"
# "($500.00)" is a negative amount
num <- function(v) { n <- as.numeric(str_remove_all(v, "[$,()]")); ifelse(str_detect(v, "^\\("), -n, n) }
re_sec <- sprintf("^\\s*(Contract Lobbyists|In-House Lobbyists|Lobbyists)\\s+(%s)\\s+(%s)\\s+(%s)\\s*$", H, H, M)
re_nonlob <- sprintf("^\\s*Non-Lobbyist Employees\\s+(%s)\\s+(%s)\\s+(%s)\\s*$", H, H, M)
re_lob <- sprintf("^\\s*(\\S.*?)\\s+(%s)\\s+(%s)\\s+(%s)\\s*$", H, H, M)
re_firm <- sprintf("^\\s*(\\S.*?)\\s+(%s)\\s*$", M)
re_total <- sprintf("Total Lobbying Time And Expenditures:\\s+(%s) Hours\\s+(%s) Hours\\s+(%s)", H, H, M)
SINGLE <- c(fringe_benefits = "Fringe Benefits\\d?", overhead = "Overhead\\d?",
            payments_to_officials = "Payments to Officials\\d?", travel_lobbyist_employees = "a\\) Lobbyist Employees",
            travel_nonlobbyist_employees = "b\\) Non-Lobbyist Employees",
            other_expenses = "All Other Lobbying Expenses")
CATS <- c(pct_legislative_proposals = "Legislative Proposals", pct_budget_bill_subjects = "Budget Bill Subjects",
          pct_administrative_rulemaking = "Administrative Rulemaking Proceedings",
          pct_topics_not_assigned = "Topics Not Yet Assigned A Bill Or Rule Number",
          pct_minor_efforts = "Minor Efforts", pct_all_other_matters = "All Other Matters")
PERIODS <- c(P1 = "January-June", P2 = "July-December", P3 = "January-June", P4 = "July-December")

parse_statement <- function(f, s) {
  L <- str_replace_all(readLines(f, warn = FALSE, encoding = "UTF-8"), "\f", "")
  id <- str_match(path_file(f), "^(\\d+)_(P\\d)")
  y1 <- as.integer(substr(s, 1, 4)); p <- id[, 3]
  py <- if (p %in% c("P1", "P2")) y1 else y1 + 1L
  stopifnot(any(str_detect(L, sprintf("^\\s*%d-%d Legislative Session\\s*$", y1, y1 + 1L))))
  pl <- which(str_detect(L, sprintf("^\\s*%s %d\\s*$", PERIODS[[p]], py)))[1]
  d <- which(str_detect(L, "Description Of Totals And Expenditures"))[1]
  stopifnot(!is.na(pl), !is.na(d))
  nm <- str_squish(L[(pl + 1):(d - 1)]); nm <- nm[nm != "" & !str_detect(nm, "^Hours\\s+Hours$")]
  cert_line <- str_match(L, "Report Certified On:\\s*(.*\\S)")[, 2]; cert_line <- cert_line[!is.na(cert_line)][1]
  st <- list(session = s, period = p, principal_id = id[, 2], principal_statement_name = paste(nm, collapse = " "),
             period_label = paste(PERIODS[[p]], py),
             certified = !is.na(cert_line),
             certified_date = format(as.IDate(cert_line, format = "%A, %B %d, %Y")))
  rows <- list(); sec <- NA_character_; firm <- NA_character_; incomment <- FALSE; comments <- character()
  cur_comment <- NULL; j <- d + 1L
  alloc <- which(str_detect(L, "^\\s*Allocation of Lobbying Effort"))[1]
  stopifnot(!is.na(alloc))
  flush_comment <- function() {
    tx <- str_squish(paste(cur_comment[-1], collapse = " "))
    if (length(cur_comment) && tx != "") comments <<- c(comments, paste0(fcoalesce(cur_comment[1], "Other"), ": ", tx))
  }
  for (j in (d + 1L):(alloc - 1L)) {
    l <- L[j]
    if (str_detect(l, "^\\s*$")) next
    # column header repeated after a page break
    if (str_detect(l, "^\\s*Hours\\s+Hours\\s*$") ||
        str_detect(l, "^\\s*Description Of Totals And Expenditures\\s+Communicating\\s+Other\\s+Dollars\\s*$")) next
    # payments to officials listed by official (no amount on the heading line)
    if (str_detect(l, "^\\s*Payments to Officials\\d?\\s*$")) {
      flush_comment(); cur_comment <- NULL; incomment <- FALSE; sec <- "Payments to Officials"; firm <- NA_character_
      next
    }
    m <- str_match(l, re_sec)
    if (!is.na(m[1])) {
      flush_comment(); cur_comment <- NULL; incomment <- FALSE
      sec <- m[2]; firm <- NA_character_
      k <- c("Contract Lobbyists" = "contract", "In-House Lobbyists" = "inhouse", "Lobbyists" = "lobbyists")[[sec]]
      st[[paste0(k, "_hours_communicating")]] <- num(m[3]); st[[paste0(k, "_hours_other")]] <- num(m[4])
      st[[paste0(k, "_dollars")]] <- num(m[5])
      next
    }
    m <- str_match(l, re_nonlob)
    if (!is.na(m[1])) {
      flush_comment(); cur_comment <- NULL; incomment <- FALSE; sec <- "Non-Lobbyist Employees"
      st$nonlobbyist_hours_communicating <- num(m[2]); st$nonlobbyist_hours_other <- num(m[3])
      st$nonlobbyist_dollars <- num(m[4])
      next
    }
    hit <- FALSE
    for (k in names(SINGLE)) {
      m <- str_match(l, sprintf("^\\s*%s\\s+(%s)\\s*$", SINGLE[[k]], M))
      if (!is.na(m[1])) { st[[k]] <- num(m[2]); hit <- TRUE; break }
    }
    m <- str_match(l, re_total)
    if (!is.na(m[1])) {
      st$total_hours_communicating <- num(m[2]); st$total_hours_other <- num(m[3]); st$total_dollars <- num(m[4])
      hit <- TRUE
    }
    if (hit || str_detect(l, "^\\s*Travel and Living Expenses\\s*$")) {
      flush_comment(); cur_comment <- NULL; incomment <- FALSE; sec <- NA_character_; next
    }
    m <- str_match(l, "^\\s*Comments:\\s*(.*)$")
    if (!is.na(m[1])) { flush_comment(); cur_comment <- c(sec, m[2]); incomment <- TRUE; next }
    if (incomment) { cur_comment <- c(cur_comment, str_squish(l)); next }
    if (identical(sec, "Payments to Officials")) {
      m <- str_match(l, re_firm)
      if (!is.na(m[1])) {
        rows[[length(rows) + 1L]] <- list(lobbyist_section = sec, firm = NA_character_, line_type = "official",
          lobbyist_name = NA_character_, official_name = str_squish(m[2]), hours_communicating = NA_real_,
          hours_other = NA_real_, dollars = num(m[3]))
        next
      }
    }
    if (!is.na(sec) && !sec %in% c("Non-Lobbyist Employees", "Payments to Officials")) {
      m <- str_match(l, re_lob)
      if (!is.na(m[1])) {
        rows[[length(rows) + 1L]] <- list(lobbyist_section = sec, firm = firm, line_type = "lobbyist",
          lobbyist_name = str_squish(m[2]), hours_communicating = num(m[3]), hours_other = num(m[4]),
          dollars = num(m[5]))
        next
      }
      m <- str_match(l, re_firm)
      if (!is.na(m[1])) {
        firm <- str_squish(m[2])
        rows[[length(rows) + 1L]] <- list(lobbyist_section = sec, firm = firm, line_type = "firm",
          lobbyist_name = NA_character_, hours_communicating = NA_real_, hours_other = NA_real_, dollars = num(m[3]))
        next
      }
    }
    stop(sprintf("%s line %d not recognized: %s", f, j, l))
  }
  flush_comment()
  off <- vapply(rows, function(r) if (r$line_type == "official") r$dollars else 0, 0)
  if (is.null(st$payments_to_officials) && length(off)) st$payments_to_officials <- sum(off)
  # allocation of lobbying effort
  e <- which(str_detect(L, "Total Reported Lobbying Effort:"))[1]
  st$pct_total_reported <- num(str_match(L[e], "(\\d+)\\s*%")[, 2])
  subj <- character(); blk <- character(); bp <- NA_real_
  flush_blk <- function() {
    if (length(blk) || !is.na(bp)) subj <<- c(subj, sprintf("%s (%s%%)", str_squish(paste(blk, collapse = " ")),
                                                             format(bp)))
    blk <<- character(); bp <<- NA_real_
  }
  for (l in L[(alloc + 1L):(e - 1L)]) {
    if (str_detect(l, "^\\s*Allocation of Lobbying Effort\\s+Percent\\s*$")) next
    if (str_detect(l, "^\\s*$")) { flush_blk(); next }
    cat_hit <- FALSE
    for (k in names(CATS)) {
      m <- str_match(l, sprintf("^\\s*%s\\s+(\\d+)\\s*%%\\s*$", CATS[[k]]))
      if (!is.na(m[1])) { flush_blk(); st[[k]] <- num(m[2]); cat_hit <- TRUE; break }
    }
    if (cat_hit) next
    m <- str_match(l, "^(.*?)\\s*(\\d+(?:\\.\\d+)?)\\s*%\\s*$")
    if (!is.na(m[1])) { bp <- num(m[3]); if (str_squish(m[2]) != "") blk <- c(blk, m[2]) } else blk <- c(blk, l)
  }
  flush_blk()
  st$subjects <- if (length(subj)) paste(subj, collapse = " ; ") else NA_character_
  st$comments <- if (length(comments)) paste(comments, collapse = " ; ") else NA_character_
  st$n_lines <- length(rows)
  list(st = st, rows = if (length(rows)) rbindlist(rows, fill = TRUE) else NULL)
}

parsed <- list(); errors <- list()
for (s in done) {
  fs <- dir_ls(path(txt_dir, s), glob = "*.txt")
  r <- mclapply(fs, function(f) tryCatch(parse_statement(f, s), error = function(e) conditionMessage(e)), mc.cores = 8)
  bad <- vapply(r, is.character, TRUE)
  errors[[s]] <- unlist(r[bad])
  ok <- r[!bad]
  st <- rbindlist(lapply(ok, `[[`, "st"), fill = TRUE)
  rw <- rbindlist(lapply(ok, function(z) if (!is.null(z$rows)) cbind(as.data.table(z$st[c("session", "period", "principal_id")]), z$rows)),
                  fill = TRUE)
  parsed[[s]] <- list(st = st, rows = rw)
  cat(s, ": statements", length(fs), " parsed", nrow(st), " errors", sum(bad), " lines", nrow(rw), "\n")
}
er <- unlist(errors)
if (length(er)) { cat("parse errors:", length(er), "\n"); writeLines(head(str_remove(unname(er), "^.*/text/"), 40)) }
stopifnot(length(er) == 0)
st <- rbindlist(lapply(parsed, `[[`, "st"), fill = TRUE)
rw <- rbindlist(lapply(parsed, `[[`, "rows"), fill = TRUE)

# ---- statements ----
st[, empty := !certified & fcoalesce(total_dollars, 0) == 0 & fcoalesce(total_hours_communicating, 0) == 0 &
     fcoalesce(total_hours_other, 0) == 0]
print(st[, .(statements = .N, certified = sum(certified), not_certified_with_amounts = sum(!certified & !empty),
             empty_left_out = sum(empty)), keyby = session])
st <- st[empty == FALSE][, empty := NULL]
rw <- rw[st[, .(session, period, principal_id)], on = c("session", "period", "principal_id"), nomatch = 0]
y1 <- as.integer(substr(st$session, 1, 4))
st[, year := y1 + (period %in% c("P3", "P4"))]
st[, `:=`(period_start = sprintf("%d-%s", year, fifelse(period %in% c("P1", "P3"), "01-01", "07-01")),
          period_end = sprintf("%d-%s", year, fifelse(period %in% c("P1", "P3"), "06-30", "12-31")),
          session_years = session_years(session))]
for (k in c("hours_communicating", "hours_other", "dollars"))
  st[, (paste0("lobbyist_", k)) := rowSums(cbind(get(paste0("contract_", k)), get(paste0("inhouse_", k)),
                                                 if (paste0("lobbyists_", k) %in% names(st)) get(paste0("lobbyists_", k))),
                                           na.rm = TRUE)]
# From 2019REG the statement's "a) Lobbyist Employees" travel line repeats the lobbyists' dollars and is not part of
# the statement total (every statement); it is left blank for those sessions.
late <- as.integer(substr(st$session, 1, 4)) >= 2019L
stopifnot(st[late, all(abs(fcoalesce(travel_lobbyist_employees, 0) - lobbyist_dollars) <= 0.01)])
cat("travel (lobbyist employees) left blank, 2019REG on:", sum(late), "statements\n")
st[late, travel_lobbyist_employees := NA_real_]
# checks, reported (not changed): section totals vs their lines; total vs its parts
chk <- rw[line_type != "official", .(lines = sum(dollars)), by = .(session, period, principal_id, lobbyist_section)]
off <- rw[line_type == "official", .(listed = sum(dollars)), by = .(session, period, principal_id)]
cat("statements listing payments to officials by name:", nrow(off), " rows:", rw[line_type == "official", .N],
    " dollars:", sum(off$listed), "\n")
chk <- merge(chk, melt(st[, .(session, period, principal_id, `Contract Lobbyists` = contract_dollars,
  `In-House Lobbyists` = inhouse_dollars, Lobbyists = if ("lobbyists_dollars" %in% names(st)) lobbyists_dollars else NA_real_)],
  id.vars = c("session", "period", "principal_id"), variable.name = "lobbyist_section", value.name = "section"),
  by = c("session", "period", "principal_id", "lobbyist_section"))
cat("lobbyist sections whose lines don't add up to the section total (> $1):", chk[abs(lines - section) > 1, .N],
    "of", nrow(chk), "\n")
parts <- st[, rowSums(cbind(lobbyist_dollars, nonlobbyist_dollars, fringe_benefits, overhead, payments_to_officials,
                            travel_lobbyist_employees, travel_nonlobbyist_employees, other_expenses), na.rm = TRUE)]
cat("statements whose total differs from the sum of its parts (> $1):", sum(abs(parts - st$total_dollars) > 1), "of",
    nrow(st), "\n")

# ---- principals: address from the session's Principals export ----
pr <- rbindlist(lapply(done, read_principals), fill = TRUE)
stopifnot(!anyDuplicated(pr, by = c("session", "id")))
pa <- pr[, .(session, principal_id = id, principal_export_name = name, principal_mailing_address = mailing_address,
             principal_mailing_city = mailing_city, principal_mailing_state = mailing_state,
             principal_mailing_zip = mailing_zip)]
st <- merge(st, pa, by = c("session", "principal_id"), all.x = TRUE, sort = FALSE)
cat("statements whose principal is not in the session's export (no address):", sum(is.na(st$principal_export_name)), "\n")
st[, principal := principal_statement_name]

# ---- lobbyist IDs ----
reg_f <- dir_ls(out_dir, regexp = "wi_lobby_reg_\\d{4}-\\d{4}\\.csv$")
stopifnot(length(reg_f) == 1)
reg <- fread(reg_f, colClasses = "character", na.strings = "")
key1 <- function(v) str_squish(str_replace_all(str_to_upper(v), "[^A-Z0-9 ]", " "))
key2 <- function(v) { w <- str_split(key1(v), " "); vapply(w, function(z) paste(z[1], z[length(z)]), "") }
au <- unique(reg[, .(session, principal_id, lobbyist_id, lobbyist_name)])
au[, `:=`(k1 = key1(lobbyist_name), k2 = key2(lobbyist_name))]
lst <- rbindlist(lapply(done, read_lobbyist_list))
lst[, nm := paste(str_remove(list_name, "^[^,]*,\\s*"), str_remove(list_name, ",.*$"))]
lst[, `:=`(k1 = key1(nm), k2 = key2(nm))]
rw[, `:=`(k1 = key1(lobbyist_name), k2 = key2(lobbyist_name), row = .I)]
pick <- function(r, ref, by) {   # unique match only
  m <- merge(r[, c("row", by), with = FALSE], ref[, c(by, "lobbyist_id"), with = FALSE], by = by, allow.cartesian = TRUE)
  m[, if (uniqueN(lobbyist_id) == 1L) .(lobbyist_id = lobbyist_id[1]), by = row]
}
rw[, `:=`(lobbyist_id = NA_character_, lobbyist_id_match = NA_character_)]
steps <- list(list(au, c("session", "principal_id", "k1"), "principal's authorized lobbyists, full name"),
              list(au, c("session", "principal_id", "k2"), "principal's authorized lobbyists, first and last name"),
              list(lst, c("session", "k1"), "session lobbyist list, full name"),
              list(lst, c("session", "k2"), "session lobbyist list, first and last name"))
for (sp in steps) {
  todo <- rw[line_type == "lobbyist" & is.na(lobbyist_id)]
  m <- pick(todo, unique(sp[[1]][, c(sp[[2]], "lobbyist_id"), with = FALSE]), sp[[2]])
  rw[m, on = "row", `:=`(lobbyist_id = i.lobbyist_id, lobbyist_id_match = sp[[3]])]
}
print(rw[line_type == "lobbyist", .N, keyby = lobbyist_id_match])
la <- unique(reg[, .(session, lobbyist_id, lobbyist_address, lobbyist_city, lobbyist_state, lobbyist_zip)],
             by = c("session", "lobbyist_id"))
rw <- merge(rw, la, by = c("session", "lobbyist_id"), all.x = TRUE, sort = FALSE)
rw <- merge(rw, st[, .(session, period, principal_id, principal, period_label, period_start, period_end, year,
                       session_years, certified, certified_date, principal_mailing_address, principal_mailing_city,
                       principal_mailing_state, principal_mailing_zip)],
            by = c("session", "period", "principal_id"), sort = FALSE)

# ---- clean addresses, flags ----
clean_p <- function(x) {
  x[, `:=`(principal_mailing_address_norm = norm_addr(principal_mailing_address),
           principal_mailing_zip_norm = normal_zip(principal_mailing_zip, na_rep = TRUE),
           principal_mailing_state = normal_state(principal_mailing_state, abbreviate = TRUE, na_rep = TRUE))]
  x[, principal_mailing_city_clean := city_swap(norm_city(principal_mailing_city), principal_mailing_state,
                                                principal_mailing_zip_norm)]
  x
}
st <- clean_p(st); rw <- clean_p(rw)
rw[, `:=`(lobbyist_address_norm = norm_addr(lobbyist_address), lobbyist_zip_norm = normal_zip(lobbyist_zip, na_rep = TRUE))]
rw[, lobbyist_city_clean := city_swap(norm_city(lobbyist_city), lobbyist_state, lobbyist_zip_norm)]
rw[, payee_name := fcoalesce(lobbyist_name, official_name, firm)]
rw[, dupe_flag := flag_dupes(rw, c("session", "period", "principal_id", "lobbyist_section", "firm", "line_type",
                                   "lobbyist_name", "official_name", "hours_communicating", "hours_other", "dollars"))]
rw[, na_flag := is.na(principal) | is.na(payee_name)]
st[, dupe_flag := FALSE]
st[, na_flag := is.na(principal)]
cat("payments: dupe_flag", sum(rw$dupe_flag), " na_flag", sum(rw$na_flag), "\n")

PAY <- c("session", "session_years", "period", "period_label", "period_start", "period_end", "year", "principal_id",
  "principal", "lobbyist_section", "line_type", "payee_name", "firm", "lobbyist_name", "lobbyist_id",
  "lobbyist_id_match", "official_name",
  "hours_communicating", "hours_other", "dollars", "certified", "certified_date",
  "principal_mailing_address", "principal_mailing_city", "principal_mailing_state", "principal_mailing_zip",
  "lobbyist_address", "lobbyist_city", "lobbyist_state", "lobbyist_zip",
  "principal_mailing_address_norm", "principal_mailing_city_clean", "principal_mailing_zip_norm",
  "lobbyist_address_norm", "lobbyist_city_clean", "lobbyist_zip_norm", "na_flag", "dupe_flag")
for (k in c("lobbyists_hours_communicating", "lobbyists_hours_other", "lobbyists_dollars"))
  if (!k %in% names(st)) st[, (k) := NA_real_]
TOT <- c("session", "session_years", "period", "period_label", "period_start", "period_end", "year", "principal_id",
  "principal", "certified", "certified_date",
  "lobbyist_hours_communicating", "lobbyist_hours_other", "lobbyist_dollars",
  "contract_hours_communicating", "contract_hours_other", "contract_dollars",
  "inhouse_hours_communicating", "inhouse_hours_other", "inhouse_dollars",
  "lobbyists_hours_communicating", "lobbyists_hours_other", "lobbyists_dollars",
  "nonlobbyist_hours_communicating", "nonlobbyist_hours_other", "nonlobbyist_dollars", "fringe_benefits", "overhead",
  "payments_to_officials", "travel_lobbyist_employees", "travel_nonlobbyist_employees", "other_expenses",
  "total_hours_communicating", "total_hours_other", "total_dollars", names(CATS), "pct_total_reported", "subjects",
  "comments", "principal_mailing_address", "principal_mailing_city", "principal_mailing_state", "principal_mailing_zip",
  "principal_mailing_address_norm", "principal_mailing_city_clean", "principal_mailing_zip_norm", "na_flag", "dupe_flag")
stopifnot(all(PAY %in% names(rw)), all(TOT %in% names(st)))
rw[, o := .I]; setorder(rw, period_start, principal, o)
setorder(st, period_start, principal)
write_out(rw, "wi_lobby_payments", PAY, min(rw$year))
write_out(st, "wi_lobby_statement_totals", TOT, min(st$year))
print(rw[, .(rows = .N, lobbyist_lines = sum(line_type == "lobbyist"), firm_lines = sum(line_type == "firm"),
             official_lines = sum(line_type == "official"),
             nonzero = sum(dollars != 0 | fcoalesce(hours_communicating, 0) != 0 | fcoalesce(hours_other, 0) != 0),
             dollars = sum(dollars)), keyby = year])
print(st[, .(statements = .N, principals = uniqueN(principal_id), total_dollars = sum(total_dollars, na.rm = TRUE)),
         keyby = year])
