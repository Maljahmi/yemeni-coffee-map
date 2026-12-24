# Idea 1: rebuild the 2027 forecast from the frozen files and write the release table
# usage: Rscript scripts/idea1_forecast_2027.R   (env RAW_DIR = folder holding census/ and geo/ raw downloads)

suppressPackageStartupMessages({library(dplyr); library(readr); library(tibble); library(sf)})
raw <- Sys.getenv("RAW_DIR", file.path("data", "raw"))
for (f in c("acs_build.R", "cbsa_assign.R", "model_geo.R", "model_panel.R", "model_fit.R")) source(file.path("R", f))

# frozen inputs
cafes <- read_csv("data/clean/yemeni_cafes.csv", show_col_types = FALSE)
acs <- read_csv("data/clean/acs_cbsa_year.csv", col_types = cols(cbsa_code = "c", .default = col_guess()), show_col_types = FALSE)
deli <- list.files(file.path(raw, "census", "geo"), pattern = "\\.xlsx$", full.names = TRUE)
stopifnot(length(deli) == 1)
geo <- model_geo(cafes, model_metro_counties(deli), file.path(raw, "geo", "cb_2023_county", "cb_2023_us_county_500k.shp"),
                 "data/manual/zip_county.csv")
stores <- model_stores(cafes, geo)

# one draw: dates, panel, 2027 scores from models fitted through 2026 (same seeds as model_run_draw)
one_draw <- function(id) {
  dates <- model_dates(stores, "draw", seed = 1000L + id)
  panel <- model_panel(stores, dates, geo, acs)
  st <- attr(panel, "cbsa_status")
  g <- model_feature_grid(stores, dates, geo, acs, years = 2027L)
  g <- g[g$cbsa_code %in% st$cbsa_code[st$status %in% c("no_event", "censored")], ]
  g$coming_soon <- st$status[match(g$cbsa_code, st$cbsa_code)] == "censored"
  list(fc = tibble(draw = id, cbsa_code = g$cbsa_code, coming_soon = g$coming_soon,
                   glm = model_predict(fit_glm(panel), g), xgb = model_predict(fit_xgb(panel, seed = id), g)),
       lag_ok = all(g$acs_end_year <= 2025), feat = g[, c("cbsa_code", "acs_end_year")])
}
runs <- lapply(1:100, one_draw)
f <- bind_rows(lapply(runs, `[[`, "fc"))
stopifnot(all(vapply(runs, `[[`, logical(1), "lag_ok")))

# per-area summary across draws; rank on the mean score
f <- f |> group_by(draw) |>
  mutate(in20_glm = rank(-glm, ties.method = "first") <= 20, in20_xgb = rank(-xgb, ties.method = "first") <= 20) |> ungroup()
out <- f |> group_by(cbsa_code) |>
  summarise(logit_score = mean(glm), trees_score = mean(xgb), logit_top20_share = mean(in20_glm),
            trees_top20_share = mean(in20_xgb), coming_soon = any(coming_soon), n_draws = n(), .groups = "drop")
a <- acs[acs$end_year == max(acs$end_year), c("cbsa_code", "arab_other")]
ct <- acs |> group_by(cbsa_code) |> summarise(connecticut = any(ct_approx %in% TRUE), .groups = "drop")
out <- out |> left_join(geo$cbsa, by = "cbsa_code") |> left_join(a, by = "cbsa_code") |> left_join(ct, by = "cbsa_code")
out$logit_rank <- rank(-out$logit_score, ties.method = "first")
out$trees_rank <- rank(-out$trees_score, ties.method = "first")
out$ancestry_rank <- rank(-out$arab_other, ties.method = "min")
out <- out[order(out$logit_rank), ]

# open independent (non-chain) venues already in each area, which the outcome does not count
ind <- stores[stores$existing & !stores$tracked & stores$status == "open" & !is.na(stores$cbsa_code), ]
out$independent_venues_open <- as.integer(table(factor(ind$cbsa_code, levels = out$cbsa_code)))

# release files
dir <- Sys.getenv("OUT_DIR", file.path("release", "forecast-2027"))
dir.create(dir, showWarnings = FALSE, recursive = TRUE)
rel <- out |> transmute(cbsa_code, cbsa_name = cbsa_title,
  logit_score = round(logit_score, 6), logit_rank, trees_score = round(trees_score, 6), trees_rank,
  ancestry_other_arab = arab_other, ancestry_rank, logit_top20_share, trees_top20_share,
  connecticut_flag = connecticut, coming_soon_flag = coming_soon, independent_venues_open)
write_csv(rel, file.path(dir, "forecast_2027_all_areas.csv"))
top <- bind_rows(
  rel |> filter(logit_rank <= 20) |> arrange(logit_rank) |> transmute(method = "hazard_logit", rank = logit_rank, score = logit_score, cbsa_code, cbsa_name, connecticut_flag, coming_soon_flag, independent_venues_open),
  rel |> filter(trees_rank <= 20) |> arrange(trees_rank) |> transmute(method = "boosted_trees", rank = trees_rank, score = trees_score, cbsa_code, cbsa_name, connecticut_flag, coming_soon_flag, independent_venues_open),
  rel |> filter(ancestry_rank <= 20) |> arrange(ancestry_rank) |> transmute(method = "ancestry_baseline", rank = ancestry_rank, score = ancestry_other_arab, cbsa_code, cbsa_name, connecticut_flag, coming_soon_flag, independent_venues_open))
write_csv(top, file.path(dir, "forecast_2027_top20_by_method.csv"))
chains <- sort(unique(stores$chain_label[stores$tracked]))
write_csv(tibble(tracked_chain = chains), file.path(dir, "tracked_chains.csv"))
cat("areas:", nrow(rel), " draws per area:", unique(out$n_draws), " top-20 rows:", nrow(top), " chains:", chains, "\n")
