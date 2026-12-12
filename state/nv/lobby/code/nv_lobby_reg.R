# Nevada lobbyist registrations, 2017-2027 (new TAP dataset), December 2026.
#   Rscript state/nv/lobby/code/nv_lobby_reg.R > state/nv/lobby/code/nv_lobby_reg.log 2>&1   (from the repo root)
# Source: Nevada Legislature, Legislative Counsel Bureau lobbyist program, public reports
# (leg.state.nv.us/Lobbyist/Report). Pages saved 2026-12-10 (data/raw/leg_2026-12-10/); each page's grid JSON was
# written out unchanged as <page>.json.
# - "Lobbyist and Clients" per session: each lobbyist (ID, name, address, status, email/phone, date ceased lobbying)
#   with the clients they represent (name, street, city, ZIP; "previously represented" marks a client dropped).
# - "Clients" per session: each client's address with its state, and phone; used for the client's state and phone,
#   matched by session + client name + ZIP.
# Sessions with lobbyists on the site: 79th (2017) through 84th (2027) regular sessions, the 33rd (2021) and 36th (2025)
# special sessions, and the 2023 and 2025 interims. 2015 and the other special sessions list none.
# One row per session x lobbyist x client. year = the session's year (an interim's first year). Values as published.
suppressPackageStartupMessages({ library(data.table); library(campfin); library(stringr); library(fs); library(here);
  library(jsonlite); library(xml2) })
nv <- here("state", "nv", "lobby")
raw <- path(nv, "data", "raw", "leg_2026-12-10")
out_dir <- dir_create(path(nv, "data", "clean"))
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }
unesc <- function(v) { u <- unique(v[!is.na(v) & str_detect(v, "&")]); if (!length(u)) return(v)
  m <- vapply(u, function(s) xml_text(read_html(paste0("<p>", s, "</p>"))), ""); i <- match(v, u); v[!is.na(i)] <- m[i[!is.na(i)]]; v }
strip <- function(v) unesc(str_remove_all(v, "<[^>]+>"))
memo <- function(f) function(v) { u <- unique(v); f(u)[match(v, u)] }
BR <- "<br\\s*/?>"
SPAN <- "(?i)<span[^>]*>.*?</span>"

# ---- lobbyists ----
lf <- dir_ls(raw, regexp = "LobbyistAndClients_.*\\.json$")
lob <- rbindlist(lapply(lf, function(f) { d <- fromJSON(f); if (!length(d)) return(NULL)
  d <- as.data.table(d); d[, page_session := str_match(path_file(f), "LobbyistAndClients_(.*)\\.json")[, 2]]; d }), fill = TRUE)
# an interim page's SessionString is the regular session it follows; the page's own session is used
cat("lobbyist entries", nrow(lob), "\n"); print(lob[, .N, keyby = .(page_session, SessionString)])
cat("unused fields (count non-empty):\n")
print(sapply(lob[, .(AmountPaid, UserName, BusinessPhone, DateSomething, DateRegistered, TrainingDate, DateRevoked,
                     DateCreated, DateFiledTermination, IsTestAccount, StoppedRepresenting)], function(v) sum(!is.na(v) & v != "")))
fn <- lob$FullName
lob[, ceased_date := format(as.IDate(str_match(fn, "Ceased Lobbying on (\\d+/\\d+/\\d{4})")[, 2], format = "%m/%d/%Y"))]
lines <- lapply(str_split(str_remove_all(fn, SPAN), BR), function(x) str_squish(strip(x)))
lob[, lobbyist := na_blank(vapply(lines, `[`, "", 1))]
csz_i <- vapply(lines, function(x) { i <- grep("^Status:", x); if (length(i)) i[1] - 1L else NA_integer_ }, 1L)
lob[, csz := na_blank(mapply(function(x, i) if (is.na(i) || i < 2) NA_character_ else x[i], lines, csz_i))]
lob[, street := na_blank(mapply(function(x, i) if (is.na(i) || i < 3) NA_character_ else paste(x[2:(i - 1)], collapse = " "), lines, csz_i))]
# "City ST ZIP"; some have no state ("Reno 89511")
m <- str_match(lob$csz, "^(.*?),?(?:\\s+([A-Za-z]{2})\\.?)?\\s+(\\d{5}(?:-?\\d{4})?)$")
lob[, `:=`(city = na_blank(m[, 2]), state = str_to_upper(m[, 3]), zip = m[, 4])]
# a few give only the ZIP (or only "NV") on that line
lob[is.na(zip) & str_detect(fcoalesce(csz, ""), "^\\d{5}(-?\\d{4})?$"), zip := csz]
cat("lobbyist addresses with no state:", lob[!is.na(city) & is.na(state), .N], "\n")
cat("lobbyist addresses not split:", lob[!is.na(csz) & is.na(city), .N], "\n"); print(head(lob[!is.na(csz) & is.na(city), csz], 10))
em <- str_split_fixed(fcoalesce(lob$Email, ""), BR, 2)
lob[, `:=`(email = na_blank(strip(em[, 1])), phone = na_blank(strip(em[, 2])))]

# ---- one row per client ----
cl <- lob[, {
  e <- fcoalesce(Employers, "")
  e <- str_remove(e, "^(?i)<span[^>]*>Ceased Lobbying.*?</span>")
  p <- str_split(e, BR)[[1]]; p <- p[str_detect(p, "\\S")]
  if (!length(p)) list(entry = NA_character_) else list(entry = p)
}, by = .(row_id = seq_len(nrow(lob)))]
cl[, previously_represented := str_detect(fcoalesce(entry, ""), "previously represented")]
e <- str_remove_all(fcoalesce(cl$entry, ""), SPAN)
cl[, client := na_blank(strip(str_match(e, "^\\s*<b>(.*?)</b>")[, 2]))]
rest <- na_blank(strip(str_remove(str_remove(e, "^\\s*<b>.*?</b>"), "^\\s*,")))
# "street, City  ZIP": the city and ZIP follow the last comma
cz <- str_match(rest, "^(.*),\\s*([^,]*?)\\s+(\\S+)\\s*$")
# a few put a comma before the ZIP too: "street, City, ZIP"
cz2 <- str_match(rest, "^(.*),\\s*([^,]+?)\\s*,\\s*(\\d{5}(?:-?\\d{4})?)\\s*$")
use2 <- is.na(na_blank(cz[, 3])) & !is.na(cz2[, 1]); cz[use2, ] <- cz2[use2, ]
cl[, `:=`(client_street = na_blank(cz[, 2]), client_city = na_blank(cz[, 3]), client_zip = na_blank(cz[, 4]), client_address_raw = rest)]
cl[is.na(client_street) & !is.na(rest), client_street := rest]
cat("client entries", nrow(cl), "; with a client name", cl[!is.na(client), .N], "; lobbyists with no client",
    cl[is.na(entry), .N], "; entries with no name:", cl[!is.na(entry) & is.na(client), .N], "\n")
print(head(cl[!is.na(entry) & is.na(client), entry]))
cat("client addresses with no city/ZIP split:", cl[!is.na(rest) & is.na(client_city), .N], "\n")
print(head(rest[!is.na(rest) & is.na(cl$client_city)], 10))

# ---- clients page: state and phone ----
cf <- dir_ls(raw, regexp = "/Clients_.*\\.json$")
cp <- rbindlist(lapply(cf, function(f) { d <- fromJSON(f); if (!length(d)) return(NULL)
  d <- as.data.table(d); d[, session := str_match(path_file(f), "Clients_(.*)\\.json")[, 2]]; d }), fill = TRUE)
cl_lines <- lapply(str_split(cp$EmployerName, BR), function(x) str_squish(strip(x)))
cp[, cp_client := na_blank(vapply(cl_lines, `[`, "", 1))]
cp[, cp_csz := na_blank(vapply(cl_lines, function(x) { i <- grep("^Contact:", x); j <- if (length(i)) i[1] - 1L else length(x); if (j >= 2) x[j] else NA_character_ }, ""))]
cp[, client_phone := na_blank(str_remove(vapply(cl_lines, function(x) { i <- grep("^Contact:", x); if (length(i)) x[i[1]] else NA_character_ }, ""), "^Contact:\\s*"))]
# "City, ST ZIP" (2017, 2019, 2025, 2027) or "City ZIP" with no state (2021, 2023)
mm <- str_match(cp$cp_csz, "^(.*?),?(?:\\s+([A-Za-z]{2}))?\\s+(\\S+)\\s*$")
cp[, `:=`(cp_state = str_to_upper(na_blank(mm[, 3])), cp_zip = na_blank(mm[, 4]))]
nk <- function(s) str_to_upper(str_squish(s))
cp[, key := paste(session, nk(cp_client), fcoalesce(cp_zip, ""))]
cat("clients page rows", nrow(cp), "; keys with more than one state:", cp[, uniqueN(cp_state), by = key][V1 > 1, .N], "\n")
cpu <- cp[, .(client_state = cp_state[1], client_phone = client_phone[1]), by = key]

# ---- assemble ----
x <- cbind(lob[cl$row_id, .(session = page_session, lobbyist_id = LobbyistId, lobbyist_name_last_first = na_blank(unesc(FullNameLastFirst)),
                            lobbyist, lobbyist_status = na_blank(Status), lobbyist_revoked = Revoked, lobbyist_ceased_date = ceased_date,
                            lobbyist_street = street, lobbyist_city = city, lobbyist_state = state, lobbyist_zip = zip,
                            lobbyist_email = email, lobbyist_phone = phone)],
           cl[, .(client, previously_represented, client_address_raw, client_street, client_city, client_zip)])
x[, key := paste(session, nk(client), fcoalesce(client_zip, ""))]
x <- merge(x, cpu, by = "key", all.x = TRUE, sort = FALSE)[, key := NULL]
cat("rows with a client:", x[!is.na(client), .N], "; client state from the clients page:", x[!is.na(client_state), .N], "\n")
x[, session_type := fcase(str_detect(session, "Special"), "Special", str_detect(session, "Interim"), "Interim", default = "Regular")]
x[, year := str_extract(session, "\\d{4}")]
x[, `:=`(lobbyist_address_clean = memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))(lobbyist_street),
         lobbyist_city_clean = memo(function(v) normal_city(v, abbs = usps_city, states = c("NV", "DC"), na = invalid_city, na_rep = TRUE))(lobbyist_city),
         lobbyist_state_clean = normal_state(lobbyist_state, abbreviate = TRUE, na_rep = TRUE),
         lobbyist_zip_clean = normal_zip(lobbyist_zip, na_rep = TRUE),
         client_address_clean = memo(function(v) normal_address(v, abbs = usps_street, na_rep = TRUE))(client_street),
         client_city_clean = memo(function(v) normal_city(v, abbs = usps_city, states = c("NV", "DC"), na = invalid_city, na_rep = TRUE))(client_city),
         client_state_clean = normal_state(client_state, abbreviate = TRUE, na_rep = TRUE),
         client_zip_clean = normal_zip(client_zip, na_rep = TRUE))]
for (p in c("lobbyist", "client")) cat(p, "zip valid:", round(mean(na.omit(x[[paste0(p, "_zip_clean")]]) %in% valid_zip), 4),
  " city valid:", round(mean(na.omit(x[[paste0(p, "_city_clean")]]) %in% c(valid_city, extra_city)), 4), "\n")
SRC <- setdiff(names(x), grep("_clean$", names(x), value = TRUE))
x[, dupe_flag := duplicated(x, by = SRC) | duplicated(x, by = SRC, fromLast = TRUE)]
x[, na_flag := is.na(lobbyist) | is.na(client)]
cat("dupe_flag", sum(x$dupe_flag), " na_flag", sum(x$na_flag), "\n")
print(x[, .(rows = .N, lobbyists = uniqueN(lobbyist_id), clients = uniqueN(nk(client)), previously = sum(previously_represented),
            ceased = sum(!is.na(lobbyist_ceased_date)), client_state = sum(!is.na(client_state))), keyby = .(year, session)])
print(x[, .N, keyby = lobbyist_status])
COLS <- c("year", "session", "session_type", "lobbyist_id", "lobbyist_name_last_first", "lobbyist", "lobbyist_status",
          "lobbyist_revoked", "lobbyist_ceased_date", "lobbyist_street", "lobbyist_city", "lobbyist_state", "lobbyist_zip",
          "lobbyist_email", "lobbyist_phone", "client", "previously_represented", "client_address_raw", "client_street",
          "client_city", "client_state", "client_zip", "client_phone", "lobbyist_address_clean", "lobbyist_city_clean",
          "lobbyist_state_clean", "lobbyist_zip_clean", "client_address_clean", "client_city_clean", "client_state_clean",
          "client_zip_clean", "dupe_flag", "na_flag")
stopifnot(setequal(COLS, names(x)))
setorder(x, year, session, lobbyist_name_last_first, client, na.last = TRUE)
f <- path(out_dir, sprintf("nv_lobby_reg_%s-%s.csv", min(x$year), max(x$year)))
fwrite(x[, ..COLS], f, na = "")
cat("wrote", f, nrow(x), "rows,", length(COLS), "columns\n")
