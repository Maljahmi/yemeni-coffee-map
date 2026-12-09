# CBSA helpers for the first-cafe check

# county FIPS for stores without a point, from their state and ZIP
county_by_zip <- function(stores, zip_county) {
  i <- match(paste(stores$state, stores$zip), paste(zip_county$state, zip_county$zip))
  zip_county$county_fips[i]
}

# stores that count as events: open or closed (a closed store still opened), never coming soon
cbsa_events <- function(j) j[j$status %in% c("open", "closed") & !is.na(j$cbsa), ]

# first-cafe window per CBSA
first_cafe_windows <- function(j) {
  ev <- cbsa_events(j)
  ev |>
    dplyr::group_by(cbsa, cbsa_title) |>
    dplyr::summarise(
      n = dplyr::n(), first_upper = min(as.Date(date_upper)),
      contenders = sum(as.Date(date_lower) <= first_upper),
      first_conf = paste(sort(unique(date_confidence[as.Date(date_lower) <= first_upper])), collapse = "/"),
      first_year_lo = format(max(min(as.Date(date_lower)), as.Date("1900-01-01")), "%Y"),
      first_year_hi = format(first_upper, "%Y"), .groups = "drop") |>
    dplyr::mutate(year_span = as.integer(first_year_hi) - as.integer(first_year_lo))
}

# CBSAs whose only stores are coming soon: censored, not events
censored_cbsas <- function(j) {
  j <- j[!is.na(j$cbsa), ]
  by <- split(j, j$cbsa)
  keep <- vapply(by, function(x) !any(x$status %in% c("open", "closed")) && any(x$status == "coming_soon"), logical(1))
  out <- lapply(by[keep], function(x) tibble::tibble(cbsa = x$cbsa[1], cbsa_title = x$cbsa_title[1],
                                                     coming_soon_stores = nrow(x)))
  if (length(out)) dplyr::bind_rows(out) else tibble::tibble(cbsa = character(), cbsa_title = character(), coming_soon_stores = integer())
}
