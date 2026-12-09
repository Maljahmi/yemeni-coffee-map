# Idea 1: backtest, bootstrap and one date draw end to end

model_origins <- tibble::tibble(
  origin = 2020:2023,
  test_years = list(2021L, 2022L, 2023L, 2024:2026))

# interval-censored fits per origin, plus the all-latest feature grid they are scored on
model_ic_fits <- function(stores, dates_latest, geo, acs, outcome = "tracked") {
  grid <- model_feature_grid(stores, dates_latest, geo, acs)
  iv <- model_ic_intervals(stores, geo, outcome)
  os <- c(model_origins$origin, max(model_years))   # the last fit uses every interval in full and is not scored
  fits <- stats::setNames(lapply(os, function(o) fit_ic(grid, iv, o)), os)
  attr(fits, "grid") <- grid
  fits
}

# rolling-origin backtest on one panel; returns test predictions and the final-origin fits
model_backtest <- function(panel, ic_fits = NULL, seed = 1L) {
  preds <- list(); fits_final <- NULL; train_n <- list()
  for (i in seq_len(nrow(model_origins))) {
    o <- model_origins$origin[i]; ty <- model_origins$test_years[[i]]
    tr <- panel[panel$year <= o, ]; te <- panel[panel$year %in% ty, ]
    m <- list(glm = fit_glm(tr), glm_year = fit_glm(tr, c(model_features, "year")), xgb = fit_xgb(tr, seed = seed),
              base = fit_base(tr), base_pop = fit_glm(tr, "log_pop"), base_rate = fit_rate(tr))
    p <- lapply(m, model_predict, x = te)
    if (!is.null(ic_fits)) {
      # scored on the all-latest grid it was fitted on, and only out of time (earlier origins have 1 or 2 complete intervals)
      g <- attr(ic_fits, "grid")
      p$glm_ic <- if (o == max(model_origins$origin)) {
        model_predict(ic_fits[[as.character(o)]], g[match(paste(te$cbsa_code, te$year), paste(g$cbsa_code, g$year)), ])
      } else rep(NA_real_, nrow(te))
    }
    preds[[i]] <- tibble::tibble(origin = o, cbsa_code = te$cbsa_code, year = te$year, event = te$event,
                                 !!!p)
    train_n[[i]] <- tibble::tibble(origin = o, train_rows = nrow(tr), train_events = sum(tr$event),
                                   test_rows = nrow(te), test_events = sum(te$event))
    if (o == max(model_origins$origin)) fits_final <- m
  }
  list(preds = dplyr::bind_rows(preds), train_n = dplyr::bind_rows(train_n), fits = fits_final)
}

model_names <- c("glm", "glm_year", "xgb", "glm_ic", "base", "base_pop", "base_rate")

# metrics per window and model; rep 0 is the point estimate, reps 1..B resample CBSAs
model_boot <- function(preds, n_boot = 10L, seed = 1L, k = 20) {
  models <- intersect(model_names, names(preds))
  codes <- unique(preds$cbsa_code); ci <- match(preds$cbsa_code, codes)
  rows_w <- lapply(model_windows, function(w) which(preds$year %in% w))
  one <- function(mult, rep_id) {
    out <- vector("list", length(rows_w) * length(models))
    j <- 0L
    for (w in names(rows_w)) {
      rw <- rows_w[[w]]; idx <- rep(rw, mult[ci[rw]])
      y <- preds$event[idx]; yr <- preds$year[idx]
      b_rate <- mean((preds$base_rate[idx] - y)^2)
      for (m in models) {
        j <- j + 1L; p <- preds[[m]][idx]
        v <- if (m == "base_rate") c(p20 = NA_real_, brier = b_rate, auc = NA_real_, bss = NA_real_)
        else if (anyNA(p)) c(p20 = NA_real_, brier = NA_real_, auc = NA_real_, bss = NA_real_)
        else c(model_metric_row(y, p, yr, k), bss = 1 - mean((p - y)^2) / b_rate)
        out[[j]] <- tibble::tibble(rep = rep_id, window = w, model = m, metric = names(v), value = unname(v))
      }
    }
    dplyr::bind_rows(out)
  }
  set.seed(seed)
  res <- list(one(rep(1L, length(codes)), 0L))
  for (b in seq_len(n_boot)) {
    mult <- tabulate(sample.int(length(codes), replace = TRUE), length(codes))
    res[[b + 1L]] <- one(mult, b)
  }
  dplyr::bind_rows(res)
}

# events per window and ceiling of precision@20, and per year
model_event_counts <- function(preds, k = 20) {
  dplyr::bind_rows(lapply(names(model_windows), function(w) {
    p <- preds[preds$year %in% model_windows[[w]], ]
    tibble::tibble(window = w, events = sum(p$event), rows = nrow(p), p20_ceiling = model_p_ceiling(p$event, p$year, k))
  }))
}

# mean predicted hazard against the observed rate per window and model
model_calib_large <- function(preds) {
  dplyr::bind_rows(lapply(names(model_windows), function(w) {
    p <- preds[preds$year %in% model_windows[[w]], ]
    ms <- intersect(model_names, names(p))
    tibble::tibble(window = w, model = ms, mean_p = vapply(ms, function(m) mean(p[[m]]), numeric(1)), observed = mean(p$event))
  }))
}

# calibration bins within a draw (shares of rows by predicted risk)
model_calib <- function(preds, models = c("glm", "xgb"), breaks = c(0, .5, .8, .9, .95, .98, 1)) {
  p <- preds[preds$year %in% model_windows$all_2021_26, ]
  dplyr::bind_rows(lapply(models, function(m) {
    r <- rank(p[[m]], ties.method = "first") / nrow(p)
    bin <- cut(r, breaks, labels = FALSE, include.lowest = TRUE)
    tibble::tibble(model = m, bin = bin, event = p$event, p = p[[m]]) |>
      dplyr::group_by(model, bin) |>
      dplyr::summarise(n = dplyr::n(), events = sum(event), mean_p = mean(p), .groups = "drop")
  }))
}

# mean absolute SHAP per feature for the final xgb fit
model_shap <- function(m_xgb, x) {
  if (m_xgb$type != "xgb") return(NULL)
  eng <- workflows::extract_fit_engine(m_xgb$fit)
  X <- as.matrix(x[, m_xgb$features])
  sv <- shapviz::shapviz(eng, X_pred = X, X = as.data.frame(X))
  list(sv = sv, mean_abs = colMeans(abs(shapviz::get_shap_values(sv))))
}

# one date draw (or one bracket scenario) end to end
model_run_draw <- function(draw_id, stores, geo, acs, ic_fits = NULL, scenario = "draw", outcome = "tracked",
                           drop_ct = FALSE, n_boot = 10L, keep_shap = FALSE) {
  dates <- model_dates(stores, scenario, seed = 1000L + draw_id)
  panel <- model_panel(stores, dates, geo, acs, outcome = outcome, drop_ct = drop_ct)
  bt <- model_backtest(panel, ic_fits, seed = draw_id)
  st <- attr(panel, "cbsa_status")

  final_train <- panel[panel$year <= max(model_origins$origin), ]
  sh <- model_shap(bt$fits$xgb, final_train)

  # final-origin logit coefficients
  coefs <- tibble::tibble(model = "glm", term = names(bt$fits$glm$coef), estimate = unname(bt$fits$glm$coef))

  # forecast for 2027 from a model fitted on every year through 2026
  g27 <- model_feature_grid(stores, dates, geo, acs, years = 2027L)
  risk <- st$cbsa_code[st$status %in% c("no_event", "censored")]
  g27 <- g27[g27$cbsa_code %in% risk, ]
  g27$coming_soon <- st$status[match(g27$cbsa_code, st$cbsa_code)] == "censored"
  fc <- tibble::tibble(cbsa_code = g27$cbsa_code, coming_soon = g27$coming_soon,
                       glm = model_predict(fit_glm(panel), g27), xgb = model_predict(fit_xgb(panel, seed = draw_id), g27))

  list(
    draw = draw_id, scenario = scenario, outcome = outcome,
    metrics = dplyr::mutate(model_boot(bt$preds, n_boot, seed = 5000L + draw_id), draw = draw_id),
    events = dplyr::mutate(model_event_counts(bt$preds), draw = draw_id),
    events_year = panel |> dplyr::group_by(year) |>
      dplyr::summarise(events = sum(event), at_risk = dplyr::n(), .groups = "drop") |> dplyr::mutate(draw = draw_id),
    train_n = dplyr::mutate(bt$train_n, draw = draw_id),
    status = dplyr::count(st, status) |> dplyr::mutate(draw = draw_id),
    coefs = dplyr::mutate(coefs, draw = draw_id),
    shap = if (!is.null(sh)) tibble::tibble(feature = names(sh$mean_abs), mean_abs = unname(sh$mean_abs), draw = draw_id),
    shap_detail = if (keep_shap && !is.null(sh)) sh$sv,
    calib = dplyr::mutate(model_calib(bt$preds), draw = draw_id),
    calib_large = dplyr::mutate(model_calib_large(bt$preds), draw = draw_id),
    forecast = dplyr::mutate(fc, draw = draw_id),
    preds = if (draw_id == 1L) bt$preds)
}
