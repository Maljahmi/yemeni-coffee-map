# Idea 1: dates, store-based features and the person-period panel

model_years <- 2017:2026
model_features <- c("log_arab_other", "log_yemeni", "log_college", "log_exposure", "franchise")

# one date per store: uniform draw inside the window, or a deterministic bracket
model_dates <- function(stores, scenario = c("draw", "earliest", "latest", "midpoint"), seed = 1L) {
  scenario <- match.arg(scenario)
  lo <- as.numeric(stores$lo); hi <- as.numeric(stores$hi)
  d <- switch(scenario,
    draw = { set.seed(seed); lo + floor(stats::runif(length(lo)) * (hi - lo + 1)) },
    earliest = lo, latest = hi, midpoint = floor((lo + hi) / 2))
  as.Date(d, origin = "1970-01-01")
}

# exposure and franchise terms for every metro CBSA and year, from stores dated before January 1 of that year
model_store_terms <- function(stores, dates, geo, years = model_years, h_km = 100, radius_km = 300) {
  ex <- which(stores$existing)
  cut <- as.Date(paste0(years, "-01-01"))
  X <- outer(as.numeric(dates[ex]), as.numeric(cut), "<") * 1
  D <- geo$dist[, stores$cafe_id[ex], drop = FALSE]
  exposure <- exp(-D / (h_km * 1000)) %*% X
  franchise <- matrix(0, nrow(D), length(years))
  lab <- stores$chain_label[ex]
  for (cl in unique(lab[stores$tracked[ex]])) {
    k <- which(lab == cl & stores$tracked[ex])
    franchise <- franchise + ((D[, k, drop = FALSE] <= radius_km * 1000) %*% X[k, , drop = FALSE] > 0)
  }
  tibble::tibble(cbsa_code = rep(rownames(D), times = length(years)), year = rep(years, each = nrow(D)),
                 exposure = as.vector(exposure), franchise = as.vector(franchise))
}

# ACS predictors lagged to t-1 (end year t-1; the newest window is reused when t-1 is past the data)
model_acs_lag <- function(acs, grid) {
  last <- max(acs$end_year)
  key <- paste(acs$cbsa_code, acs$end_year)
  i <- match(paste(grid$cbsa_code, pmin(grid$year - 1L, last)), key)
  tibble::tibble(
    acs_end_year = acs$end_year[i],
    log_arab_other = log1p(acs$arab_other[i]), log_yemeni = log1p(acs$yemeni_est[i]),
    log_college = log1p(acs$college_enrolled[i]), log_pop = log1p(acs$pop_total[i]),
    acs_carried = acs$carried_forward[i] | (grid$year - 1L > last), ct_approx = acs$ct_approx[i])
}

# feature grid: every metro CBSA by year
model_feature_grid <- function(stores, dates, geo, acs, years = model_years, ...) {
  g <- model_store_terms(stores, dates, geo, years, ...)
  g <- dplyr::bind_cols(g, model_acs_lag(acs, g))
  g$log_exposure <- log1p(g$exposure)
  g
}

# first-event dates per CBSA, status and risk-set rows
# outcome "tracked": first tracked-chain store; "any": first store of any kind
model_panel <- function(stores, dates, geo, acs, years = model_years, outcome = c("tracked", "any"),
                        drop_ct = FALSE, ...) {
  outcome <- match.arg(outcome)
  grid <- model_feature_grid(stores, dates, geo, acs, years, ...)
  ev_set <- stores$existing & !is.na(stores$cbsa_code) & (outcome == "any" | stores$tracked)
  cs_set <- stores$coming_soon & !is.na(stores$cbsa_code) & (outcome == "any" | stores$tracked)

  first <- tibble::tibble(cbsa_code = stores$cbsa_code[ev_set], d = dates[ev_set]) |>
    dplyr::group_by(cbsa_code) |>
    dplyr::summarise(event_date = min(d), n_event_stores = dplyr::n(), .groups = "drop")
  st <- tibble::tibble(cbsa_code = geo$cbsa$cbsa_code, cbsa_title = geo$cbsa$cbsa_title) |>
    dplyr::left_join(first, by = "cbsa_code") |>
    dplyr::mutate(
      n_event_stores = dplyr::coalesce(n_event_stores, 0L),
      n_coming_soon = as.integer(table(factor(stores$cbsa_code[cs_set], levels = cbsa_code))),
      event_year = as.integer(format(event_date, "%Y")),
      status = dplyr::case_when(
        !is.na(event_year) & event_year < min(years) ~ "prevalent",
        !is.na(event_year) ~ "event",
        n_coming_soon > 0 ~ "censored",
        TRUE ~ "no_event"),
      last_year = dplyr::case_when(
        status == "event" ~ event_year, status == "censored" ~ max(years) - 1L,
        status == "no_event" ~ max(years), TRUE ~ NA_integer_))
  ct <- unique(grid$cbsa_code[grid$ct_approx %in% TRUE])
  if (drop_ct) st$status[st$cbsa_code %in% ct] <- "dropped_ct"

  keep <- dplyr::filter(st, !is.na(last_year), status != "dropped_ct")
  p <- grid |>
    dplyr::inner_join(keep[c("cbsa_code", "event_year", "last_year")], by = "cbsa_code") |>
    dplyr::filter(year <= last_year) |>
    dplyr::mutate(event = as.integer(!is.na(event_year) & year == event_year)) |>
    dplyr::select(-event_year, -last_year)
  attr(p, "cbsa_status") <- st
  p
}
