# New York lobbyist registrations 2019-present (TAP dataset 481), December 2026.
#   Rscript state/ny/lobby/code/ny_lob_reg.R   (from the accountability_datacleaning root)
# Source: Commission on Ethics and Lobbying in Government (COELIG) Public Search Query,
# https://reports.ethics.ny.gov/PublicQuery : Global Search, Lobbyist, one year per two-year registration period
# (2019, 2021, 2023, 2025), level of government ALL, no name. The page fills its table from
# POST /publicquery/Home/GetGlobal; that response (JSON, every row) was saved as
# state/ny/lobby/reg/data/raw/getglobal_<year>.json on 2026-12-02.
# One record = one lobbying relationship (a statement of registration or its latest amendment): principal lobbyist,
# contractual client(s), beneficial client(s), and the lobbyists listed: individual lobbyists ("ADDITIONAL
# LOBBYIST"), co-lobbyists and sub-lobbyists (firms).
# Output: one row per relationship and individual lobbyist (a relationship listing none: one row). Co- and
# sub-lobbyists go in co_sub_lob, joined with " ; ". A relationship with more than one principal lobbyist or client
# (about 2%) has their names, IDs and addresses joined with " ; " too. Values as published, trimmed.
# Columns keep the names of the previous file (ny_lob_reg_2019-2022.csv) in its order; new ones at the end.
# year = first year of the two-year period.
source(here::here("state", "ny", "lobby", "code", "ny_lobby_common.R"))
raw_dir <- here("state", "ny", "lobby", "reg", "data", "raw")
out_dir <- dir_create(here("state", "ny", "lobby", "reg", "data", "clean"))

j1 <- function(l, f) na_blank(paste(vapply(l, function(e) fcoalesce(as.character(e[[f]] %||% NA), ""), ""), collapse = " ; "))
`%||%` <- function(a, b) if (is.null(a)) b else a
party <- function(l, prefix) {
  s <- if (length(l)) split_addr(vapply(l, function(e) e$Addr %||% "", "")) else split_addr("")
  j <- function(v) na_blank(paste(fcoalesce(v, ""), collapse = " ; "))
  out <- list(name = j1(l, "Name"), current = j1(l, "CurrentName"), id = j1(l, "Id"), type = j1(l, "Type"),
              addr = j(s$street), city = j(s$city), state = j(s$state), zip = j(s$zip),
              raw = na_blank(paste(vapply(l, function(e) paste(str_squish(e$Name %||% ""),
                                    str_replace_all(e$Addr %||% "", "<BR/>", ", "), sep = ", "), ""), collapse = " ; ")))
  setNames(out, paste0(prefix, "_", names(out)))
}
rows <- list()
for (f in sort(dir_ls(raw_dir, regexp = "getglobal_\\d{4}\\.json$"))) {
  d <- fromJSON(f, simplifyVector = FALSE)
  stopifnot(length(d$data) == d$recordsTotal)
  cat(basename(f), d$recordsTotal, "relationships\n")
  rows[[f]] <- rbindlist(lapply(d$data, function(r) {
    base <- c(list(biennium = r$JLA_YEAR, form_submission_id = r$JLA_FORM_SUBMISSION_ID,
                   form_conf_num = r$JLA_FORM_CONF_NUM, filing_type = r$FILING_TYPE,
                   form_status = r$JLA_FORM_STATUS_CDE, lob_comm_type = r$commType %||% NA_character_),
              party(r$PrincipalLobbyists$PrincipalLobbyist, "prin"),
              party(r$ContractualClients$Client, "cont"),
              party(r$BeneClients$BeneClient, "ben"))
    lobs <- r$IndLobbyists$IndLob
    role <- vapply(lobs, function(e) e$Role %||% "", "")
    ind <- lobs[role == "ILOB"]; other <- lobs[role != "ILOB"]
    base$co_sub_lob <- if (length(other)) na_blank(paste(vapply(other, function(e)
      sprintf("%s (%s)", str_squish(e$PName %||% ""), str_to_lower(e$OthLobCde %||% "")), ""), collapse = " ; ")) else NA_character_
    base$co_sub_lob_id <- if (length(other)) j1(other, "Id") else NA_character_
    if (!length(ind)) return(as.data.table(c(base, list(ind_lob = NA_character_, ind_lob_first = NA_character_,
                                                         ind_lob_last = NA_character_, ind_lob_full = NA_character_,
                                                         ind_lob_id = NA_character_))))
    rbindlist(lapply(ind, function(e) as.data.table(c(base, list(
      ind_lob = na_blank(paste(e$FName %||% "", e$LName %||% "")), ind_lob_first = na_blank(e$FName %||% ""),
      ind_lob_last = na_blank(e$LName %||% ""), ind_lob_full = na_blank(e$PName %||% ""), ind_lob_id = e$Id %||% NA_character_)))))
  }), fill = TRUE)
}
x <- rbindlist(rows, fill = TRUE); rm(rows)
for (j in names(x)) if (is.character(x[[j]])) set(x, j = j, value = na_blank(x[[j]]))
cat("rows:", nrow(x), "\n"); print(x[, .N, keyby = .(biennium, form_status)])

x[, year := as.integer(substr(biennium, 1, 4))]
setnames(x, c("prin_name", "prin_raw", "prin_addr", "prin_city", "prin_state", "prin_zip", "prin_id", "prin_type", "prin_current",
              "cont_name", "cont_raw", "cont_addr", "cont_city", "cont_state", "cont_zip", "cont_id", "cont_type", "cont_current",
              "ben_name", "ben_raw", "ben_addr", "ben_city", "ben_state", "ben_zip", "ben_id", "ben_current"),
         c("prin_lob_name", "prin_lob", "prin_lob_addr", "prin_lob_city", "prin_lob_state", "prin_lob_zip", "prin_lob_id",
           "prin_lob_type", "prin_lob_current_name",
           "cont_client_name", "contractual_client", "cont_client_addr", "cont_client_city", "cont_client_state",
           "cont_client_zip", "cont_client_id", "cont_client_type", "cont_client_current_name",
           "ben_client_name", "beneficial_client", "ben_client_addr", "ben_client_city", "ben_client_state",
           "ben_client_zip", "ben_client_id", "ben_client_current_name"))
x[, ben_type := NULL]

for (p in c("prin_lob", "cont_client", "ben_client")) clean_addr(x, p)
d <- setdiff(names(x), c("form_submission_id", "form_conf_num"))
x[, dupe_flag := duplicated(x, by = d) | duplicated(x, by = d, fromLast = TRUE)]
x[, na_flag := is.na(ben_client_name) | is.na(prin_lob_name)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), " no individual lobbyist", sum(is.na(x$ind_lob)), "\n")

PREV <- c("year", "prin_lob", "prin_lob_name", "ind_lob", "co_sub_lob", "contractual_client", "cont_client_name",
          "beneficial_client", "ben_client_name", "prin_lob_state", "prin_lob_zip", "prin_lob_city", "prin_lob_addr",
          "cont_client_state", "cont_client_zip", "cont_client_city", "cont_client_addr", "ben_client_state",
          "ben_client_zip", "ben_client_city", "ben_client_addr", "dupe_flag", "prin_lob_addr_clean",
          "cont_client_addr_clean", "ben_client_addr_clean", "cont_client_state_clean", "ben_client_state_clean",
          "cont_client_city_clean", "prin_lob_city_clean", "ben_client_city_clean")
NEW <- c("biennium", "form_submission_id", "form_conf_num", "filing_type", "form_status", "lob_comm_type",
         "prin_lob_id", "prin_lob_type", "prin_lob_current_name", "ind_lob_id", "ind_lob_first", "ind_lob_last",
         "ind_lob_full", "co_sub_lob_id", "cont_client_id", "cont_client_type", "cont_client_current_name",
         "ben_client_id", "ben_client_current_name", "prin_lob_state_clean", "prin_lob_zip_clean",
         "cont_client_zip_clean", "ben_client_zip_clean", "na_flag")
stopifnot(all(c(PREV, NEW) %in% names(x)))
setorder(x, year, prin_lob_name, ben_client_name, ind_lob_last, na.last = TRUE)
f <- path(out_dir, sprintf("ny_lob_reg_%d-%d.csv", min(x$year), max(x$year) + 1L))
fwrite(x[, c(PREV, NEW), with = FALSE], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(c(PREV, NEW)), "columns\n")
print(x[, .N, keyby = year])
