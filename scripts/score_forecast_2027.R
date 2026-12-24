# Idea 1: score the frozen 2027 forecast against a later cafe file
# usage: Rscript scripts/score_forecast_2027.R LATER_CAFES.csv [OUT_DIR]
#   env RAW_DIR = folder holding census/ and geo/ raw downloads (the delineation and county shapes)

suppressPackageStartupMessages({library(dplyr); library(readr); library(tibble)})

score_year <- 2027L
n_score_draws <- 100L
score_seed <- 2027L
snapshot_cutoff <- as.Date("2026-11-19")   # no scored area had a counted store at the snapshot
fetch_window <- as.Date(c("2028-03-31", "2028-06-30"))

# uniform date inside each store window, as in the models (R/model_panel.R)
draw_dates <- function(lo, hi, seed) {
  set.seed(seed)
  as.Date(as.numeric(lo) + floor(stats::runif(length(lo)) * (as.numeric(hi) - as.numeric(lo) + 1)), origin = "1970-01-01")
}

# rank-based AUC
auc_score <- function(y, p) {
  n1 <- sum(y == 1); n0 <- length(y) - n1
  if (n1 == 0 || n0 == 0) return(NA_real_)
  (sum(rank(p)[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}

# stores: cbsa_code, existing (opened, placed), tracked (cafe of a chain), chain_label, lo, hi
# one row per area: share of draws with the first counted store in the year, and certain/possible by bounds
score_areas <- function(forecast, stores, year = score_year, chains = NULL, n_draws = n_score_draws, seed = score_seed) {
  s <- stores[stores$existing & stores$tracked & !is.na(stores$cbsa_code) & stores$cbsa_code %in% forecast$cbsa_code, ]
  if (!is.null(chains)) s <- s[s$chain_label %in% chains, ]
  # these areas had no counted store at the snapshot, so a window reaching back before it is cut there
  s$lo <- dplyr::if_else(s$hi >= snapshot_cutoff & s$lo < snapshot_cutoff, snapshot_cutoff, s$lo)
  y0 <- as.Date(sprintf("%d-01-01", year)); y1 <- as.Date(sprintf("%d-12-31", year))
  a <- tibble(cbsa_code = forecast$cbsa_code)
  # bounds: earliest and latest possible first-store date
  b <- if (nrow(s)) {
    s |> group_by(cbsa_code) |> summarise(first_lo = min(lo), first_hi = min(hi), n_stores = n(), .groups = "drop")
  } else tibble(cbsa_code = character(), first_lo = as.Date(character()), first_hi = as.Date(character()), n_stores = integer())
  a <- left_join(a, b, by = "cbsa_code")
  a$n_stores <- coalesce(a$n_stores, 0L)
  a$opened_before_year <- !is.na(a$first_hi) & a$first_hi < y0
  a$certain <- !is.na(a$first_lo) & a$first_lo >= y0 & a$first_hi <= y1
  a$possible <- !is.na(a$first_lo) & a$first_lo <= y1 & a$first_hi >= y0
  # draws: first date per area in each draw
  hit <- matrix(FALSE, nrow(a), n_draws)
  for (d in seq_len(n_draws)) {
    dd <- draw_dates(s$lo, s$hi, seed + d)
    f <- if (nrow(s)) tapply(as.numeric(dd), s$cbsa_code, min) else numeric()
    fd <- as.Date(unname(f[a$cbsa_code]), origin = "1970-01-01")
    hit[, d] <- !is.na(fd) & fd >= y0 & fd <= y1
  }
  a$hit_share <- rowMeans(hit)
  attr(a, "hit_matrix") <- hit
  a
}

# hits in each method's top k, and descriptive context
score_forecast <- function(forecast, stores, year = score_year, chains = NULL, k = 20L,
                           n_draws = n_score_draws, seed = score_seed) {
  a <- score_areas(forecast, stores, year, chains, n_draws, seed)
  hit <- attr(a, "hit_matrix")
  f <- forecast[match(a$cbsa_code, forecast$cbsa_code), ]
  top <- list(hazard_logit = f$logit_rank <= k, boosted_trees = f$trees_rank <= k, ancestry_baseline = f$ancestry_rank <= k)
  scores <- list(hazard_logit = f$logit_score, boosted_trees = f$trees_score, ancestry_baseline = f$ancestry_other_arab)
  q <- function(x) unname(stats::quantile(x, c(.025, .975)))
  rows <- lapply(names(top), function(m) {
    t <- top[[m]]
    per_draw <- colSums(hit[t, , drop = FALSE])
    ex_announced <- colSums(hit[t & !f$coming_soon_flag, , drop = FALSE])
    auc <- apply(hit, 2, function(h) auc_score(as.integer(h), scores[[m]]))
    tibble(method = m, areas_in_top = sum(t),
           hits_median = stats::median(per_draw), hits_lo = q(per_draw)[1], hits_hi = q(per_draw)[2],
           hits_certain = sum(a$certain[t]), hits_possible = sum(a$possible[t]),
           opened_before_year = sum(a$opened_before_year[t]),
           hits_median_excluding_announced = stats::median(ex_announced),
           auc_all_areas_median = stats::median(auc, na.rm = TRUE))
  })
  # model against baseline: areas in exactly one top list, split by whether the area is a hit (hit = first store in the year in at least half the draws)
  hm <- rowMeans(hit) >= 0.5
  paired <- bind_rows(lapply(c("hazard_logit", "boosted_trees"), function(m) {
    b <- sum(hm & top[[m]] & !top$ancestry_baseline); cc <- sum(hm & !top[[m]] & top$ancestry_baseline)
    tibble(model = m, model_only_hits = b, baseline_only_hits = cc, both_hits = sum(hm & top[[m]] & top$ancestry_baseline),
           p_sign_two_sided = if (b + cc > 0) stats::binom.test(b, b + cc, 0.5)$p.value else NA_real_)
  }))
  paired$p_holm <- stats::p.adjust(paired$p_sign_two_sided, method = "holm")
  paired$read <- dplyr::case_when(
    is.na(paired$p_sign_two_sided) ~ "no areas in one list only",
    paired$p_sign_two_sided < 0.05 & paired$model_only_hits > paired$baseline_only_hits ~ "better than baseline",
    paired$p_sign_two_sided < 0.05 ~ "worse than baseline",
    TRUE ~ "not distinguishable (not evidence of equality)")
  paired$areas_in_one_list_each <- vapply(paired$model, function(m) sum(top[[m]] & !top$ancestry_baseline), numeric(1))
  ev <- colSums(hit)
  ctx <- tibble(areas = nrow(a), events_median = stats::median(ev), events_lo = q(ev)[1], events_hi = q(ev)[2],
                events_certain = sum(a$certain), events_possible = sum(a$possible),
                opened_before_year_all = sum(a$opened_before_year),
                expected_hits_if_random = k * stats::median(ev) / nrow(a))
  list(methods = bind_rows(rows), paired = paired, context = ctx, areas = cbind(forecast[match(a$cbsa_code, forecast$cbsa_code),
         c("cbsa_code", "cbsa_name", "logit_rank", "trees_rank", "ancestry_rank", "coming_soon_flag")], a[, -1]))
}

# the later file must hold the seven tracked chains and current locator pages fetched in the scoring window
check_later_file <- function(later, chains, window = fetch_window) {
  miss <- setdiff(chains, unique(later$chain))
  if (length(miss)) stop("chain labels missing from the later file (renamed? publish an alias rule first): ", paste(miss, collapse = ", "))
  live <- later[later$status %in% c("open", "coming_soon") & !is.na(later$chain), ]
  f <- as.Date(substr(live$fetched_at, 1, 10))
  share <- mean(!is.na(f) & f >= window[1] & f <= window[2])
  if (share < 0.8) stop(sprintf("only %.0f%% of open or coming-soon chain rows were fetched from %s to %s", 100 * share, window[1], window[2]))
  invisible(share)
}

# stores table from a cafe file, using the frozen geography code
build_stores <- function(cafes_path, raw_dir = Sys.getenv("RAW_DIR", file.path("data", "raw"))) {
  for (f in c("acs_build.R", "cbsa_assign.R", "model_geo.R")) source(file.path("R", f))
  suppressPackageStartupMessages(library(sf))
  cafes <- read_csv(cafes_path, show_col_types = FALSE, col_types = cols(zip = "c", .default = col_guess()))
  if ("opening_date" %in% names(cafes)) {   # an exact opening date, when the file has one, replaces the window
    od <- as.character(cafes$opening_date)
    cafes$date_lower <- ifelse(!is.na(od), od, as.character(cafes$date_lower))
    cafes$date_upper <- ifelse(!is.na(od), od, as.character(cafes$date_upper))
  }
  deli <- list.files(file.path(raw_dir, "census", "geo"), pattern = "\\.xlsx$", full.names = TRUE)
  stopifnot(length(deli) == 1)
  geo <- model_geo(cafes, model_metro_counties(deli), file.path(raw_dir, "geo", "cb_2023_county", "cb_2023_us_county_500k.shp"),
                   file.path("data", "manual", "zip_county.csv"))
  model_stores(cafes, geo)
}

main <- function(args) {
  stopifnot(length(args) >= 1)
  out <- if (length(args) >= 2) args[2] else file.path("output", "forecast_2027_score")
  dir.create(out, showWarnings = FALSE, recursive = TRUE)
  forecast <- read_csv(file.path("release", "forecast-2027", "forecast_2027_all_areas.csv"),
                       col_types = cols(cbsa_code = "c", .default = col_guess()), show_col_types = FALSE)
  chains <- read_csv(file.path("release", "forecast-2027", "tracked_chains.csv"), show_col_types = FALSE)$tracked_chain
  later <- read_csv(args[1], show_col_types = FALSE, col_types = cols(.default = "c"))
  check_later_file(later, chains)
  stores <- build_stores(args[1])
  cat("stores:", nrow(stores), " tracked cafes:", sum(stores$tracked), " placed in a metro area:", sum(stores$existing & !is.na(stores$cbsa_code)), "\n")
  unplaced <- stores[stores$tracked & stores$status %in% c("open", "closed") & !stores$placed, c("cafe_id", "name", "status")]
  if (nrow(unplaced)) { print(as.data.frame(unplaced)); stop("tracked stores without a map point or a ZIP-county match; geocode them first (see README)") }
  cat("tracked stores placed outside every metro area (ignored):", sum(stores$tracked & stores$existing & is.na(stores$cbsa_code)), "\n")
  new_chains <- setdiff(unique(stores$chain_label[stores$tracked]), chains)
  cat("chains in the later file that are not on the frozen list:", if (length(new_chains)) paste(new_chains, collapse = ", ") else "none", "\n")
  prim <- score_forecast(forecast, stores, chains = chains)
  sens <- score_forecast(forecast, stores, chains = NULL)
  write_csv(prim$methods, file.path(out, "score_primary_methods.csv"))
  write_csv(prim$context, file.path(out, "score_primary_context.csv"))
  write_csv(prim$paired, file.path(out, "score_primary_paired.csv"))
  write_csv(prim$areas, file.path(out, "score_primary_areas.csv"))
  write_csv(sens$methods, file.path(out, "score_sensitivity_new_chains_methods.csv"))
  cat("\nPrimary (frozen chain list), hits in the 2027 top 20:\n"); print(as.data.frame(prim$methods), digits = 3)
  cat("\nModel against baseline (areas in one top list only):\n"); print(as.data.frame(prim$paired), digits = 3)
  cat("\nContext:\n"); print(as.data.frame(prim$context), digits = 3)
  cat("\nSensitivity (any chain label in the later file):\n"); print(as.data.frame(sens$methods[, 1:7]), digits = 3)
  invisible(prim)
}

if (sys.nframe() == 0L && !interactive()) main(commandArgs(trailingOnly = TRUE))
