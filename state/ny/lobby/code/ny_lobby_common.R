# Shared code for the New York lobbying builds (ny_lob_reg.R, ...), December 2026.
# Address cleaning as in the campaign finance builds: campfin normal_address / normal_zip / normal_state /
# normal_city, then a city swap against campfin's zipcodes where the normalized city is an abbreviation of, or one
# letter from, the ZIP code's city.
suppressPackageStartupMessages({
  library(data.table); library(jsonlite); library(campfin); library(stringr); library(fs); library(here)
})
na_blank <- function(v) { v <- str_squish(v); v[!is.na(v) & v == ""] <- NA_character_; v }

# "STREET<BR/>[STREET 2<BR/>]CITY, ST ZIP" -> street, city, state, ZIP. A last line that isn't "CITY, ST ZIP"
# (foreign addresses: "TORONTO, ON M5R 2A5" does match; "ZUG, ZUG 0000" does not) keeps its city part before the
# comma and leaves state and ZIP missing.
split_addr <- function(a) {
  a <- fcoalesce(a, "")
  parts <- strsplit(a, "<BR/>", fixed = TRUE)
  last <- vapply(parts, function(p) if (length(p)) p[length(p)] else "", "")
  street <- vapply(parts, function(p) if (length(p) > 1) paste(p[-length(p)], collapse = " ") else "", "")
  m <- str_match(last, "^(.*),\\s*([A-Z]{2})\\s+(\\S.*)$")
  city <- fifelse(!is.na(m[, 1]), m[, 2], str_remove(last, ",.*$"))
  data.table(street = na_blank(street), city = na_blank(city), state = na_blank(m[, 3]), zip = na_blank(m[, 4]))
}

zc <- as.data.table(zipcodes)
cache <- new.env()
memo <- function(name, keys, fun) {
  tab <- cache[[name]]
  u <- unique(keys); u <- u[!is.na(u)]
  new <- if (is.null(tab)) u else setdiff(u, tab$k)
  if (length(new)) { tab <- rbind(tab, data.table(k = new, val = fun(new))); setkey(tab, k); cache[[name]] <- tab }
  if (is.null(tab)) return(rep(NA_character_, length(keys)))
  tab[J(keys), val, on = "k"]
}
norm_address <- function(a) memo("addr", a, function(u) normal_address(u, abbs = usps_street, na_rep = TRUE))
norm_zip <- function(z) memo("zip", z, function(u) normal_zip(u, na_rep = TRUE))
norm_state <- function(s) memo("state", s, function(u) normal_state(u, abbreviate = TRUE, na_rep = TRUE, valid = valid_state))
norm_city <- function(c) memo("city", c, function(u) normal_city(u, abbs = usps_city, states = c("NY", "DC", "NEW YORK"),
                                                                 na = invalid_city, na_rep = TRUE))
city_swap <- function(city_norm, state_norm, zip_norm) {
  q <- data.table(city_norm, state_norm, zip_norm)
  k <- unique(q)[!is.na(city_norm)]
  k <- merge(k, zc[, .(state_norm = state, zip_norm = zip, city_match = city)], by = c("state_norm", "zip_norm"),
             all.x = TRUE, allow.cartesian = TRUE)
  k[, swap := fifelse(!is.na(city_match) & (is_abbrev(city_norm, city_match) | str_dist(city_norm, city_match) == 1),
                      city_match, city_norm)]
  k <- k[, .(swap = swap[1]), by = .(city_norm, state_norm, zip_norm)]
  k[q, swap, on = c("city_norm", "state_norm", "zip_norm")]
}
# <prefix>_addr_clean, _city_clean, _state_clean, _zip_clean from <prefix>_addr, _city, _state, _zip
clean_addr <- function(x, prefix) {
  g <- function(s) x[[paste0(prefix, "_", s)]]
  set(x, j = paste0(prefix, "_addr_clean"), value = norm_address(g("addr")))
  z <- norm_zip(g("zip")); s <- norm_state(g("state"))
  set(x, j = paste0(prefix, "_zip_clean"), value = z)
  set(x, j = paste0(prefix, "_state_clean"), value = s)
  set(x, j = paste0(prefix, "_city_clean"), value = city_swap(norm_city(g("city")), s, z))
  invisible(x)
}
