# acs 5-year county tables: ancestry and school enrollment
acs_table_vars <- list(
  B04006 = c(pop_total = "001", arab_total = "006", arab_other = "015"),
  B14001 = c(univ_3plus = "001", college_ug = "008", college_grad = "009")
)

acs_county_url <- function(year, table) {
  v <- acs_table_vars[[table]]
  get <- paste(c("NAME", paste0(table, "_", rep(v, each = 2), c("E", "M"))), collapse = ",")
  sprintf("https://api.census.gov/data/%d/acs/acs5?get=%s&for=county:*", year, get)
}

# census sentinel codes become NA; -555555555 (controlled estimate) is a zero margin
acs_clean_num <- function(x, moe = FALSE) {
  x <- suppressWarnings(as.numeric(x))
  controlled <- !is.na(x) & x == -555555555
  x[!is.na(x) & x <= -111111111] <- NA_real_
  if (moe) x[controlled] <- 0
  x
}

acs_fetch_county <- function(year, table, offline = FALSE) {
  m <- census_get(acs_county_url(year, table), subdir = "census/county", offline = offline)
  v <- acs_table_vars[[table]]
  out <- tibble::tibble(end_year = year, geoid = paste0(m[, "state"], m[, "county"]), name = m[, "NAME"])
  for (nm in names(v)) {
    out[[nm]] <- acs_clean_num(m[, paste0(table, "_", v[[nm]], "E")])
    out[[paste0(nm, "_moe")]] <- acs_clean_num(m[, paste0(table, "_", v[[nm]], "M")], moe = TRUE)
  }
  out
}
