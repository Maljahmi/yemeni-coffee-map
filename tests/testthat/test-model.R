for (f in c("acs_build.R", "cbsa_assign.R", "model_geo.R", "model_panel.R", "model_fit.R", "model_run.R")) {
  source(here::here("R", f))
}

cafes_file <- here::here("data", "clean", "yemeni_cafes.csv")
acs_file <- here::here("data", "clean", "acs_cbsa_year.csv")
deli_file <- list.files(here::here("data", "raw", "census", "geo"), "xlsx$", full.names = TRUE)
shp_file <- here::here("data", "raw", "geo", "cb_2023_county", "cb_2023_us_county_500k.shp")
have_inputs <- file.exists(cafes_file) && file.exists(acs_file) && length(deli_file) == 1 && file.exists(shp_file)

if (have_inputs) {
  cafes <- readr::read_csv(cafes_file, show_col_types = FALSE)
  acs <- readr::read_csv(acs_file, col_types = readr::cols(cbsa_code = "c", .default = readr::col_guess()), show_col_types = FALSE)
  geo <- model_geo(cafes, model_metro_counties(deli_file), shp_file, here::here("data", "manual", "zip_county.csv"))
  stores <- model_stores(cafes, geo)
  dates <- model_dates(stores, "draw", 1001L)
  panel <- model_panel(stores, dates, geo, acs)
  status <- attr(panel, "cbsa_status")
}

test_that("metric helpers match hand-computed values", {
  expect_equal(model_auc(c(1, 0, 1, 0), c(.9, .8, .7, .1)), 0.75)
  expect_equal(model_auc(c(0, 0), c(.1, .2)), NA_real_)
  y <- c(1, 0, 1, 0, 0, 1, 0); p <- c(.9, .5, .1, 0, .9, .8, .1); yr <- c(1, 1, 1, 1, 2, 2, 2)
  expect_equal(model_p_at_k(y, p, yr, k = 2), 2 / 4)
  expect_equal(model_p_ceiling(y, yr, k = 2), 3 / 4)
  expect_equal(unname(model_metric_row(y, p, yr, 2)["brier"]), mean((p - y)^2))
})

test_that("date scenarios stay inside each store window", {
  skip_if_not(have_inputs)
  ex <- stores$existing
  for (sc in c("draw", "earliest", "latest", "midpoint")) {
    d <- model_dates(stores, sc, 7L)
    expect_true(all(d[ex] >= stores$lo[ex] & d[ex] <= stores$hi[ex]), info = sc)
  }
  expect_equal(model_dates(stores, "earliest"), stores$lo)
  expect_equal(model_dates(stores, "latest"), stores$hi)
  expect_false(identical(model_dates(stores, "draw", 1L), model_dates(stores, "draw", 2L)))
})

test_that("every metro CBSA appears, and each is in the panel or has a stated reason", {
  skip_if_not(have_inputs)
  expect_equal(nrow(status), 387)
  expect_setequal(status$cbsa_code, geo$cbsa$cbsa_code)
  in_panel <- status$cbsa_code %in% panel$cbsa_code
  expect_true(all(in_panel | status$status == "prevalent"))
  expect_true(all(status$status %in% c("event", "censored", "no_event", "prevalent")))
})

test_that("a CBSA has no rows after its event and exactly one event row", {
  skip_if_not(have_inputs)
  for (sc in c("draw", "earliest", "latest")) {
    p <- model_panel(stores, model_dates(stores, sc, 3L), geo, acs)
    by <- split(p, p$cbsa_code)
    ok <- vapply(by, function(x) sum(x$event) <= 1 && (sum(x$event) == 0 || x$year[x$event == 1] == max(x$year)), logical(1))
    expect_true(all(ok), info = sc)
    expect_true(all(p$year %in% model_years))
    expect_equal(min(p$year), 2017L)
  }
})

test_that("events are first tracked-chain stores in metro CBSAs", {
  skip_if_not(have_inputs)
  s <- stores[stores$existing & stores$tracked & !is.na(stores$cbsa_code), ]
  first <- tapply(dates[stores$existing & stores$tracked & !is.na(stores$cbsa_code)], s$cbsa_code, min)
  ev <- panel[panel$event == 1, ]
  expect_true(all(ev$cbsa_code %in% names(first)))
  expect_equal(unname(ev$year), as.integer(format(as.Date(first[ev$cbsa_code], origin = "1970-01-01"), "%Y")))
  expect_true(all(grepl("^Delah", stores$name[stores$tracked & is.na(stores$chain)])))
})

test_that("coming-soon stores are censored, never events and never features", {
  skip_if_not(have_inputs)
  expect_false(any(stores$coming_soon & (stores$existing | stores$tracked & stores$existing)))
  cs <- status[status$status == "censored", ]
  expect_true(nrow(cs) >= 1)
  expect_true(all(is.na(cs$event_year)))
  expect_false(any(panel$year == 2026 & panel$cbsa_code %in% cs$cbsa_code))
  # features and events are unchanged when the coming-soon stores are removed or re-dated
  keep <- !stores$coming_soon
  p2 <- model_panel(stores[keep, ], dates[keep], geo, acs)
  j <- dplyr::inner_join(panel, p2, by = c("cbsa_code", "year"), suffix = c("", ".b"))
  expect_gt(nrow(j), 3000)
  for (f in model_features) expect_equal(j[[f]], j[[paste0(f, ".b")]], info = f)
  d2 <- dates; d2[stores$coming_soon] <- as.Date("2000-01-01")
  p3 <- model_panel(stores, d2, geo, acs)
  expect_equal(p3[model_features], panel[model_features])
  expect_equal(p3$event, panel$event)
})

test_that("no predictor uses information from year t or later", {
  skip_if_not(have_inputs)
  expect_true(all(panel$acs_end_year < panel$year))
  # moving every store date from 2022 on later changes no feature for years up to 2022
  d2 <- dates; late <- d2 >= as.Date("2022-01-01"); d2[late] <- d2[late] + 800
  g1 <- model_feature_grid(stores, dates, geo, acs, years = 2017:2022)
  g2 <- model_feature_grid(stores, d2, geo, acs, years = 2017:2022)
  expect_equal(g1, g2)
  # changing the ACS rows for end years 2022 and later changes no feature for years up to 2022
  a2 <- acs; hit <- a2$end_year >= 2022
  a2$arab_other[hit] <- a2$arab_other[hit] * 5 + 1000; a2$yemeni_est[hit] <- 7; a2$college_enrolled[hit] <- 1; a2$pop_total[hit] <- 1
  expect_equal(g1, model_feature_grid(stores, dates, geo, a2, years = 2017:2022))
  # the lag is one year: outcome year 2020 uses end year 2019
  r <- panel[panel$year == 2020, ][1, ]
  expect_equal(r$log_arab_other, log1p(acs$arab_other[acs$cbsa_code == r$cbsa_code & acs$end_year == 2019]))
})

test_that("backtest origins train only on earlier years and test each row once", {
  skip_if_not(have_inputs)
  bt <- model_backtest(panel)
  expect_equal(anyDuplicated(bt$preds[c("cbsa_code", "year")]), 0L)
  expect_true(all(bt$preds$year > bt$preds$origin))
  expect_equal(sort(unique(bt$preds$year[bt$preds$origin == 2023])), 2024:2026)
  expect_true(all(is.finite(as.matrix(bt$preds[c("glm", "xgb", "base", "base_rate")]))))
  expect_true(all(bt$train_n$train_events > 0))
})

test_that("the interval-censored model is scored on its own all-latest features and only out of time", {
  skip_if_not(have_inputs)
  ic <- model_ic_fits(stores, model_dates(stores, "latest"), geo, acs)
  bt <- model_backtest(panel, ic)
  p <- bt$preds
  expect_true(all(is.na(p$glm_ic[p$origin < 2023])))
  expect_true(all(is.finite(p$glm_ic[p$origin == 2023])))
  g <- attr(ic, "grid"); te <- p[p$origin == 2023, ]
  gi <- g[match(paste(te$cbsa_code, te$year), paste(g$cbsa_code, g$year)), ]
  expect_equal(te$glm_ic, model_predict(ic[["2023"]], gi))
  # a different draw leaves the scores unchanged, because they use the fixed grid
  bt2 <- model_backtest(model_panel(stores, model_dates(stores, "draw", 5L), geo, acs), ic)
  m <- merge(te, bt2$preds[bt2$preds$origin == 2023, ], by = c("cbsa_code", "year"))
  expect_equal(m$glm_ic.x, m$glm_ic.y)
})
