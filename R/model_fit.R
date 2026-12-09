# Idea 1: model fits, predictions and metrics

# standardization from training rows
model_scaler <- function(x, features) {
  mu <- vapply(features, function(f) mean(x[[f]]), numeric(1))
  sd <- vapply(features, function(f) stats::sd(x[[f]]), numeric(1))
  sd[!is.finite(sd) | sd == 0] <- 1
  list(mu = mu, sd = sd)
}
model_scale <- function(x, sc, features) {
  z <- as.data.frame(lapply(features, function(f) (x[[f]] - sc$mu[[f]]) / sc$sd[[f]]))
  names(z) <- features
  z
}

# main model: logit on person-period rows
fit_glm <- function(train, features = model_features) {
  sc <- model_scaler(train, features)
  z <- model_scale(train, sc, features); z$event <- train$event
  f <- suppressWarnings(stats::glm(event ~ ., data = z, family = stats::binomial()))
  b <- stats::coef(f); b[is.na(b)] <- 0
  list(type = "glm", sc = sc, features = features, coef = b, converged = f$converged)
}

# naive baseline: Other Arab ancestry alone, with a one-variable logit so the Brier score has probabilities
fit_base <- function(train) {
  m <- fit_glm(train, "log_arab_other")
  m$type <- "base"
  m
}

# constant hazard, Brier only
fit_rate <- function(train) list(type = "rate", p = mean(train$event))

# challenger: boosted trees through parsnip with fixed settings
fit_xgb <- function(train, features = model_features, seed = 1L) {
  if (sum(train$event) == 0) return(list(type = "rate", p = 0))
  d <- train[, features]
  d$event <- factor(train$event, levels = c(0, 1))
  spec <- parsnip::boost_tree(trees = 150, tree_depth = 2, learn_rate = 0.05, min_n = 1) |>
    parsnip::set_engine("xgboost", nthread = 1, verbosity = 0, seed = seed) |>
    parsnip::set_mode("classification")
  wf <- workflows::workflow() |>
    workflows::add_formula(event ~ .) |>
    workflows::add_model(spec)
  set.seed(seed)
  list(type = "xgb", features = features, fit = generics::fit(wf, d))
}

model_predict <- function(m, x) {
  switch(m$type,
    glm = , base = , ic = {
      z <- model_scale(x, m$sc, m$features)
      stats::plogis(m$coef[[1]] + as.matrix(z) %*% m$coef[-1])[, 1]
    },
    xgb = stats::predict(m$fit, new_data = x[, m$features], type = "prob")$.pred_1,
    rate = rep(m$p, nrow(x)))
}

# interval-censored discrete-time hazard (grid: all-latest features; iv: year bounds per CBSA)
fit_ic <- function(grid, iv, origin, features = model_features, years = model_years) {
  grid <- dplyr::filter(grid, cbsa_code %in% iv$cbsa_code, year <= origin)
  sc <- model_scaler(grid, features)
  ids <- iv$cbsa_code
  yrs <- years[years <= origin]
  Z <- array(NA_real_, c(length(ids), length(yrs), length(features)))
  zz <- model_scale(grid, sc, features)
  mi <- match(paste(grid$cbsa_code, grid$year), paste(rep(ids, times = length(yrs)), rep(yrs, each = length(ids))))
  for (k in seq_along(features)) { v <- rep(NA_real_, length(ids) * length(yrs)); v[mi] <- zz[[k]]; Z[, , k] <- v }
  col <- function(y) y - (min(years) - 1L) + 1L  # cumulative log survival column
  a <- pmax(iv$a, min(years)); b <- iv$b
  has <- !is.na(a)
  lo_col <- col(pmin(a - 1L, origin)); b_col <- col(pmin(b, origin))
  obs_col <- col(pmin(iv$last_obs, origin))
  full <- has & b <= origin  # interval inside the training years
  nll <- function(beta) {
    eta <- matrix(beta[1], length(ids), length(yrs))
    for (k in seq_along(features)) eta <- eta + beta[k + 1] * Z[, , k]
    ls <- -log1p(exp(eta))
    cs <- cbind(0, t(apply(ls, 1, cumsum)))
    ll <- numeric(length(ids))
    ll[!has] <- cs[cbind(which(!has), obs_col[!has])]
    ll[has & !full] <- cs[cbind(which(has & !full), lo_col[has & !full])]
    i <- which(full)
    d <- cs[cbind(i, b_col[i])] - cs[cbind(i, lo_col[i])]
    ll[i] <- cs[cbind(i, lo_col[i])] + log(-expm1(pmin(d, -1e-12)))
    -sum(ll)
  }
  start <- c(-5, rep(0, length(features)))
  o <- stats::optim(start, nll, method = "BFGS", control = list(maxit = 500))
  # ridge fallback when the plain fit separates
  pen <- o$convergence != 0 || max(abs(o$par[-1])) > 8
  if (pen) o <- stats::optim(start, function(b) nll(b) + 0.5 * sum(b[-1]^2), method = "BFGS", control = list(maxit = 500))
  b <- o$par; names(b) <- c("(Intercept)", features)
  list(type = "ic", sc = sc, features = features, coef = b, converged = o$convergence == 0, nll = o$value,
       penalized = pen, n_full = sum(full))
}

# interval data per CBSA for the interval-censored fit
model_ic_intervals <- function(stores, geo, outcome = "tracked", last_full = max(model_years), first_year = min(model_years)) {
  ev <- stores$existing & !is.na(stores$cbsa_code) & (outcome == "any" | stores$tracked)
  cs <- stores$coming_soon & !is.na(stores$cbsa_code) & (outcome == "any" | stores$tracked)
  w <- tibble::tibble(cbsa_code = stores$cbsa_code[ev], lo = stores$lo[ev], hi = stores$hi[ev]) |>
    dplyr::group_by(cbsa_code) |>
    dplyr::summarise(a = as.integer(format(min(lo), "%Y")), b = as.integer(format(min(hi), "%Y")), .groups = "drop")
  out <- tibble::tibble(cbsa_code = geo$cbsa$cbsa_code) |> dplyr::left_join(w, by = "cbsa_code")
  out$censored <- out$cbsa_code %in% stores$cbsa_code[cs] & is.na(out$a)
  out$last_obs <- ifelse(out$censored, last_full - 1L, last_full)
  out[is.na(out$b) | out$b >= first_year, ]  # drop prevalent CBSAs
}

# metrics ---------------------------------------------------------------------------------------

model_auc <- function(y, p) {
  n1 <- sum(y == 1); n0 <- length(y) - n1
  if (n1 == 0 || n0 == 0) return(NA_real_)
  (sum(rank(p)[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}

# precision at k per test year (top k at-risk CBSAs each year), pooled over years
model_p_at_k <- function(y, p, yr, k = 20) {
  o <- order(yr, -p, seq_along(p))
  yo <- y[o]; ro <- sequence(rle(yr[o])$lengths)
  sum(yo[ro <= k]) / (k * length(unique(yr)))
}
model_p_ceiling <- function(y, yr, k = 20) {
  ev <- tapply(y, yr, sum)
  sum(pmin(ev, k)) / (k * length(ev))
}

model_metric_row <- function(y, p, yr, k = 20) {
  c(p20 = model_p_at_k(y, p, yr, k), brier = mean((p - y)^2), auc = model_auc(y, p))
}

model_windows <- list(
  all_2021_26 = 2021:2026, rolling_2021_23 = 2021:2023, oot_2024_26 = 2024:2026, oot_2024_25 = 2024:2025)
