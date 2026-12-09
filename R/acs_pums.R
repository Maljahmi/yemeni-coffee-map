# acs 5-year pums, filtered to Yemeni ancestry (ANC1P or ANC2P = 435) on the server
yemeni_code <- "435"

# state and puma variable names differ by vintage
acs_pums_geo_vars <- function(year) {
  if (year <= 2021) c("ST", "PUMA")
  else if (year == 2022) c("ST", "PUMA10", "PUMA20")
  else c("STATE", "PUMA")
}

acs_pums_url <- function(year, filter_var, half) {
  reps <- paste0("PWGTP", if (half == 1) 1:40 else 41:80)
  vars <- if (half == 1) c("SERIALNO", "SPORDER", acs_pums_geo_vars(year), "ANC1P", "ANC2P", "PWGTP", reps)
          else c("SERIALNO", "SPORDER", reps)
  sprintf("https://api.census.gov/data/%d/acs/acs5/pums?get=%s&%s=%s",
          year, paste(vars, collapse = ","), filter_var, yemeni_code)
}

acs_pums_part <- function(year, filter_var, offline = FALSE) {
  parts <- lapply(1:2, function(h) {
    m <- census_get(acs_pums_url(year, filter_var, h), subdir = "census/pums", offline = offline)
    m <- m[, !duplicated(colnames(m)), drop = FALSE]  # api repeats the filter column
    if (h == 2) m <- m[, colnames(m) != filter_var, drop = FALSE]
    tibble::as_tibble(as.data.frame(m, stringsAsFactors = FALSE))
  })
  dplyr::inner_join(parts[[1]], parts[[2]], by = c("SERIALNO", "SPORDER"))
}

# union of the ANC1P and ANC2P filters, one row per person
acs_fetch_pums <- function(year, offline = FALSE) {
  d <- dplyr::bind_rows(acs_pums_part(year, "ANC1P", offline), acs_pums_part(year, "ANC2P", offline))
  d <- dplyr::distinct(d, SERIALNO, SPORDER, .keep_all = TRUE)
  geo <- acs_pums_geo_vars(year)
  d |>
    dplyr::mutate(end_year = year,
                  state = formatC(as.integer(.data[[geo[1]]]), width = 2, flag = "0"),
                  dplyr::across(dplyr::starts_with("PWGTP"), as.numeric))
}

# one puma code and its vintage per person
acs_pums_normalize <- function(d, year) {
  if (year == 2022) {
    p10 <- d$PUMA10; p20 <- d$PUMA20
    has10 <- !is.na(suppressWarnings(as.integer(p10))) & suppressWarnings(as.integer(p10)) > 0  # -0009 marks n/a
    d$vintage <- ifelse(has10, "2010", "2020")
    d$puma <- ifelse(has10, p10, p20)
  } else {
    d$vintage <- if (year <= 2021) "2010" else "2020"
    d$puma <- d$PUMA
  }
  d$puma <- formatC(as.integer(d$puma), width = 5, flag = "0")
  d
}

# weighted counts and replicate-weight margins by cbsa for one set of person rows
yemeni_by_cbsa <- function(pums, shares, deli) {
  wcols <- c("PWGTP", paste0("PWGTP", 1:80))
  split_flag <- shares |>
    dplyr::group_by(vintage, state, puma) |>
    dplyr::mutate(split_puma = max(share) < 0.999) |>
    dplyr::ungroup()
  d <- pums |>
    dplyr::inner_join(split_flag, by = c("vintage", "state", "puma"), relationship = "many-to-many") |>
    dplyr::left_join(dplyr::distinct(deli, geoid, cbsa_code), by = "geoid")
  lost <- d |>
    dplyr::group_by(end_year) |>
    dplyr::summarise(est_all = sum(PWGTP * share), est_non_cbsa = sum(PWGTP * share * is.na(cbsa_code)), .groups = "drop")
  d <- dplyr::filter(d, !is.na(cbsa_code))
  W <- as.matrix(d[, wcols]) * d$share
  key <- paste(d$end_year, d$cbsa_code, sep = "|")
  S <- rowsum(W, key)
  est <- S[, "PWGTP"]
  reps <- S[, paste0("PWGTP", 1:80), drop = FALSE]
  moe <- 1.645 * sqrt(4 / 80 * rowSums((reps - est)^2))
  meta <- d |>
    dplyr::mutate(key = key) |>
    dplyr::group_by(key) |>
    dplyr::summarise(yemeni_n_sample = dplyr::n_distinct(paste(SERIALNO, SPORDER)),
                     yemeni_share_split_puma = sum(PWGTP * share * split_puma) / sum(PWGTP * share),
                     .groups = "drop")
  out <- tibble::tibble(key = rownames(S), yemeni_est = unname(est), yemeni_moe = unname(moe)) |>
    dplyr::left_join(meta, by = "key") |>
    tidyr::separate(key, c("end_year", "cbsa_code"), sep = "[|]") |>
    dplyr::mutate(end_year = as.integer(end_year))
  attr(out, "lost") <- lost
  out
}

# all end years in one table with a common set of columns
acs_pums_all <- function(years) {
  keep <- c("end_year", "state", "vintage", "puma", "SERIALNO", "SPORDER", "PWGTP", paste0("PWGTP", 1:80))
  purrr::map(years, function(y) dplyr::select(acs_pums_normalize(acs_fetch_pums(y), y), dplyr::all_of(keep))) |>
    dplyr::bind_rows()
}
