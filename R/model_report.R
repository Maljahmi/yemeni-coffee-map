# Idea 1: summaries across draws, plots and the results file

model_bind <- function(runs, name) dplyr::bind_rows(lapply(runs, `[[`, name))

q025 <- function(x) unname(stats::quantile(x, .025, na.rm = TRUE))
q975 <- function(x) unname(stats::quantile(x, .975, na.rm = TRUE))

# metric table: point estimate (median across draws), bootstrap interval (all replicates), spread across draws
model_metric_table <- function(runs) {
  m <- model_bind(runs, "metrics")
  pt <- m[m$rep == 0, ]; bt <- m[m$rep > 0, ]
  a <- pt |> dplyr::group_by(window, model, metric) |>
    dplyr::summarise(estimate = stats::median(value, na.rm = TRUE), draw_lo = q025(value), draw_hi = q975(value),
                     n_draws = sum(!is.na(value)), .groups = "drop")
  b <- bt |> dplyr::group_by(window, model, metric) |>
    dplyr::summarise(boot_lo = q025(value), boot_hi = q975(value), n_boot = sum(!is.na(value)), .groups = "drop")
  e <- model_bind(runs, "events") |> dplyr::group_by(window) |>
    dplyr::summarise(events_median = stats::median(events), events_lo = q025(events), events_hi = q975(events),
                     p20_ceiling = stats::median(p20_ceiling), .groups = "drop")
  out <- a |> dplyr::left_join(b, by = c("window", "model", "metric")) |> dplyr::left_join(e, by = "window")
  out[!(out$model == "base_rate" & out$metric != "brier"), ]
}

endpoint_se <- function(draw, gap, B = 200) {
  by <- split(gap, draw)
  e <- vapply(seq_len(B), function(i) {
    s <- if (length(by) > 1) unlist(by[sample(length(by), replace = TRUE)], use.names = FALSE) else sample(gap, replace = TRUE)
    c(q025(s), q975(s))
  }, numeric(2))
  c(lo = stats::sd(e[1, ]), hi = stats::sd(e[2, ]))
}

# gap to the baseline on the same bootstrap replicate; a verdict needs the interval end to clear zero by 2 Monte Carlo SEs
model_gap_table <- function(runs) {
  m <- model_bind(runs, "metrics")
  w <- tidyr::pivot_wider(m[m$model != "base_rate" & m$metric != "bss", ], names_from = model, values_from = value)
  models <- setdiff(intersect(model_names, names(w)), c("base", "base_rate"))
  g <- dplyr::bind_rows(lapply(models, function(mo) {
    tibble::tibble(draw = w$draw, rep = w$rep, window = w$window, metric = w$metric, model = mo, gap = w[[mo]] - w$base)
  }))
  g <- g[!is.na(g$gap), ]
  better <- function(metric, gap) if (metric[1] == "brier") gap < 0 else gap > 0
  pt <- g[g$rep == 0, ] |> dplyr::group_by(window, metric, model) |>
    dplyr::summarise(gap = stats::median(gap), .groups = "drop")
  bt <- g[g$rep > 0, ] |> dplyr::group_by(window, metric, model) |>
    dplyr::summarise(gap_lo = q025(gap), gap_hi = q975(gap), share_better = mean(better(metric, gap)), .groups = "drop")
  out <- dplyr::left_join(pt, bt, by = c("window", "metric", "model"))
  # Monte Carlo SE of the interval end nearest zero (resample draws, or replicates for a single assignment)
  set.seed(1)
  se <- g[g$rep > 0, ] |> dplyr::group_by(window, metric, model) |>
    dplyr::summarise(se_lo = endpoint_se(draw, gap)[["lo"]], se_hi = endpoint_se(draw, gap)[["hi"]], .groups = "drop")
  out <- dplyr::left_join(out, se, by = c("window", "metric", "model"))
  excl <- out$gap_lo > 0 | out$gap_hi < 0
  dist <- ifelse(out$gap_lo > 0, out$gap_lo, -out$gap_hi)
  out$endpoint_se <- ifelse(out$gap_lo > 0, out$se_lo, out$se_hi)
  out$borderline <- excl & dist < 2 * out$endpoint_se
  higher_good <- out$metric != "brier"
  fav <- (higher_good & out$gap_lo > 0) | (!higher_good & out$gap_hi < 0)
  out$verdict <- dplyr::case_when(
    !excl | out$borderline ~ "not distinguishable from baseline",
    fav ~ "better than baseline",
    TRUE ~ "worse than baseline")
  out$se_lo <- NULL
  out$se_hi <- NULL
  out
}

# events per year and per window across draws
model_event_tables <- function(runs) {
  list(
    by_window = model_bind(runs, "events") |> dplyr::group_by(window) |>
      dplyr::summarise(events_median = stats::median(events), events_lo = q025(events), events_hi = q975(events),
                       rows = stats::median(rows), p20_ceiling = stats::median(p20_ceiling), .groups = "drop"),
    by_year = model_bind(runs, "events_year") |> dplyr::group_by(year) |>
      dplyr::summarise(events_median = stats::median(events), events_lo = q025(events), events_hi = q975(events),
                       at_risk_median = stats::median(at_risk), .groups = "drop"),
    by_origin = model_bind(runs, "train_n") |> dplyr::group_by(origin) |>
      dplyr::summarise(train_events_median = stats::median(train_events), train_events_lo = q025(train_events),
                       train_events_hi = q975(train_events), test_events_median = stats::median(test_events),
                       test_events_lo = q025(test_events), test_events_hi = q975(test_events), .groups = "drop"),
    status = model_bind(runs, "status") |> dplyr::group_by(status) |>
      dplyr::summarise(cbsas_median = stats::median(n), cbsas_lo = q025(n), cbsas_hi = q975(n), .groups = "drop"))
}

# coefficients (final origin, standardized predictors), the interval-censored fit and SHAP importance
model_coef_table <- function(runs, ic_fits) {
  g <- model_bind(runs, "coefs") |> dplyr::group_by(model, term) |>
    dplyr::summarise(med = stats::median(estimate), lo = q025(estimate), hi = q975(estimate), .groups = "drop") |>
    dplyr::rename(estimate = med)
  ic <- ic_fits[[as.character(max(model_years))]]
  g <- dplyr::bind_rows(g, tibble::tibble(model = "glm_ic", term = names(ic$coef), estimate = unname(ic$coef),
                                          lo = NA_real_, hi = NA_real_))
  g$note <- ifelse(g$model == "glm_ic",
                   paste0("full-information interval-censored fit on every year, in sample, all-latest features", ifelse(isTRUE(ic$penalized), ", ridge fallback", "")),
                   "median and 2.5 to 97.5 percent across draws")
  sh <- model_bind(runs, "shap") |> dplyr::group_by(feature) |>
    dplyr::summarise(estimate = stats::median(mean_abs), lo = q025(mean_abs), hi = q975(mean_abs), .groups = "drop") |>
    dplyr::mutate(model = "xgb_mean_abs_shap", term = feature, note = "median and 2.5 to 97.5 percent across draws") |>
    dplyr::select(model, term, estimate, lo, hi, note)
  dplyr::bind_rows(g, sh)
}

model_calib_large_table <- function(runs) {
  model_bind(runs, "calib_large") |> dplyr::group_by(window, model) |>
    dplyr::summarise(mean_predicted = stats::median(mean_p), observed = stats::median(observed), .groups = "drop")
}

# the same summaries for one variant, labeled
model_variant_table <- function(runs, label) {
  dplyr::bind_rows(
    dplyr::mutate(model_metric_table(runs), table = "metric"),
    dplyr::mutate(model_gap_table(runs) |> dplyr::rename(estimate = gap, boot_lo = gap_lo, boot_hi = gap_hi), table = "gap")) |>
    dplyr::mutate(variant = label, .before = 1)
}

# calibration summary and plot
model_calib_table <- function(runs) {
  model_bind(runs, "calib") |> dplyr::group_by(model, bin) |>
    dplyr::summarise(mean_p = stats::weighted.mean(mean_p, n), n = mean(n), events = mean(events), .groups = "drop") |>
    dplyr::mutate(observed = events / n,
                  lo = wilson(events, n)[, 1], hi = wilson(events, n)[, 2])
}
wilson <- function(x, n, z = 1.96) {
  p <- x / n; d <- 1 + z^2 / n
  cen <- (p + z^2 / (2 * n)) / d; w <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / d
  cbind(pmax(cen - w, 0), cen + w)
}
model_calib_plot <- function(tab, path) {
  g <- ggplot2::ggplot(tab, ggplot2::aes(mean_p, observed, colour = model)) +
    ggplot2::geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey50") +
    ggplot2::geom_errorbar(ggplot2::aes(ymin = lo, ymax = hi), width = 0, alpha = .5) +
    ggplot2::geom_point(ggplot2::aes(size = events)) +
    ggplot2::geom_line() +
    ggplot2::scale_x_sqrt() + ggplot2::scale_y_sqrt() +
    ggplot2::scale_colour_manual(values = c(glm = "#1b6ca8", xgb = "#c4561b")) +
    ggplot2::labs(x = "Mean predicted hazard in bin", y = "Observed first-store rate in bin",
                  size = "Events per draw (mean)", colour = "Model",
                  title = "Calibration of pooled 2021 to 2026 test predictions",
                  subtitle = "Six bins by predicted risk, averaged over 100 date draws; bars are 95% Wilson intervals for one draw's counts") +
    ggplot2::theme_minimal(base_size = 11)
  ggplot2::ggsave(path, g, width = 7.5, height = 5, dpi = 150)
  path
}

# shap beeswarm for draw 1's final xgb fit
model_shap_plot <- function(runs, path) {
  sv <- runs[[1]]$shap_detail
  g <- shapviz::sv_importance(sv, kind = "beeswarm") +
    ggplot2::labs(title = "SHAP values, boosted-tree model trained through 2023 (date draw 1)") +
    ggplot2::theme_minimal(base_size = 11)
  ggplot2::ggsave(path, g, width = 7.5, height = 4.5, dpi = 150)
  path
}

# draft forecast: mean hazard across draws for 2027 from a model fitted on all years
model_forecast_table <- function(runs, geo, acs) {
  f <- model_bind(runs, "forecast")
  top20 <- f |> dplyr::group_by(draw) |> dplyr::mutate(in_top20 = rank(-glm, ties.method = "first") <= 20) |> dplyr::ungroup()
  out <- top20 |> dplyr::group_by(cbsa_code) |>
    dplyr::summarise(glm_hazard = mean(glm), xgb_hazard = mean(xgb), top20_share = mean(in_top20),
                     announced = any(coming_soon), .groups = "drop") |>
    dplyr::arrange(dplyr::desc(glm_hazard))
  a <- acs[acs$end_year == 2025, c("cbsa_code", "arab_other", "yemeni_est", "ct_approx")]
  out <- dplyr::left_join(out, geo$cbsa, by = "cbsa_code") |> dplyr::left_join(a, by = "cbsa_code")
  out$rank <- seq_len(nrow(out))
  out$baseline_rank <- rank(-out$arab_other, ties.method = "min")
  out[, c("rank", "cbsa_code", "cbsa_title", "glm_hazard", "xgb_hazard", "top20_share", "announced", "arab_other",
          "yemeni_est", "baseline_rank")]
}

# formatting helpers
fmt <- function(x, d = 3) ifelse(is.na(x), "NA", formatC(x, format = "f", digits = d))
fmt_ci <- function(e, lo, hi, d = 3) ifelse(is.na(e), "NA", paste0(fmt(e, d), " [", fmt(lo, d), ", ", fmt(hi, d), "]"))
md_table <- function(df) {
  h <- paste0("| ", paste(names(df), collapse = " | "), " |")
  s <- paste0("|", paste(rep("---", ncol(df)), collapse = "|"), "|")
  r <- apply(df, 1, function(x) paste0("| ", paste(x, collapse = " | "), " |"))
  c(h, s, r)
}

model_window_md <- function(mt, gp, win, ic_fits) {
  m <- mt[mt$window == win, ]
  keep <- c("base", "base_pop", "glm", "glm_year", "xgb", "glm_ic", "base_rate")
  label <- c(base = "Baseline (Other Arab alone)", base_pop = "Extra baseline (population alone)", glm = "Hazard logit",
             glm_year = "Hazard logit plus linear year (sensitivity)", xgb = "Boosted trees",
             glm_ic = sprintf("Interval-censored logit (out of time only; %d complete intervals at the 2023 origin)",
                              ic_fits[[as.character(max(model_origins$origin))]]$n_full), base_rate = "Constant hazard")
  has_value <- vapply(keep, function(mo) any(!is.na(m$estimate[m$model == mo])), logical(1))
  rows <- lapply(intersect(keep[has_value], unique(m$model)), function(mo) {
    g <- function(me) m[m$model == mo & m$metric == me, ]
    p <- g("p20"); b <- g("brier"); a <- g("auc"); s <- g("bss")
    c(Model = label[[mo]],
      `Precision@20` = if (nrow(p)) fmt_ci(p$estimate, p$boot_lo, p$boot_hi) else "",
      Brier = fmt_ci(b$estimate, b$boot_lo, b$boot_hi, 4),
      `Brier skill vs constant` = if (nrow(s)) fmt_ci(s$estimate, s$boot_lo, s$boot_hi) else "",
      AUC = if (nrow(a)) fmt_ci(a$estimate, a$boot_lo, a$boot_hi) else "")
  })
  tab <- as.data.frame(do.call(rbind, rows), check.names = FALSE)
  ev <- m[1, ]
  gaps <- gp[gp$window == win, ]
  gtab <- gaps |> dplyr::mutate(
    Model = label[model], Metric = c(p20 = "Precision@20", brier = "Brier", auc = "AUC")[metric],
    `Gap to baseline` = fmt_ci(gap, gap_lo, gap_hi, 4), `Share of replicates better` = fmt(share_better, 2), Verdict = verdict) |>
    dplyr::select(Model, Metric, `Gap to baseline`, `Share of replicates better`, Verdict) |>
    dplyr::arrange(Metric, Model)
  c(sprintf("Events in this window (median across 100 date draws, with 2.5 to 97.5 percent range): %s [%s, %s]; ceiling of precision@20 given those events: %s.",
            fmt(ev$events_median, 0), fmt(ev$events_lo, 0), fmt(ev$events_hi, 0), fmt(ev$p20_ceiling, 3)),
    "", md_table(tab), "", "Gap to the baseline (model minus baseline; a negative Brier gap is better):", "", md_table(as.data.frame(gtab, check.names = FALSE)))
}

model_write_report <- function(main, any_runs, noct_runs, brackets, ic_fits, geo, acs, dir = here::here("output")) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  mt <- model_metric_table(main); gp <- model_gap_table(main)
  ev <- model_event_tables(main); cf <- model_coef_table(main, ic_fits)
  var <- dplyr::bind_rows(
    model_variant_table(main, "main: tracked chain, 100 date draws"),
    model_variant_table(any_runs, "sensitivity: first venue of any kind, 100 date draws"),
    model_variant_table(noct_runs, "sensitivity: Connecticut CBSAs dropped, 100 date draws"),
    model_variant_table(brackets$earliest, "scenario: all dates earliest"),
    model_variant_table(brackets$latest, "scenario: all dates latest"),
    model_variant_table(brackets$midpoint, "scenario: all dates at window midpoint"))
  ct <- model_calib_table(main); fc <- model_forecast_table(main, geo, acs); cl <- model_calib_large_table(main)

  files <- c(
    metrics = file.path(dir, "idea1_metrics.csv"), gaps = file.path(dir, "idea1_gaps.csv"),
    events = file.path(dir, "idea1_events.csv"), coefs = file.path(dir, "idea1_coefficients.csv"),
    sens = file.path(dir, "idea1_sensitivity.csv"), calib = file.path(dir, "idea1_calibration.csv"),
    forecast = file.path(dir, "idea1_forecast_draft.csv"), md = file.path(dir, "idea1_results.md"),
    calib_png = file.path(dir, "idea1_calibration.png"), shap_png = file.path(dir, "idea1_shap.png"))
  readr::write_csv(mt, files[["metrics"]]); readr::write_csv(gp, files[["gaps"]])
  readr::write_csv(dplyr::bind_rows(dplyr::mutate(ev$by_window, table = "by_window"), dplyr::mutate(ev$by_year, table = "by_year"),
                                    dplyr::mutate(ev$by_origin, table = "by_origin"), dplyr::mutate(ev$status, table = "cbsa_status")),
                   files[["events"]])
  readr::write_csv(cf, files[["coefs"]]); readr::write_csv(var, files[["sens"]])
  readr::write_csv(ct, files[["calib"]]); readr::write_csv(fc, files[["forecast"]])
  model_calib_plot(ct, files[["calib_png"]]); model_shap_plot(main, files[["shap_png"]])
  readr::write_csv(cl, file.path(dir, "idea1_calibration_overall.csv")); files <- c(files, calib_overall = file.path(dir, "idea1_calibration_overall.csv"))
  writeLines(model_results_md(mt, gp, ev, cf, var, fc, ic_fits, cl), files[["md"]], useBytes = TRUE)
  unname(files)
}

model_results_md <- function(mt, gp, ev, cf, var, fc, ic_fits, cl) {
  head_gap <- gp[gp$window == "all_2021_26" & gp$model %in% c("glm", "xgb"), ]
  oot_gap <- gp[gp$window == "oot_2024_26" & gp$model %in% c("glm", "xgb"), ]
  beats <- function(g) g$verdict == "better than baseline"
  verdict <- if (any(beats(head_gap))) {
    paste0("In the pooled 2021 to 2026 backtest, the following comparisons with the baseline have an interval that excludes zero in the model's favor: ",
           paste(sprintf("%s on %s", head_gap$model[beats(head_gap)], head_gap$metric[beats(head_gap)]), collapse = "; "),
           ". Every other model and metric pair is not distinguishable from the baseline, or worse.")
  } else {
    "In the pooled 2021 to 2026 backtest, neither the hazard logit nor the boosted trees beats the naive ranking by Other Arab ancestry on precision@20, Brier score or AUC once the 95% intervals are taken into account: every gap interval includes zero (or favors the baseline)."
  }
  oot_txt <- if (any(beats(oot_gap))) {
    paste0("In the 2024 to 2026 out-of-time window these pairs beat the baseline with an interval that excludes zero: ",
           paste(sprintf("%s on %s", oot_gap$model[beats(oot_gap)], oot_gap$metric[beats(oot_gap)]), collapse = "; "),
           ". With this many comparisons, and so few events, that is suggestive and not a firm conclusion.")
  } else {
    "In the 2024 to 2026 out-of-time window neither the hazard logit nor the boosted trees beats the baseline with an interval that excludes zero."
  }
  sens_gap <- gp[gp$window == "oot_2024_26" & gp$model == "glm_year" & gp$verdict == "better than baseline", ]
  if (nrow(sens_gap)) {
    oot_txt <- paste(oot_txt, sprintf("The linear-year sensitivity model, which is not one of the locked models, does beat the baseline on %s in this window, which points to the missing time trend and not to better predictors.",
                                      paste(sens_gap$metric, collapse = " and ")))
  }
  n_border <- sum(gp$borderline, na.rm = TRUE)
  w <- function(win) model_window_md(mt, gp, win, ic_fits)
  oo <- cl[cl$window == "oot_2024_26" & cl$model == "glm", ]
  cg <- function(mo) cl[cl$window == "oot_2024_26" & cl$model == mo, ]
  cg2 <- function(mo) cl[cl$window == "rolling_2021_23" & cl$model == mo, ]
  under_txt <- sprintf("The models without a time trend under-predict the recorded first-store rate in later years (the recorded rate rises, and it also reflects missed closures and wide date windows): in the 2024 to 2026 window the hazard logit's mean predicted hazard is %s and the boosted trees' is %s against an observed rate of %s. The linear-year model has a trend and over-predicts in 2021 to 2023 (%s against %s), and the interval-censored model over-predicts out of time (%s). The Brier scores therefore compare poorly calibrated levels, and the hazards in the forecast table are best read as a ranking, not as probabilities.",
                       fmt(cg("glm")$mean_predicted, 4), fmt(cg("xgb")$mean_predicted, 4), fmt(cg("glm")$observed, 4),
                       fmt(cg2("glm_year")$mean_predicted, 4), fmt(cg2("glm_year")$observed, 4), fmt(cg("glm_ic")$mean_predicted, 4))
  sc <- var[grepl("^scenario", var$variant) & var$window == "all_2021_26" & var$model == "glm" & var$metric == "auc" & var$table == "gap", ]
  hl <- head_gap[head_gap$model == "glm" & head_gap$metric == "auc", ]
  scen_txt <- sprintf("No run shows the extra predictors improving AUC over the baseline's. Under the three single date assignments (all earliest, all latest, midpoint) the hazard logit's pooled AUC is below the baseline's with a clear gap in %d of 3 runs, while the 100-draw run's verdict for the same gap is \"%s\". The single assignments are scenarios and not bounds on the main result.",
                      sum(sc$verdict == "worse than baseline"), hl$verdict)
  pa <- function(mo, me) mt$estimate[mt$window == "all_2021_26" & mt$model == mo & mt$metric == me]
  pop_txt <- sprintf("A ranking by metro population alone reaches a pooled AUC of %s and precision@20 of %s, against %s and %s for Other Arab ancestry, so a large share of the ranking signal is metro size, which Other Arab ancestry also carries; the models are not shown to add to that ordering.",
                     fmt(pa("base_pop", "auc")), fmt(pa("base_pop", "p20")), fmt(pa("base", "auc")), fmt(pa("base", "p20")))
  epv_txt <- sprintf("The hazard logit has 6 parameters and a median of %s to %s training events across the origins (see the event table), so its coefficients are unstable and the boosted trees have even less to learn from; a ridge or Firth sensitivity run was not done.",
                     fmt(min(ev$by_origin$train_events_median), 0), fmt(max(ev$by_origin$train_events_median), 0))
  n_cmp <- sum(var$table == "gap" & !is.na(var$estimate)); n_bet <- sum(var$table == "gap" & var$verdict == "better than baseline", na.rm = TRUE)
  n_wor <- sum(var$table == "gap" & var$verdict == "worse than baseline", na.rm = TRUE)
  yr <- ev$by_year |> dplyr::transmute(Year = year, `Events (median)` = fmt(events_median, 0),
                                       `2.5 to 97.5%` = paste0(fmt(events_lo, 0), " to ", fmt(events_hi, 0)), `CBSAs at risk (median)` = fmt(at_risk_median, 0))
  og <- ev$by_origin |> dplyr::transmute(`Origin (trained through)` = origin,
    `Training events` = paste0(fmt(train_events_median, 0), " (", fmt(train_events_lo, 0), " to ", fmt(train_events_hi, 0), ")"),
    `Test events` = paste0(fmt(test_events_median, 0), " (", fmt(test_events_lo, 0), " to ", fmt(test_events_hi, 0), ")"))
  st <- ev$status |> dplyr::transmute(Status = status, `CBSAs (median across draws)` = fmt(cbsas_median, 0),
                                      `2.5 to 97.5%` = paste0(fmt(cbsas_lo, 0), " to ", fmt(cbsas_hi, 0)))
  v <- var[var$window %in% c("all_2021_26", "oot_2024_26") & var$table == "gap" & var$model %in% c("glm", "xgb"), ] |>
    dplyr::transmute(Variant = variant, Window = window, Model = model, Metric = metric,
                     `Gap to baseline` = fmt_ci(estimate, boot_lo, boot_hi, 4), Verdict = verdict) |>
    dplyr::arrange(Window, Metric, Model, Variant)
  dr <- mt[mt$window == "all_2021_26" & mt$model %in% c("glm", "xgb", "base"), ] |>
    dplyr::transmute(Model = model, Metric = metric, `Median across draws` = fmt(estimate, 4),
                     `Spread across draws (2.5 to 97.5%)` = paste0(fmt(draw_lo, 4), " to ", fmt(draw_hi, 4)),
                     `Bootstrap interval incl. date draws` = paste0(fmt(boot_lo, 4), " to ", fmt(boot_hi, 4))) |>
    dplyr::arrange(Metric, Model)
  cft <- cf |> dplyr::transmute(Model = model, Term = term, Estimate = fmt(estimate, 3),
                                `2.5 to 97.5%` = ifelse(is.na(lo), "", paste0(fmt(lo, 3), " to ", fmt(hi, 3))), Note = note)
  fct <- fc[fc$rank <= 20, ] |> dplyr::transmute(Rank = rank, `Metro area` = cbsa_title, `Hazard (logit)` = fmt(glm_hazard, 3),
    `Hazard (trees)` = fmt(xgb_hazard, 3), `Share of draws in top 20` = fmt(top20_share, 2),
    `Baseline rank` = baseline_rank, `Chain store announced` = ifelse(announced, "yes", ""))
  c(
    "# Idea 1: next Yemeni coffee city, results",
    "",
    "Status: draft produced by `tar_make(names = starts_with(\"idea1_\"))`; nothing here is published, and the dated forecast release needs Mohamed's approval. Numbers come from `output/idea1_*.csv`.",
    "",
    "## In plain language",
    "",
    "Each metro area with no chain Yemeni cafe is scored once a year for how likely its first chain cafe is to open that year, using only what was known the year before: Arab and Yemeni ancestry counts, college enrollment, how many Yemeni cafes already exist nearby and how many different chains operate within 300 km. A year of scores is judged by the 20 areas ranked highest, by the average squared error of the predicted probabilities (the Brier score, lower is better) and by AUC (the chance that an area that gets a first cafe outranks one that does not). The yardstick is a naive ranking by Other Arab ancestry alone.",
    "",
    verdict,
    "",
    oot_txt,
    "",
    "The results are weak evidence either way. Only a few dozen first cafes exist (the median number in each test window is in the tables below), so any one metric moves a lot when a single metro is added or dropped, and most opening dates are windows, so the model is rerun over 100 draws of the dates and the intervals below include that date uncertainty.",
    "",
    pop_txt, "", under_txt, "", scen_txt, "", epv_txt,
    "",
    "## Headline: all rolling origins pooled (test years 2021 to 2026)",
    "",
    "Intervals are 95% bootstrap intervals from 1,000 replicates (10 CBSA resamples inside each of 100 date draws).",
    "",
    w("all_2021_26"),
    "",
    "## Out-of-time check: trained through 2023, tested on 2024 to 2026",
    "",
    "2026 is a partial year (data through 2026-11-19), so its Brier contribution is slightly pessimistic; the 2024 to 2025 window below uses full years only.",
    "",
    w("oot_2024_26"),
    "",
    "### Out-of-time, full years only (2024 to 2025)",
    "",
    w("oot_2024_25"),
    "",
    "## Earlier origins only (test years 2021 to 2023)",
    "",
    w("rolling_2021_23"),
    "",
    "## Overall calibration: mean predicted hazard against the observed rate", "",
    md_table(as.data.frame(cl |> dplyr::transmute(Window = window, Model = model, `Mean predicted` = fmt(mean_predicted, 4), Observed = fmt(observed, 4)), check.names = FALSE)), "",
    "## Event counts",
    "",
    "By test year (median across 100 date draws, with 2.5 to 97.5 percent range):", "",
    md_table(as.data.frame(yr, check.names = FALSE)), "",
    "By origin (events in the training window and in the test window):", "",
    md_table(as.data.frame(og, check.names = FALSE)), "",
    "CBSA status in the panel (prevalent means the first store falls before 2017 in that draw; censored means only coming-soon stores):", "",
    md_table(as.data.frame(st, check.names = FALSE)), "",
    "## Date uncertainty",
    "",
    "Pooled 2021 to 2026 metrics: the spread across the 100 draws alone, next to the full bootstrap interval.", "",
    md_table(as.data.frame(dr, check.names = FALSE)), "",
    "Gaps to the baseline under each variant (the three scenarios use a single date assignment with 1,000 CBSA resamples, so their intervals leave out date uncertainty):", "",
    md_table(as.data.frame(v, check.names = FALSE)), "",
    "## Coefficients and SHAP importance",
    "",
    "Hazard-logit coefficients are per standard deviation of each predictor, from the model trained through 2023. The interval-censored fit uses all-latest store features and is shown for comparison; its coefficients are not on exactly the same footing as the draw-based ones.",
    "",
    md_table(as.data.frame(cft, check.names = FALSE)), "",
    "![SHAP](idea1_shap.png)", "",
    "![Calibration](idea1_calibration.png)", "",
    "## Draft forecast: first chain cafe in 2027",
    "",
    "Mean predicted hazard across 100 date draws, from models fitted on 2017 to 2026. The 2027 predictors use the 2024 ACS window carried forward twice (end years 2025 and 2026 do not exist yet) and stores dated before January 1, 2027. Coming-soon stores never enter the predictors; \"announced\" marks areas where a chain store is listed as coming soon, which the model does not use. Connecticut rows for outcome years 2017 to 2022 rest on allocated county tables, but the 2027 predictors come from the 2022 and later windows and are not approximated. The hazards understate the level (see the calibration section) and are best read as a ranking; the baseline rank is the area's rank by Other Arab ancestry among the same areas. This table is a draft, not a release.",
    "",
    md_table(as.data.frame(fct, check.names = FALSE)), "",
    "## Cautions",
    "",
    sprintf("- The variant table holds %d model, metric, window and variant comparisons against the baseline, %d of them read \"better than baseline\" and %d read \"worse than baseline\"; with that many comparisons a few verdicts of either kind can arise by chance, so each should be read next to the other rows.", n_cmp, n_bet, n_wor),
    sprintf("- A verdict needs the interval end nearest zero to clear zero by 2 Monte Carlo standard errors (found by resampling the date draws); %d gap intervals that excluded zero by less than that are reported as not distinguishable and carry `borderline = TRUE` in `idea1_gaps.csv`. With 100 draws and 10 CBSA resamples each, a gap end close to zero can still move with another run.", n_border),
    "- The bootstrap resamples CBSAs and rescores fixed predictions without refitting the models, so model-estimation variance is not in the intervals.",
    "- The interval-censored fit uses lower bounds that come from stores found later, which is a mild look-ahead; a reviewer's refit that treats those CBSAs as event-free through the training end changed that model's Brier score by about 0.0001.",
    "- Metro size is not controlled except through the count predictors, so the models partly rank metros by size.",
    "- Closed stores count as existing for the exposure and franchise terms because the dataset has no closing dates.",
    "- Pooled AUC compares risk scores across test years, so it also rewards getting the level of the yearly hazard right; precision@20 is computed within each year.",
    "- Inside a bootstrap replicate a CBSA drawn twice can appear twice in a year's top 20; this widens the intervals for precision@20 slightly.",
    "- The 2025 ACS rows are the 2024 window carried forward and feed 2026 predictors only; the 2021 to 2025 window is expected in December 2026.",
    "- Connecticut CBSAs use allocated pre-2022 county data (`ct_approx`); the sensitivity table drops them.",
    "- The 100 km exposure scale, the 300 km franchise radius and the boosted-tree settings were fixed before any result was seen and were not tuned.",
    "- Delah Coffee stores carry the 2010 placeholder floor as their lower bound, so the first-store date of the metros where Delah is the only chain is the least certain.")
}
