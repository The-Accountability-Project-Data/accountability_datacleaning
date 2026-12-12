# DC lobbying compensation, 2018-2026 (new TAP dataset), December 2026.
#   Rscript state/dc/lobbying/code/dc_lobby_comp.R > state/dc/lobbying/code/dc_lobby_comp.log 2>&1   (from the repo root)
# Source: DC Board of Ethics and Government Accountability (BEGA), lobbyist registration and reporting system, public
# search (efiler.bega.dc.gov/LRRSearch). Its API (/api/lrr/search/{kind}/0/0/{year}) was read for each filing year
# 2017-2026 on 2026-12-09 (data/raw/bega_2026-12-09/). Kinds used: 2 "compensation" (registrant, client, person
# compensated, amount, matters, initial date, filing date) and 6 "employee" (the same rows: that person's name, email
# and address). The system starts in 2018 (one 2017 record).
# One row per report x person compensated. "Registrant" is the lobbying firm or the organization lobbying for itself
# (the API calls it "lobbyist"). The person may be given as "Name/Firm" when an outside firm's lobbyist is listed on
# the registrant's report; the part after "/" is kept as lobbyist_firm. Values as published; dates as YYYY-MM-DD.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(jsonlite) })
dc <- here("state", "dc", "lobbying")
raw <- path(dc, "data", "raw", "bega_2026-12-09")
out_dir <- dir_create(path(dc, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
ids <- function(a) {
  g <- function(k) str_match(a, sprintf("data-%s='([^']*)'", k))[, 2]
  data.table(registration_id = g("registration-id"), client_id = g("client-id"), report_id = g("id"), report_category = g("category"))
}
read_kind <- function(kind, y) {
  f <- path(raw, sprintf("%s_%d.json", kind, y))
  d <- as.data.table(fromJSON(f))
  if (!nrow(d)) return(NULL)
  cbind(d[, setdiff(names(d), "actions"), with = FALSE], ids(d$actions), filing_year_file = y)
}
comp <- rbindlist(lapply(2017:2026, function(y) read_kind("compensation", y)), fill = TRUE)
emp <- rbindlist(lapply(2017:2026, function(y) read_kind("employee", y)), fill = TRUE)
cat("compensation rows", nrow(comp), " employee rows", nrow(emp), "\n")
# the two kinds list the same rows in the same order
stopifnot(nrow(comp) == nrow(emp), identical(comp$report_id, emp$report_id), identical(comp$client_id, emp$client_id))
same_person <- str_squish(comp$employeeName) == str_squish(emp$name)
cat("rows where the employee kind names the same person:", sum(same_person, na.rm = TRUE), "of", nrow(comp), "\n")
stopifnot(mean(same_person, na.rm = TRUE) > 0.99)
x <- comp[, .(filing_year = filingYear, filing_date = format(as.IDate(filingDate, format = "%m/%d/%Y")),
              registrant = na_blank(lobbyist), client = na_blank(client), lobbyist = na_blank(employeeName),
              amount_raw = na_blank(howMuch), matters = na_blank(matters),
              initial_date = format(as.IDate(initialDate, format = "%m/%d/%Y")),
              registration_id, client_id, report_id, report_category)]
x[, `:=`(lobbyist_email = na_blank(emp$email), lobbyist_address = na_blank(emp$address))]
addr_raw <- str_trim(emp$address)   # unsquished: the street and the city are separated by two spaces
cat("unparsed dates: filing", sum(!is.na(comp$filingDate) & is.na(x$filing_date)), " initial",
    sum(!is.na(comp$initialDate) & comp$initialDate != "" & is.na(x$initial_date)), "\n")
# amount: only amounts written in a standard form ("1,234.56", "1234.56", "$1,234", "750."); others ("22066,500", "40,0000",
# "2, 620.01") are kept as published in amount_raw with no amount
ok_amt <- str_detect(fcoalesce(x$amount_raw, ""), "^\\$?(\\d{1,3}(,\\d{3})+|\\d+)(\\.\\d*)?$")
x[, amount := { n <- as.numeric(ifelse(ok_amt, str_remove_all(amount_raw, "[$,]"), NA)); ifelse(is.na(n), NA_character_, format(n, scientific = FALSE, trim = TRUE, drop0trailing = TRUE)) }]
cat("amounts not in a standard form (kept in amount_raw only):", x[!is.na(amount_raw) & is.na(amount), .N], "\n")
print(x[!is.na(amount_raw) & is.na(amount), .N, by = amount_raw])
x[, `:=`(lobbyist_name = na_blank(str_remove(lobbyist, "\\s*/.*$")),
         lobbyist_firm = fcoalesce(na_blank(str_match(lobbyist, "/\\s*(.+)$")[, 2]), registrant))]
# address "street City, ST ZIP": the city is the longest run of 1-3 words before the comma that is a city of that
# ZIP code; failing that, the text after two spaces (the source usually puts two spaces before the city)
tail_m <- str_match(addr_raw, "^(.*?),\\s*([A-Za-z]{2})\\.?\\s+(\\d{5}(?:-?\\d{4})?)\\s*$")
two <- str_match(tail_m[, 2], "^(.*?)\\s{2,}(\\S.*)$")
zc <- as.data.table(zipcodes)
pre <- str_squish(tail_m[, 2]); z5 <- substr(tail_m[, 4], 1, 5)
guess <- mapply(function(p, z) {
  if (is.na(p) || is.na(z)) return(NA_character_)
  w <- str_split(p, " ")[[1]]; cities <- zc[zip == z, city]
  for (k in 3:1) if (length(w) > k && str_to_upper(paste(tail(w, k), collapse = " ")) %in% cities) return(paste(tail(w, k), collapse = " "))
  NA_character_ }, pre, z5, USE.NAMES = FALSE)
# the ZIP-code city match first: the two spaces sometimes come before "Suite" rather than before the city
city <- fcoalesce(guess, na_blank(two[, 3]))
street <- ifelse(!is.na(guess), na_blank(str_sub(pre, 1, nchar(pre) - nchar(guess))), ifelse(!is.na(two[, 3]), na_blank(two[, 2]), pre))
x[, `:=`(lobbyist_street = na_blank(street), lobbyist_city = na_blank(city), lobbyist_state = str_to_upper(tail_m[, 3]), lobbyist_zip = tail_m[, 4])]
cat("addresses", x[!is.na(lobbyist_address), .N], "; split into street / city / state / ZIP:", x[!is.na(lobbyist_city), .N], "\n")
print(head(x[!is.na(lobbyist_address) & is.na(lobbyist_city), lobbyist_address], 8))
x[, `:=`(lobbyist_zip5 = normal_zip(lobbyist_zip, na_rep = TRUE), lobbyist_state_clean = normal_state(lobbyist_state, abbreviate = TRUE, na_rep = TRUE),
         lobbyist_address_clean = normal_address(lobbyist_street, abbs = usps_street, na_rep = TRUE))]
x[, lobbyist_city_clean := normal_city(lobbyist_city, abbs = usps_city, states = c("DC", "MD", "VA"), na = invalid_city, na_rep = TRUE)]
cat("zip valid:", round(mean(na.omit(x$lobbyist_zip5) %in% valid_zip), 4), " city valid:",
    round(mean(na.omit(x$lobbyist_city_clean) %in% c(valid_city, extra_city)), 4), "\n")
x[, year := filing_year]
SRC <- setdiff(names(x), grep("_clean$|zip5$", names(x), value = TRUE))
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(registrant) | is.na(client) | is.na(lobbyist)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")
print(x[, .(rows = .N, registrants = uniqueN(registrant), clients = uniqueN(client), lobbyists = uniqueN(lobbyist_name),
            with_amount = sum(as.numeric(amount) > 0, na.rm = TRUE), amount = round(sum(as.numeric(amount), na.rm = TRUE))), keyby = year])
print(x[, .N, keyby = report_category])
COLS <- c("year", "filing_year", "filing_date", "registrant", "client", "lobbyist", "lobbyist_name", "lobbyist_firm",
          "amount_raw", "amount", "matters", "initial_date", "lobbyist_email", "lobbyist_address", "lobbyist_street",
          "lobbyist_city", "lobbyist_state", "lobbyist_zip", "lobbyist_address_clean", "lobbyist_city_clean",
          "lobbyist_state_clean", "lobbyist_zip5", "registration_id", "client_id", "report_id", "report_category",
          "dupe_flag", "na_flag")
setorder(x, filing_date, registrant, client, na.last = TRUE)
f <- path(out_dir, sprintf("dc_lobby_comp_%s-%s.csv", min(x$year), max(x$year)))
fwrite(x[, ..COLS], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
