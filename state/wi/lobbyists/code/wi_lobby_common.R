# Shared reading and cleaning for the Wisconsin lobbying builds (TAP dataset 209 and the statements datasets),
# December 2026. Source: Wisconsin Ethics Commission, Eye on Lobbying (lobbying.wi.gov), legislative sessions
# 2003REG-2027REG, downloaded 2026-12-06/07 to data/raw/eol_2026-12-06/<session>/:
#   lobbyist_list.html    every licensed lobbyist: ID, "Last, First", license type, employer
#   lobbyists/<id>.html   one lobbyist: name, employer, address, phone, email, license dates, principals represented
#                         (principal ID, exclusive?, authorized on, withdrawn on, re-authorized)
#   principals.xls        the "Principals" Excel export: one row per principal (ID, address, contact, dates)
#   statements/<principal id>_<P1-P4>.pdf  Statement of Lobbying Activities and Expenditures, one per period
#   site_errors*.txt      pages the site would not serve (home-page redirect or HTTP 500); not available
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(xml2); library(readxl) })
wi <- here("state", "wi", "lobbyists")
raw_dir <- path(wi, "data", "raw", "eol_2026-12-06")
txt_dir <- path(wi, "data", "text")
out_dir <- dir_create(path(wi, "data", "clean"))
SESSIONS <- sprintf("%dREG", seq(2003, 2027, 2))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
mdy_iso <- function(v) format(as.IDate(v, format = "%m/%d/%Y"))
# Excel serial day numbers (the exports' date columns) -> ISO date
xl_iso <- function(v) { n <- suppressWarnings(as.numeric(v)); format(as.IDate(floor(n), origin = "1899-12-30")) }
session_years <- function(s) { y <- as.integer(substr(s, 1, 4)); paste0(y, "-", y + 1L) }

# "Madison, WI 53701-1493" -> city, state, zip
split_csz <- function(v) {
  m <- str_match(v, "^(.*?),?\\s+([A-Z]{2})\\s+(\\d{5}(?:-?\\d{4})?)\\s*$")
  data.table(city = na_blank(m[, 2]), state = m[, 3], zip = m[, 4])
}

# ---- lobbyist list: ID, "Last, First", license type, employer ----
read_lobbyist_list <- function(s) {
  h <- read_html(path(raw_dir, s, "lobbyist_list.html"))
  tr <- xml_find_all(h, "//tbody/tr")
  cell <- function(lab) xml_text(xml_find_first(tr, sprintf("./td[@data-label='%s']", lab)))
  href <- xml_attr(xml_find_first(tr, "./td[@data-label='name']/a"), "href")
  data.table(session = s, lobbyist_id = str_match(href, "/Information/(\\d+)")[, 2],
             list_name = na_blank(cell("name")), license_type = na_blank(cell("type")),
             list_employer = na_blank(cell("employer")))
}

# ---- one lobbyist page ----
read_lobbyist_page <- function(f, s) {
  h <- read_html(f)
  pi <- xml_find_first(h, "//div[@class='person-info']")
  divs <- xml_find_all(pi, "./div")
  name <- na_blank(xml_text(divs[[1]]))
  employer <- NA_character_
  if (length(divs) > 1 && is.na(xml_attr(divs[[2]], "class"))) employer <- na_blank(xml_text(divs[[2]]))
  cols <- xml_find_all(pi, "./div[contains(@class,'row no-gutters') and not(contains(@class,'form-group'))]/div")
  # address lines are the text nodes between <br />s
  addr <- if (length(cols)) na_blank(xml_text(xml_find_all(cols[[1]], "./text()"))) else NA_character_
  addr <- addr[!is.na(addr)]
  line_after <- function(icon) {
    if (length(cols) < 2) return(NA_character_)
    na_blank(xml_text(xml_find_first(cols[[2]], sprintf(".//i[contains(@class,'fa-%s')]/following-sibling::text()[1]",
                                                       icon))))
  }
  email <- if (length(cols) > 1) na_blank(str_remove(xml_attr(xml_find_first(cols[[2]], ".//a[starts-with(@href,'mailto:')]"),
                                                     "href"), "^mailto:")) else NA_character_
  val <- function(id) na_blank(xml_attr(xml_find_first(h, sprintf("//input[@id='%s']", id)), "value"))
  csz <- if (length(addr)) split_csz(addr[length(addr)]) else split_csz(NA_character_)
  street <- if (length(addr) > 1) paste(addr[-length(addr)], collapse = " ") else NA_character_
  if (length(addr) && is.na(csz$state)) street <- paste(addr, collapse = " ")   # last line isn't "City, ST ZIP"
  lob <- data.table(session = s, lobbyist_id = path_ext_remove(path_file(f)), lobbyist_name = name,
    organization = employer, lobbyist_address = na_blank(street), lobbyist_city = csz$city, lobbyist_state = csz$state,
    lobbyist_zip = csz$zip, lobbyist_phone = line_after("phone"), lobbyist_fax = line_after("fax"),
    lobbyist_email = email, licensed_date = mdy_iso(val("staticIssueDate")),
    surrendered_date = mdy_iso(val("staticSurrenderDate")), reinstated_date = mdy_iso(val("reInsatelicenseDate")))
  # principals represented
  tb <- xml_find_first(h, "//h3[normalize-space()='Principals Represented']/following::table[1]")
  th <- na_blank(xml_text(xml_find_all(tb, ".//thead//th")))
  tr <- xml_find_all(tb, ".//tbody/tr")
  if (!length(tr)) return(list(lob = lob, auth = NULL))
  td <- lapply(seq_along(th), function(k) {
    n <- xml_find_first(tr, sprintf("./td[%d]", k))
    xml_remove(xml_find_all(n, ".//span[@class='table-responsive-stack-thead']"))
    na_blank(xml_text(n))
  })
  names(td) <- th
  href <- xml_attr(xml_find_first(tr, "./td[1]/a"), "href")
  auth <- data.table(session = s, lobbyist_id = lob$lobbyist_id,
    principal_id = str_match(href, "/Information/(\\d+)")[, 2], principal_page_name = td[["Principal Name"]],
    exclusive = td[["Exclusive?"]], authorized_date = mdy_iso(td[["Authorized On"]]),
    withdrawn_date = mdy_iso(td[["Withdrawn On"]]),
    reauthorized_date = if (!is.null(td[["Re-Authorized"]])) mdy_iso(td[["Re-Authorized"]]) else NA_character_)
  list(lob = lob, auth = auth)
}

# ---- principals Excel export (header on row 5) ----
read_principals <- function(s) {
  x <- as.data.table(suppressMessages(read_excel(path(raw_dir, s, "principals.xls"), skip = 4, col_types = "text")))
  x <- x[, !str_detect(names(x), "^\\.\\.\\."), with = FALSE]
  setnames(x, names(x) |> str_remove("^Principal ") |> str_to_lower() |> str_replace_all("[^a-z0-9]+", "_"))
  for (j in names(x)) set(x, j = j, value = na_blank(x[[j]]))
  stopifnot(c("name", "id", "mailing_address", "mailing_city", "mailing_state", "mailing_zip") %in% names(x))
  x <- x[!is.na(id)]   # blank rows and the directory's footer note
  stopifnot(all(str_detect(x$id, "^\\d+$")))
  x[, session := s]
  x
}

# ---- address cleaning (as for the Colorado lobbying builds) ----
zc <- as.data.table(zipcodes)
city_swap <- function(city, st, z) {
  q <- data.table(city, st, z); k <- unique(q)[!is.na(city)]
  k <- merge(k, zc[, .(st = state, z = zip, m = city)], by = c("st", "z"), all.x = TRUE, allow.cartesian = TRUE)
  k[, sw := fifelse(!is.na(m) & (is_abbrev(city, m) | str_dist(city, m) == 1), m, city)]
  k <- k[, .(sw = sw[1]), by = .(city, st, z)]
  k[q, sw, on = c("city", "st", "z")]
}
memo <- function(f) function(v) { u <- unique(v); f(u)[match(v, u)] }
norm_addr <- memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))
norm_city <- memo(function(v) normal_city(v, abbs = usps_city, states = c("WI", "DC", "WISCONSIN"), na = invalid_city,
                                          na_rep = TRUE))
norm_phone <- memo(function(v) normal_phone(v))
flag_dupes <- function(x, by) duplicated(x, by = by) | duplicated(x, by = by, fromLast = TRUE)
write_out <- function(x, stem, cols, first) {
  f <- path(out_dir, sprintf("%s_%d-%d.csv", stem, first, max(x$year, na.rm = TRUE)))
  fwrite(x[, cols, with = FALSE], f, na = "")
  cat("wrote", f, nrow(x), "rows,", length(cols), "columns\n")
  f
}
