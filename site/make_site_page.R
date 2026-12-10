# Builds the data files and the page text for "The Yemeni Coffee Map" (Idea 1).
# Run from the project root:  Rscript site/make_site_page.R
# Reads output/idea1_*.csv, data/clean/yemeni_cafes.csv, data/DATACARD.md and the Census county file.
# Writes site/dist/; copy its contents into the website's projects/yemeni-coffee/.
suppressMessages({ library(readr); library(dplyr); library(jsonlite); library(sf); library(readxl) })

# paths: this script sits in site/, everything else is relative to the project root
script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))[1]
site_dir <- normalizePath(dirname(script), winslash = "/")
setwd(normalizePath(file.path(site_dir, ".."), winslash = "/"))
stopifnot(file.exists("_targets.R"))
dist <- file.path(site_dir, "dist")
unlink(dist, recursive = TRUE)
dir.create(dist)

# ---- formatting ----
minus <- function(x) sub("^-", "−", x)
fx <- function(x, d = 3) minus(formatC(x, format = "f", digits = d))
nf <- function(x) format(round(x), big.mark = ",", trim = TRUE)
pct <- function(x, d = 0) paste0(formatC(100 * x, format = "f", digits = d), "%")
rng <- function(lo, hi) sprintf("%s to %s", round(lo), round(hi))
ci <- function(lo, hi, d = 3) sprintf("[%s, %s]", fx(lo, d), fx(hi, d))
plural <- function(n, one, many = paste0(one, "s")) ifelse(n == 1, one, many)
ordn <- function(n) paste0(n, ifelse(n %% 100 %in% 11:13, "th", c("th", "st", "nd", "rd", rep("th", 6))[n %% 10 + 1]))
esc <- function(x) { x <- gsub("&", "&amp;", x, fixed = TRUE); x <- gsub("<", "&lt;", x, fixed = TRUE); gsub(">", "&gt;", x, fixed = TRUE) }
one <- function(df, ...) { r <- dplyr::filter(df, ...); stopifnot(nrow(r) == 1); r }
win_years <- function(w) { m <- regmatches(w, regexec("([0-9]{4})_([0-9]{2})$", w))[[1]]; as.integer(c(m[2], 2000 + as.integer(m[3]))) }
win_text <- function(w) paste(win_years(w), collapse = " to ")

# ---- inputs ----
rd <- function(f, ...) read_csv(file.path("output", f), show_col_types = FALSE, progress = FALSE, ...)
met <- rd("idea1_metrics.csv"); gap <- rd("idea1_gaps.csv"); ev <- rd("idea1_events.csv")
cal <- rd("idea1_calibration.csv"); calo <- rd("idea1_calibration_overall.csv")
fc <- rd("idea1_forecast_draft.csv", col_types = cols(cbsa_code = "c", .default = col_guess())); sens <- rd("idea1_sensitivity.csv"); cf <- rd("idea1_coefficients.csv")
cafes <- read_csv("data/clean/yemeni_cafes.csv", show_col_types = FALSE, progress = FALSE)
dc_txt <- paste(readLines("data/DATACARD.md", encoding = "UTF-8"), collapse = "\n")
dc_grab <- function(pattern) { m <- regmatches(dc_txt, regexec(pattern, dc_txt))[[1]]; stopifnot(length(m) == 2); m[2] }

# ---- the downloadable venue list and its column dictionary ----
# The CSV carries the columns the data card's Contents table lists, minus the two internal review columns.
# Every column is read as text, so no value is reformatted on the way out.
venue_dropped <- c("needs_verification", "verification_reason")
venues_out <- read_csv("data/clean/yemeni_cafes.csv", col_types = cols(.default = "c"), show_col_types = FALSE, progress = FALSE) |>
  select(-all_of(venue_dropped))
dc_lines <- strsplit(dc_txt, "\n", fixed = TRUE)[[1]]
dc_i <- which(trimws(dc_lines) == "## Contents")[1]; stopifnot(!is.na(dc_i))
dc_tab <- dc_lines[(dc_i + 1):length(dc_lines)]; dc_tab <- dc_tab[nzchar(trimws(dc_tab))]
dc_tab <- dc_tab[seq_len(which(!startsWith(dc_tab, "|"))[1] - 1)][-(1:2)]       # drop the header and the separator row
dc_cells <- strsplit(sub(" *\\|$", "", sub("^\\| *", "", dc_tab)), " | ", fixed = TRUE)
stopifnot(all(lengths(dc_cells) == 2))
dc_cols <- lapply(dc_cells, function(x) regmatches(x[1], gregexpr("`[a-z_]+`", x[1]))[[1]] |> gsub(pattern = "`", replacement = ""))
keep_dc <- !vapply(dc_cols, function(x) any(x %in% venue_dropped), NA)
stopifnot(setequal(unlist(dc_cols[keep_dc]), names(venues_out)))                 # the dictionary and the CSV must describe the same columns
dict_text <- function(x) {
  x <- esc(x)
  x <- sub(" \\(see above\\)", ": no source gives an exact opening date, so use the window in the next two columns", x)
  x <- sub("\\(see &quot;Construct&quot;\\)|\\(see \"Construct\"\\)", "(see the data card)", x)
  gsub("`([^`]+)`", "<code>\\1</code>", x)
}
dict_rows <- vapply(which(keep_dc), function(i) sprintf('<tr><th scope="row">%s</th><td class="notes">%s</td></tr>', dict_text(dc_cells[[i]][1]), dict_text(dc_cells[[i]][2])), character(1))
stopifnot(!any(grepl("see above|Construct", dict_rows)))
t_dict <- paste0('<div class="table-responsive"><table class="dp-table"><thead><tr><th scope="col">Column</th><th scope="col">Meaning</th></tr></thead><tbody>', paste(dict_rows, collapse = ""), '</tbody></table></div>')

W_ALL <- "all_2021_26"; W_OOT <- "oot_2024_26"; W_EARLY <- "rolling_2021_23"
K <- as.integer(sub("^p", "", grep("^p[0-9]+$", unique(met$metric), value = TRUE)))
n_draws <- max(met$n_draws, na.rm = TRUE); n_boot <- max(met$n_boot, na.rm = TRUE)
by_year <- filter(ev, table == "by_year"); yr0 <- min(by_year$year); yr1 <- max(by_year$year); fy <- yr1 + 1
by_origin <- filter(ev, table == "by_origin")
ew <- function(w) one(ev, table == "by_window", window == w)
stopifnot(!anyNA(fc$cbsa_title), !any(grepl("NA$", fc$cbsa_title)))   # guards against a stray "NA" after a metro name
stopifnot(all(diff(fc$glm_hazard[order(fc$rank)]) <= 0))               # forecast rank follows the hazard logit

# ---- provenance ----
git <- function(...) tryCatch(trimws(system2("git", c(...), stdout = TRUE, stderr = FALSE)),
                              error = function(e) NA_character_, warning = function(w) NA_character_)
prov <- list(copied = format(Sys.Date(), "%Y-%m-%d"), commit = git("rev-parse", "--short", "HEAD")[1],
             branch = git("rev-parse", "--abbrev-ref", "HEAD")[1],
             dirty = length(git("status", "--porcelain", "--untracked-files=no", "--", "output", "data/clean")) > 0)
date_long <- sub(" 0", " ", format(Sys.Date(), "%B %d, %Y"))

# ---- do the verdicts still read as a null result? (main models, both windows) ----
mg <- filter(gap, window %in% c(W_ALL, W_OOT), model %in% c("glm", "xgb"))
n_better <- sum(mg$verdict == "better than baseline"); n_worse <- sum(mg$verdict == "worse than baseline")
if (n_better > 0 || n_worse > 0) stop("The verdicts changed: rewrite the null-result text in site/template/index.html before publishing.")

# ---- metrics in prose ----
val <- function(w, m, k, d = 3) fx(one(met, window == w, model == m, metric == k)$estimate, d)
pg <- one(gap, window == W_ALL, model == "base_pop", metric == "auc")
pg_oot <- one(gap, window == W_OOT, model == "base_pop", metric == "auc")
pop_sentence <- if (pg$verdict == "worse than baseline" && pg_oot$verdict == "worse than baseline") {
  sprintf("Population alone ranks slightly worse than Other Arab ancestry on AUC in the pooled backtest (gap %s, 95%% interval %s to %s) and in the out-of-time check (gap %s, 95%% interval %s to %s), so on AUC ancestry ranks metro areas slightly better than size alone does, and neither model adds anything beyond ancestry that these data can detect.",
          fx(pg$gap), fx(pg$gap_lo), fx(pg$gap_hi), fx(pg_oot$gap), fx(pg_oot$gap_lo), fx(pg_oot$gap_hi))
} else if (pg$verdict == "worse than baseline") {
  sprintf("Population alone ranks slightly worse than Other Arab ancestry on AUC in the pooled backtest (gap %s, 95%% interval %s to %s), so on AUC ancestry ranks metro areas slightly better than size alone does, and neither model adds anything beyond ancestry that these data can detect.",
          fx(pg$gap), fx(pg$gap_lo), fx(pg$gap_hi))
} else "These data cannot separate the effect of ancestry from the effect of size."

co <- function(w, m) one(calo, window == w, model == m)
under_x <- co(W_OOT, "glm")$observed / co(W_OOT, "glm")$mean_predicted
bins_above <- sum(cal$observed > cal$mean_p); bins_total <- nrow(cal)

# ---- venues ----
cafes <- cafes |> mutate(g = ifelse(group_type == "chain", "chain", "other"),
                         kind = case_when(group_type == "chain" ~ chain,
                                          group_type == "small_multi_site_group" ~ "Small multi-site groups",
                                          TRUE ~ "Independents"))
mapped <- filter(cafes, !is.na(lat), !is.na(lon))
n_all <- nrow(cafes); n_map <- nrow(mapped); n_chain <- sum(cafes$g == "chain"); n_other <- n_all - n_chain
st_n <- table(cafes$status); n_states <- n_distinct(cafes$state); n_chains <- n_distinct(cafes$chain, na.rm = TRUE)
last_month <- format(max(as.Date(cafes$last_confirmed), na.rm = TRUE), "%B %Y")
stopifnot(sum(st_n) == n_all)
chain_names <- names(sort(table(cafes$chain[cafes$g == "chain"]), decreasing = TRUE))   # largest chain first
chain_list <- paste0(paste(esc(head(chain_names, -1)), collapse = ", "), " and ", esc(tail(chain_names, 1)))

# ---- map files ----
dir_json <- function(x, f) write_json(x, file.path(dist, f), auto_unbox = TRUE, na = "null", digits = NA)
pts <- mapped |> transmute(id = cafe_id, n = coalesce(chain, name), k = kind, g = g, c = city, s = state, st = status,
                           x = round(lon, 3), y = round(lat, 3))
dir_json(pts, "cafes.json")
stopifnot(nrow(venues_out) == n_all)
write_csv(venues_out, file.path(dist, "yemeni-coffee-venues.csv"), na = "")
invisible(file.copy(file.path("data", c("DATACARD.md", "CODEBOOK.md", "METHODOLOGY.md", "yemeni-coffee-codebook.pdf", "yemeni-coffee-methodology.pdf")), dist))

# cumulative venues by year: the fewest that could have opened by each year end (every date at its latest) and the most
# (every date at its earliest). Coming-soon stores are not counted; closed stores are, because they did open.
opened <- cafes |> filter(status != "coming_soon")
yr_end <- function(y) as.Date(sprintf("%d-12-31", y))
g_years <- seq(as.integer(format(min(as.Date(opened$date_lower)), "%Y")), as.integer(format(max(as.Date(cafes$last_confirmed), na.rm = TRUE), "%Y")))
growth <- tibble(year = g_years,
                 lo = vapply(g_years, function(y) sum(as.Date(opened$date_upper) <= yr_end(y)), 1L),
                 hi = vapply(g_years, function(y) sum(as.Date(opened$date_lower) <= yr_end(y)), 1L))
stopifnot(tail(growth$lo, 1) == nrow(opened), tail(growth$hi, 1) == nrow(opened), all(growth$lo <= growth$hi))
state_name <- c(setNames(state.name, state.abb), DC = "District of Columbia")
by_state <- cafes |> group_by(state) |> summarise(all = n(), chain = sum(g == "chain"), other = sum(g == "other"), .groups = "drop") |> arrange(desc(all), state) |>
  mutate(name = unname(state_name[state]))
stopifnot(!anyNA(by_state$name))

sf_use_s2(FALSE)
cty <- st_read("data/raw/geo/cb_2023_county/cb_2023_us_county_500k.shp", quiet = TRUE)
states <- cty |> filter(as.integer(STATEFP) <= 56) |> group_by(state = STUSPS) |> summarise(.groups = "drop") |>
  st_transform(3857) |> st_simplify(dTolerance = 5000, preserveTopology = TRUE) |> st_transform(4326) |> st_make_valid()
tmp <- tempfile(fileext = ".json")
st_write(states, tmp, layer = "us_states", driver = "GeoJSON", layer_options = "COORDINATE_PRECISION=2", quiet = TRUE)
writeLines(minify(paste(readLines(tmp, warn = FALSE), collapse = "")), file.path(dist, "us-states.json"))

# ---- forecast ----
state_part <- sub("^.*, ", "", fc$cbsa_title)
fc <- fc |> mutate(states = strsplit(state_part, "-"), ct = vapply(strsplit(state_part, "-"), function(s) "CT" %in% s, NA),
                   city1 = sub("-.*$", "", sub(",.*$", "", cbsa_title)),
                   label = paste0(city1, ", ", vapply(strsplit(state_part, "-"), `[`, "", 1)))
top <- fc |> arrange(rank) |> slice_head(n = K)
stopifnot(!anyNA(top$baseline_rank), !anyNA(top$ct))

# metro-area points: an interior point of the union of each metro area's counties (2023 delineation)
deli <- list.files("data/raw/census/geo", "xlsx$", full.names = TRUE)[1]
dl <- read_excel(deli, skip = 2) |> filter(!is.na(`FIPS County Code`)) |>
  transmute(cbsa_code = as.character(`CBSA Code`), geoid = paste0(`FIPS State Code`, `FIPS County Code`))
mc <- cty |> inner_join(filter(dl, cbsa_code %in% top$cbsa_code), by = c(GEOID = "geoid")) |>
  group_by(cbsa_code) |> summarise(.groups = "drop") |> st_point_on_surface() |> suppressWarnings()
xy <- st_coordinates(mc)
mc_pts <- tibble(cbsa_code = mc$cbsa_code, lon = round(xy[, 1], 3), lat = round(xy[, 2], 3))
stopifnot(setequal(mc_pts$cbsa_code, top$cbsa_code))
top <- left_join(top, mc_pts, by = "cbsa_code")

fc_json <- top |> transmute(rank, code = cbsa_code, title = cbsa_title, label, ct, announced,
                            glm = round(glm_hazard, 4), xgb = round(xgb_hazard, 4), share = round(top20_share, 2),
                            base_rank = baseline_rank, arab_other, x = lon, y = lat)
dir_json(list(k = K, total = nrow(fc), n_draws = n_draws, year = fy, metros = fc_json), "forecast.json")

in_both <- sum(top$baseline_rank <= K)
big_gap <- top |> mutate(d = baseline_rank - rank) |> arrange(desc(d)) |> slice_head(n = 3)
big_items <- sprintf("%s (hazard logit rank %d, ancestry rank %d)", big_gap$city1, big_gap$rank, big_gap$baseline_rank)
big_txt <- paste0(paste(head(big_items, -1), collapse = ", "), ", and ", tail(big_items, 1))
ct_main <- one(sens, table == "gap", grepl("^main", variant), window == W_ALL, model == "glm", metric == "auc")
ct_drop <- one(sens, table == "gap", grepl("Connecticut", variant), window == W_ALL, model == "glm", metric == "auc")
any_kind <- one(sens, table == "gap", grepl("any kind", variant), window == W_ALL, model == "glm", metric == "auc")

# ---- results file for the charts ----
labels <- c(base = "Other Arab ancestry alone (baseline)", base_pop = "Population alone", glm = "Hazard logit",
            xgb = "Boosted trees", glm_year = "Hazard logit plus linear year (extra variant)",
            glm_ic = "Interval-censored logit", base_rate = "Constant hazard")
r4 <- function(x) round(x, 5)
win_info <- lapply(c(pooled = W_ALL, oot = W_OOT, early = W_EARLY), function(w) {
  e <- ew(w)
  list(window = w, label = win_text(w), years = win_years(w), events = round(e$events_median),
       events_lo = round(e$events_lo), events_hi = round(e$events_hi), p20_ceiling = r4(e$p20_ceiling))
})
metrics <- met |> filter(window %in% c(W_ALL, W_OOT, W_EARLY), metric %in% c("p20", "brier", "auc")) |>
  transmute(window, model, metric, est = r4(estimate), lo = r4(boot_lo), hi = r4(boot_hi))
gaps <- gap |> filter(window %in% c(W_ALL, W_OOT, W_EARLY), metric %in% c("p20", "brier", "auc")) |>
  transmute(window, model, metric, gap = r4(gap), lo = r4(gap_lo), hi = r4(gap_hi), verdict, share_better)
origins <- by_origin |> transmute(origin, train = round(train_events_median), train_lo = round(train_events_lo),
                                  train_hi = round(train_events_hi), test = round(test_events_median),
                                  test_lo = round(test_events_lo), test_hi = round(test_events_hi))
years <- by_year |> transmute(year, events = round(events_median), lo = round(events_lo), hi = round(events_hi),
                              at_risk = round(at_risk_median))
cal_bins <- cal |> transmute(model, bin, p = signif(mean_p, 4), obs = signif(observed, 4), lo = signif(lo, 4),
                             hi = signif(hi, 4), n = round(n), events = round(events, 1))
cal_over <- calo |> filter(window %in% c(W_ALL, W_OOT, W_EARLY)) |>
  transmute(window, model, predicted = signif(mean_predicted, 4), observed = signif(observed, 4))
kinds <- cafes |> group_by(k = kind) |> summarise(n = n(), mapped = sum(!is.na(lat) & !is.na(lon)), .groups = "drop") |>
  arrange(k %in% c("Small multi-site groups", "Independents"), desc(n))
imp_lab <- c(log_arab_other = "Other Arab ancestry", log_college = "College enrollment", log_exposure = "Nearby Yemeni cafes",
             log_yemeni = "Yemeni ancestry", franchise = "Nearby chains")
imp_ord <- cf |> filter(model == "xgb_mean_abs_shap") |> arrange(desc(estimate)) |> pull(term)   # both panels follow the trees' order
imp <- cf |> filter(model %in% c("glm", "xgb_mean_abs_shap"), term != "(Intercept)")
stopifnot(setequal(imp_ord, names(imp_lab)), setequal(imp$term, names(imp_lab)), !anyNA(c(imp$estimate, imp$lo, imp$hi)))
importance <- imp |> transmute(model = ifelse(model == "glm", "glm", "xgb"), term, label = unname(imp_lab[term]),
                               est = signif(estimate, 4), lo = signif(lo, 4), hi = signif(hi, 4), o = match(term, imp_ord)) |>
  arrange(model, o) |> select(-o)
dir_json(list(k = K, n_draws = n_draws, n_boot = n_boot, labels = as.list(labels), windows = win_info, kinds = kinds,
              metrics = metrics, gaps = gaps, origins = origins, years = years,
              calibration = cal_bins, calibration_overall = cal_over,
              growth = list(rows = growth, soon = as.integer(st_n[["coming_soon"]]), closed = as.integer(st_n[["closed"]]), total = n_all, fetched = last_month),
              states = by_state, importance = importance), "results.json")

# ---- numbers used in the text ----
e_all <- ew(W_ALL); e_oot <- ew(W_OOT); e_early <- ew(W_EARLY)
yo <- win_years(W_OOT); ya <- win_years(W_ALL)
at_risk0 <- one(by_year, year == yr0)$at_risk_median
bt <- filter(gap, window == W_OOT, verdict == "better than baseline")
stopifnot(nrow(bt) == 1, bt$model == "glm_year", bt$metric == "brier")   # the text names this one verdict
yr_gap <- function(w, k) one(gap, window == w, model == "glm_year", metric == k)
icg <- one(gap, window == W_OOT, model == "glm_ic", metric == "auc")
n_cmp_sens <- sum(!is.na(sens$verdict)); n_cmp_better <- sum(sens$verdict == "better than baseline", na.rm = TRUE)
n_cmp_worse <- sum(sens$verdict == "worse than baseline", na.rm = TRUE)
scen <- filter(sens, table == "gap", model == "glm", metric == "auc", window == W_ALL, grepl("^scenario", variant))
low <- filter(cafes, date_confidence == "low")
low_yrs <- median(as.numeric(as.Date(low$date_upper) - as.Date(low$date_lower)), na.rm = TRUE) / 365.25
yr_multi <- min(filter(by_year, events_median > 1)$year); early_max <- max(filter(by_year, year < yr_multi)$events_median)
mi <- filter(cafes, state == "MI"); buf <- filter(cafes, state == "NY", city == "Buffalo")
vis <- one(fc, grepl("^Visalia", cbsa_title))
n_param <- sum(cf$model == "glm")
overlap <- function(w) all(vapply(c("p20", "brier", "auc"), function(k) {
  b <- one(met, window == w, model == "base", metric == k)
  all(vapply(c("glm", "xgb", "base_pop"), function(m) { r <- one(met, window == w, model == m, metric == k); r$boot_lo <= b$boot_hi && r$boot_hi >= b$boot_lo }, NA))
}, NA))

# fitted hazard-logit equation for the math block (final origin, medians across draws)
b_glm <- setNames(cf$estimate[cf$model == "glm"], cf$term[cf$model == "glm"])
z_sym <- c(log_arab_other = "arab", log_yemeni = "yemeni", log_college = "college", log_exposure = "exposure", franchise = "chains")
eq_terms <- vapply(names(z_sym), function(v) sprintf('<mo>%s</mo><mn>%s</mn><msub><mi>z</mi><mtext>%s</mtext></msub>',
  ifelse(b_glm[[v]] < 0, "&minus;", "+"), formatC(abs(b_glm[[v]]), format = "f", digits = 2), z_sym[[v]]), character(1))
eq_fit <- paste0('<math display="block"><mrow><msub><mover><mi>&eta;</mi><mo>^</mo></mover><mrow><mi>i</mi><mi>t</mi></mrow></msub><mo>=</mo>',
  ifelse(b_glm[["(Intercept)"]] < 0, "<mo>&minus;</mo>", ""), '<mn>', formatC(abs(b_glm[["(Intercept)"]]), format = "f", digits = 2), '</mn>',
  paste(eq_terms, collapse = ""), '</mrow></math>')
if (any(is.na(b_glm[c("(Intercept)", names(z_sym))]))) stop("Missing hazard-logit coefficient for the math block.")

N <- list(
  copied = date_long, eq_fit = eq_fit, n_per_draw = nf(n_boot / n_draws), commit = prov$commit, dirty = ifelse(isTRUE(prov$dirty), ", with uncommitted changes", ""),
  k = K, yr0 = yr0, yr1 = yr1, fy = fy, at_risk0 = at_risk0, n_draws = n_draws, n_boot = nf(n_boot), n_fc = nf(nrow(fc)),
  win_all = win_text(W_ALL), win_oot = win_text(W_OOT), win_early = win_text(W_EARLY),
  y_all_0 = ya[1], y_all_1 = ya[2], y_oot_0 = yo[1], y_oot_1 = yo[2], y_oot_train = yo[1] - 1,
  n_better = n_better, n_cmp = nrow(mg),
  events_all = round(e_all$events_median), events_all_rng = rng(e_all$events_lo, e_all$events_hi),
  events_oot = round(e_oot$events_median), events_oot_rng = rng(e_oot$events_lo, e_oot$events_hi),
  events_early = round(e_early$events_median), events_early_rng = rng(e_early$events_lo, e_early$events_hi),
  p20_ceil_all = fx(e_all$p20_ceiling), p20_ceil_oot = fx(e_oot$p20_ceiling),
  auc_base = val(W_ALL, "base", "auc"), p20_base = val(W_ALL, "base", "p20"),
  auc_glm = val(W_ALL, "glm", "auc"), p20_glm = val(W_ALL, "glm", "p20"),
  auc_xgb = val(W_ALL, "xgb", "auc"), p20_xgb = val(W_ALL, "xgb", "p20"),
  auc_pop = val(W_ALL, "base_pop", "auc"), p20_pop = val(W_ALL, "base_pop", "p20"),
  pop_sentence = pop_sentence,
  under_x = sprintf("%.1f", under_x), obs_oot = fx(co(W_OOT, "glm")$observed, 4),
  pred_glm_oot = fx(co(W_OOT, "glm")$mean_predicted, 4), pred_xgb_oot = fx(co(W_OOT, "xgb")$mean_predicted, 4),
  pred_year_oot = fx(co(W_OOT, "glm_year")$mean_predicted, 4), pred_ic_oot = fx(co(W_OOT, "glm_ic")$mean_predicted, 4),
  pred_year_early = fx(co(W_EARLY, "glm_year")$mean_predicted, 4), obs_early = fx(co(W_EARLY, "glm_year")$observed, 4),
  bins_above = ifelse(bins_above == bins_total, paste("all", bins_total), paste(bins_above, "of the", bins_total)),
  n_map = nf(n_map), n_all = nf(n_all), n_chains = n_chains, n_chain = nf(n_chain), n_other = nf(n_other),
  n_open = nf(st_n[["open"]]), n_soon = nf(st_n[["coming_soon"]]), n_closed = nf(st_n[["closed"]]),
  n_states = n_states, n_nopt = nf(n_all - n_map), last_month = last_month,
  in_both = in_both, out_both = K - in_both, big_txt = big_txt, n_ct_top = sum(top$ct), n_announced = sum(top$announced),
  ct_auc_main = fx(ct_main$estimate), ct_auc_drop = fx(ct_drop$estimate),
  year_brier_oot = fx(abs(bt$gap), 4), year_brier_oot_lo = fx(bt$gap_lo, 4), year_brier_oot_hi = fx(bt$gap_hi, 4),
  year_brier_all = fx(yr_gap(W_ALL, "brier")$gap, 4), year_brier_all_lo = fx(yr_gap(W_ALL, "brier")$gap_lo, 4),
  year_brier_all_hi = fx(yr_gap(W_ALL, "brier")$gap_hi, 4),
  year_auc_oot = fx(yr_gap(W_OOT, "auc")$gap, 4), year_auc_oot_lo = fx(yr_gap(W_OOT, "auc")$gap_lo, 4),
  year_auc_oot_hi = fx(yr_gap(W_OOT, "auc")$gap_hi, 4),
  ic_auc_gap = fx(abs(icg$gap)), ic_auc_lo = fx(icg$gap_lo), ic_auc_hi = fx(icg$gap_hi),
  n_cmp_sens = n_cmp_sens, n_cmp_better = n_cmp_better, n_cmp_worse = n_cmp_worse, n_cmp_flat = n_cmp_sens - n_cmp_better - n_cmp_worse,
  chain_list = chain_list,
  whiskers = if (overlap(W_ALL)) "The score charts below put each model's own score next to the baseline's, and every interval overlaps the baseline's shaded band; because the models and the baseline are scored on the same metro areas, the gap charts above are the sharper test."
             else "In the score charts below, some intervals sit clear of the baseline's shaded band; the gap charts above show the verdicts.",
  detroit_share = dc_grab("holds about ([0-9]+)% of the 2024 Yemeni PUMS estimate"),
  dc_version = dc_grab("Version of ([0-9-]+)"),
  n_low = nf(nrow(low)), pct_low = pct(nrow(low) / n_all), low_yrs = round(low_yrs), n_scen_worse = sum(scen$verdict == "worse than baseline"),
  n_scen = nrow(scen), n_mi = nrow(mi), n_buf = nrow(buf), buf_kind = if (nrow(buf) == 1) ifelse(buf$g == "chain", "a chain store", "an independent") else ifelse(all(buf$g == "chain"), "all of them chain stores", "including independents"),
  vis_rank = ordn(vis$rank), vis_base = ordn(vis$baseline_rank),
  n_param = n_param, train_min = round(min(by_origin$train_events_median)), train_max = round(max(by_origin$train_events_median)),
  yr_multi = yr_multi, early_max = round(early_max), early_max_cafe = plural(round(early_max), "cafe"),
  any_auc = fx(any_kind$estimate), any_lo = fx(any_kind$boot_lo), any_hi = fx(any_kind$boot_hi),
  cl_n = sum(cafes$status == "closed"), cl_word = plural(sum(cafes$status == "closed"), "store")
)

# ---- tables (static HTML, so they read without JavaScript) ----
metric_cell <- function(r, d) sprintf('%s <span class="dp-range">%s</span>', fx(r$estimate, d), ci(r$boot_lo, r$boot_hi, d))
metric_table <- function(w, models, caption) {
  e <- ew(w)
  evt <- sprintf('%s <span class="dp-range">(%s)</span>', round(e$events_median), rng(e$events_lo, e$events_hi))
  rows <- vapply(models, function(m) {
    g <- function(k) one(met, window == w, model == m, metric == k)
    sprintf('<tr><th scope="row">%s</th><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>', esc(labels[[m]]),
            metric_cell(g("p20"), 3), metric_cell(g("brier"), 4), metric_cell(g("auc"), 3), evt)
  }, character(1))
  rc <- one(met, window == w, model == "base_rate", metric == "brier")
  rows <- c(rows, sprintf('<tr><th scope="row">Constant hazard (same score everywhere)</th><td class="dp-range">no ranking</td><td>%s</td><td class="dp-range">no ranking</td><td>%s</td></tr>', metric_cell(rc, 4), evt))
  paste0('<div class="table-responsive"><table class="dp-table"><caption>', caption,
         '</caption><thead><tr><th scope="col">Model</th><th scope="col">Precision at 20</th><th scope="col">Brier score (lower is better)</th><th scope="col">AUC</th><th scope="col">First cafes in window (median, 2.5 to 97.5%)</th></tr></thead><tbody>',
         paste(rows, collapse = ""), '</tbody></table></div>')
}
gap_table <- function(w, models, caption) {
  mets <- c(p20 = "Precision at 20", brier = "Brier score", auc = "AUC")
  rows <- vapply(models, function(m) {
    cells <- vapply(names(mets), function(k) {
      r <- one(gap, window == w, model == m, metric == k)
      { dg <- if (k == "brier") 5 else 4; sprintf('%s <span class="dp-range">%s</span><br><span class="dp-range">%s</span>', fx(r$gap, dg), ci(r$gap_lo, r$gap_hi, dg), sub(" from baseline", "", r$verdict)) }
    }, character(1))
    sprintf('<tr><th scope="row">%s</th><td>%s</td><td>%s</td><td>%s</td></tr>', esc(labels[[m]]), cells[1], cells[2], cells[3])
  }, character(1))
  paste0('<div class="table-responsive"><table class="dp-table"><caption>', caption, '</caption><thead><tr><th scope="col">Model</th><th scope="col">',
         paste(mets, collapse = '</th><th scope="col">'), '</th></tr></thead><tbody>', paste(rows, collapse = ""), '</tbody></table></div>')
}
fc_rows <- vapply(seq_len(nrow(top)), function(i) {
  r <- top[i, ]
  tags <- c(if (r$ct) '<span class="tag tag-ct" title="Connecticut: earlier training years use approximated county data">CT, approximated data</span>',
            if (r$announced) '<span class="tag tag-soon">Chain store listed as coming soon</span>')
  # the tags sit under the metro name, so a phone shows them without scrolling sideways
  sprintf('<tr><td>%d</td><th scope="row">%s%s%s</th><td>%s</td><td>%s</td><td>%s</td><td>%d</td></tr>',
          r$rank, esc(r$cbsa_title), ifelse(r$ct, '<sup class="ct" aria-hidden="true">*</sup>', ""),
          ifelse(length(tags), paste0('<span class="tags">', paste(tags, collapse = " "), "</span>"), ""),
          fx(r$glm_hazard), fx(r$xgb_hazard), pct(r$top20_share), r$baseline_rank)
}, character(1))
t_forecast <- paste0('<p class="small yc-scrollhint">Scroll the table sideways to see the boosted-trees score, the share of date draws and the rank by ancestry.</p>', '<div class="table-responsive" id="yc-t-forecast" tabindex="0" role="region" aria-label="Draft top ', K, ' table; scrolls sideways on a narrow screen"><table class="dp-table dp-forecast"><caption class="visually-hidden">Draft top ', K, ' metro areas, not released; the scores are a ranking and not chances.</caption><thead><tr><th scope="col">Rank</th><th scope="col">Metro area</th><th scope="col">Hazard-logit score</th><th scope="col">Boosted-trees score</th><th scope="col">Date draws in the top ',
  K, '</th><th scope="col">Rank by ancestry</th></tr></thead><tbody>', paste(fc_rows, collapse = ""), '</tbody></table></div>',
  '<p class="small">Draft ranking, not released. Each score is a mean across ', n_draws, ' date draws, from models trained on ', yr0, ' to ', yr1,
  ' data.</p>')
mods <- c("base", "base_pop", "glm", "xgb", "glm_year")
cal_rows <- vapply(c(W_EARLY, W_ALL, W_OOT), function(w) {
  cell <- function(m) fx(co(w, m)$mean_predicted, 4)
  sprintf('<tr><th scope="row">%s</th><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>', win_text(w), fx(co(w, "glm")$observed, 4), cell("glm"), cell("xgb"), cell("glm_year"))
}, character(1))
t_cal <- paste0('<div class="table-responsive"><table class="dp-table"><caption>Rates are per metro area and year.</caption><thead><tr><th scope="col">Test years</th><th scope="col">Observed rate</th><th scope="col">Hazard logit</th><th scope="col">Boosted trees</th><th scope="col">Hazard logit plus linear year</th></tr></thead><tbody>',
                paste(cal_rows, collapse = ""), '</tbody></table></div>')
cal_bin_rows <- vapply(seq_len(nrow(cal)), function(i) {
  r <- cal[i, ]
  sprintf('<tr><th scope="row">%s</th><td>%d</td><td>%s</td><td>%s <span class="dp-range">%s</span></td><td>%s</td></tr>',
          esc(labels[[r$model]]), r$bin, fx(r$mean_p, 4), fx(r$observed, 4), ci(r$lo, r$hi, 4), nf(r$n))
}, character(1))
t_calbins <- paste0('<div class="table-responsive" tabindex="0" role="region" aria-label="Calibration groups table; scrolls sideways on a narrow screen"><table class="dp-table"><caption>Each model\'s six risk groups in the test years ', win_text(W_ALL),
  ': mean predicted hazard against the observed first-cafe rate, with 95% intervals and the number of metro-area-years in the group (median across date draws).</caption><thead><tr><th scope="col">Model</th><th scope="col">Risk group (1 is lowest)</th><th scope="col">Mean predicted hazard</th><th scope="col">Observed rate</th><th scope="col">Metro-area-years</th></tr></thead><tbody>',
  paste(cal_bin_rows, collapse = ""), '</tbody></table></div>')
t_states <- paste0('<div class="table-responsive"><table class="dp-table"><thead><tr><th scope="col">State</th><th scope="col">All venues</th><th scope="col">Chain stores</th><th scope="col">Independents and small groups</th></tr></thead><tbody>',
                   paste(sprintf('<tr><th scope="row">%s</th><td>%d</td><td>%d</td><td>%d</td></tr>', by_state$state, by_state$all, by_state$chain, by_state$other), collapse = ""), '</tbody></table></div>')
ven <- cafes |> arrange(state, city, name)
status_txt <- c(open = "Open", coming_soon = "Coming soon", closed = "Closed")
t_venues <- paste0('<div class="table-responsive"><table class="dp-table"><caption class="visually-hidden">Every venue in the dataset</caption><thead><tr><th scope="col">Venue</th><th scope="col">City</th><th scope="col">State</th><th scope="col">Type</th><th scope="col">Status</th></tr></thead><tbody>',
                   paste(sprintf('<tr><th scope="row">%s</th><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>', esc(ven$name), esc(ifelse(is.na(ven$city), "Not listed", ven$city)), esc(ven$state), esc(ven$kind), unname(status_txt[ven$status])), collapse = ""), '</tbody></table></div>')
g_cell <- function(i) sprintf('<tr><th scope="row">%d</th><td>%d</td><td>%d</td></tr>', growth$year[i], growth$lo[i], growth$hi[i])
t_growth <- paste0('<div class="table-responsive"><table class="dp-table"><caption>Venues that had opened by the end of each year, not counting the ', st_n[["coming_soon"]], ' listed as coming soon; closed stores are counted. Confirmed open counts venues a dated source shows by the end of the year; the second column adds every venue whose uncertain opening date could fall by then.</caption><thead><tr><th scope="col">Year</th><th scope="col">Confirmed open</th><th scope="col">Most that could have been open</th></tr></thead><tbody>',
                   paste(vapply(seq_len(nrow(growth)), g_cell, ""), collapse = ""), '</tbody></table></div>')
imp_rows <- vapply(imp_ord, function(tm) {
  a <- importance[importance$model == "glm" & importance$term == tm, ]; b <- importance[importance$model == "xgb" & importance$term == tm, ]
  sprintf('<tr><th scope="row">%s</th><td>%s <span class="dp-range">%s</span></td><td>%s <span class="dp-range">%s</span></td></tr>',
          esc(a$label), fx(a$est, 2), ci(a$lo, a$hi, 2), fx(b$est, 2), ci(b$lo, b$hi, 2))
}, character(1))
t_importance <- paste0('<div class="table-responsive"><table class="dp-table"><caption>What the models lean on: the weight of the hazard logit on each input and the mean absolute SHAP value of the boosted trees, each with the range across date draws (median, 2.5 to 97.5%). The logit weights are not on one scale, because the nearby-chains input is a count and the other inputs are logged counts.</caption><thead><tr><th scope="col">Input</th><th scope="col">Hazard logit weight</th><th scope="col">Boosted trees, mean absolute SHAP</th></tr></thead><tbody>',
                      paste(imp_rows, collapse = ""), '</tbody></table></div>')
tables <- list(
  t_importance = t_importance, t_growth = t_growth, t_dict = t_dict,
  t_forecast = t_forecast, t_cal = t_cal, t_calbins = t_calbins, t_states = t_states, t_venues = t_venues,
  t_pooled_metrics = metric_table(W_ALL, mods, paste0("Pooled backtest, test years ", win_text(W_ALL), ": estimates with 95% intervals.")),
  t_pooled_gaps = gap_table(W_ALL, c("glm", "xgb", "base_pop", "glm_year"), "Gap to the baseline, model minus baseline. For precision and AUC a negative gap means the model did worse; for the Brier score a negative gap means it did better. Each gap is its own estimate, so it can differ slightly from the difference between the scores in the table above."),
  t_oot_metrics = metric_table(W_OOT, c(mods, "glm_ic"), paste0("Out-of-time check, ", win_text(W_OOT), ": estimates with 95% intervals.")),
  t_oot_gaps = gap_table(W_OOT, c("glm", "xgb", "base_pop", "glm_year", "glm_ic"), "Gap to the baseline, model minus baseline. For precision and AUC a negative gap means the model did worse; for the Brier score a negative gap means it did better. Each gap is its own estimate, so it can differ slightly from the difference between the scores in the table above.")
)

# ---- sentences about the draft table ----
top1 <- top[1, ]
dis <- top |> mutate(d = abs(glm_hazard - xgb_hazard)) |> slice_max(d, n = 1, with_ties = FALSE)
ann <- top$city1[top$announced]
ann_list <- if (length(ann) > 1) paste0(paste(head(ann, -1), collapse = ", "), " and ", tail(ann, 1)) else ann
# the two top-3 lists named in the lede: the hazard logit's picks and the plain ancestry ranking's picks among the same at-risk metro areas
pick3 <- function(d) {
  stopifnot(nrow(d) == 3, !anyNA(d$city1), !anyNA(d$ct))
  nm <- paste0(d$city1, ifelse(d$ct, '<sup class="ct">*</sup>', ""))
  paste0(paste(head(nm, -1), collapse = ", "), " and ", tail(nm, 1))
}
glm_pick <- fc |> filter(rank <= 3) |> arrange(rank)
base_pick <- fc |> filter(baseline_rank <= 3) |> arrange(baseline_rank)
stopifnot(identical(as.integer(glm_pick$rank), 1:3), identical(as.integer(base_pick$baseline_rank), 1:3))   # no ties among the top three
N$picks_sentence <- paste0(
  sprintf("If recent years are a guide, the hazard logit ranks %s highest for a first chain cafe in %d, while the plain ranking by Other Arab ancestry would put %s first. ", pick3(glm_pick), fy, pick3(base_pick)),
  "Neither list has been shown to be better than the other, and both are unreleased drafts (see the <a href=\"#forecast\">draft top ", K, "</a>",
  if (any(c(glm_pick$ct, base_pick$ct))) "; the asterisk marks Connecticut metro areas, whose earlier training years rest on approximated data" else "", ").")   # verdict guard above: no model beat the baseline
N$top_city <- top1$city1; N$top_score <- fx(top1$glm_hazard); N$top_pct <- sprintf("%.1f", 100 * top1$glm_hazard)
N$dis_city <- dis$city1; N$dis_glm <- fx(dis$glm_hazard); N$dis_xgb <- fx(dis$xgb_hazard)
N$announced_sentence <- if (length(ann)) {
  sprintf("%d of the top %d (%s) already have a chain store listed as coming soon, marked under the metro name; the models never use that listing, and this page has not tested how often such a listing turns into an opening.", length(ann), K, ann_list)
} else sprintf("None of the top %d has a chain store listed as coming soon.", K)
N$p20_base_n <- round(one(met, window == W_ALL, model == "base", metric == "p20")$estimate * K)

# ---- sentences with verdicts that the text names ----
N$ic_sentence <- if (icg$verdict == "worse than baseline") {
  sprintf("The interval-censored logit, which sums its likelihood over the years each opening could fall in, separates from the baseline on the wrong side: its AUC in %s is %s lower than the baseline's (95%% interval %s to %s).", N$win_oot, N$ic_auc_gap, N$ic_auc_lo, N$ic_auc_hi)
} else "The interval-censored logit, which sums its likelihood over the years each opening could fall in, is not distinguishable from the baseline either."

ic_pred <- co(W_OOT, "glm_ic")$mean_predicted; ic_obs <- co(W_OOT, "glm_ic")$observed
N$ic_cal_sentence <- sprintf("The interval-censored logit, an extra variant that uses each cafe's whole date window, averages %s, %s the observed rate.",
                             fx(ic_pred, 4), if (ic_pred > ic_obs) "above" else "also below")

gm <- gap |> filter(model %in% c("glm", "xgb"), window %in% c(W_ALL, W_OOT))
met_name <- c(p20 = "precision at 20", brier = "Brier score", auc = "AUC")
# Brier gaps are shown as baseline minus model, matching the gap chart (the CSV holds model minus baseline)
gap_range <- function(r) {
  b <- r$metric == "brier"
  c(lo = if (b) -r$gap_hi else r$gap_lo, hi = if (b) -r$gap_lo else r$gap_hi)
}
gap_desc <- function(r) {
  g <- gap_range(r)
  sprintf("the %s's %s gap in %s runs from %s to %s (%s)", tolower(labels[[r$model]]), met_name[[r$metric]], win_text(r$window),
          fx(g[["lo"]], 5), fx(g[["hi"]], 5), if (r$metric == "brier") "baseline minus model" else "model minus baseline")
}

# intervals that end on one side of zero: the verdict guard above means each one falls short of the 2-standard-error bar
excl <- gm |> filter(gap_lo > 0 | gap_hi < 0)
stopifnot(all(excl$borderline))
N$n_excl <- nrow(excl); N$n_incl <- nrow(gm) - nrow(excl)
excl_text <- if (nrow(excl) == 0) "" else paste0(
  if (nrow(excl) == 1) sprintf("One of the %d intervals only just excludes zero: ", nrow(gm))
  else sprintf("%d of the %d intervals only just exclude zero: ", nrow(excl), nrow(gm)),
  paste(vapply(seq_len(nrow(excl)), function(i) sprintf("%s, with a Monte Carlo standard error of %s at the end nearest zero", gap_desc(excl[i, ]), fx(excl$endpoint_se[i], 5)), character(1)), collapse = "; "),
  ". I call a gap a win or a loss only when the end of its interval nearest zero clears zero by two of those standard errors, a standard error being how far that end moves when the date draws are resampled, so ",
  if (nrow(excl) == 1) "this interval stays inconclusive" else "these intervals stay inconclusive",
  ", and a slightly different set of metro areas could put ", if (nrow(excl) == 1) "it" else "them", " across zero.")
N$zero_caption <- if (nrow(excl) == 0) "none of the 12 clears zero." else sprintf("none of the %d is clear enough to count as a win or a loss.", nrow(gm))
N$zero_aria <- if (nrow(excl) == 0) sprintf("All %d intervals include zero.", nrow(gm)) else
  sprintf("%d of the %d intervals include zero; %s only just excludes it, by less than two Monte Carlo standard errors.", N$n_incl, nrow(gm), if (nrow(excl) == 1) "the other one" else sprintf("the other %d", nrow(excl)))
N$zero_clause <- if (nrow(excl) == 0) "includes zero, in the pooled backtest and in the out-of-time check" else
  sprintf("includes zero in %d of the %d comparisons across the pooled backtest and the out-of-time check, and the other %s only just excludes zero without clearing my bar for a win or a loss (described under the gap chart)",
          N$n_incl, nrow(gm), if (nrow(excl) == 1) "one" else nrow(excl))
N$card_zero <- if (nrow(excl) == 0) sprintf("the 95%% interval around the gap included zero in all %d comparisons.", nrow(gm)) else
  sprintf("the 95%% interval around the gap included zero in %d of %d comparisons, and the other %s only just excluded zero without clearing my bar for a win or a loss.",
          N$n_incl, nrow(gm), if (nrow(excl) == 1) "one" else nrow(excl))

# intervals that include zero by a hair
near <- gm |> filter(gap_lo <= 0, gap_hi >= 0, pmin(abs(gap_lo), abs(gap_hi)) / (gap_hi - gap_lo) < 0.02)
near_text <- if (nrow(near) == 0) "" else paste0(
  if (nrow(near) == 1) "One interval only just includes zero: " else sprintf("%d intervals only just include zero: ", nrow(near)),
  paste(vapply(seq_len(nrow(near)), function(i) gap_desc(near[i, ]), character(1)), collapse = "; "),
  ", so a slightly different set of metro areas could have tipped ", if (nrow(near) == 1) "it." else "them.")
N$near_sentence <- paste0(vapply(c(excl_text, near_text)[nzchar(c(excl_text, near_text))], function(s) paste0("<p>", s, "</p>"), character(1)), collapse = "
    ")

# ---- model cards ----
mark <- function(kind, cls) {
  inner <- switch(kind, circle = '<circle r="5.5"/>', square = '<rect x="-5" y="-5" width="10" height="10"/>',
                  triangle = '<polygon points="0,-6.5 6.5,5 -6.5,5"/>', diamond = '<polygon points="0,-7.5 6.5,0 0,7.5 -6.5,0"/>')
  sprintf('<svg class="mk %s" viewBox="-8 -8 16 16" aria-hidden="true">%s</svg>', cls, inner)
}
n_each <- 6L                                  # 3 measures x 2 test periods per main model
stopifnot(all(table(mg$model) == n_each))
n_win <- function(m) sum(mg$verdict[mg$model == m] == "better than baseline")
score <- function(m) sprintf("Its top %d caught %.1f first cafes a year on average; AUC %s", K, one(met, window == W_ALL, model == m, metric == "p20")$estimate * K, val(W_ALL, m, "auc"))
mcard <- function(cls, kind, name, tag, chips, how, result)
  sprintf('<article class="mcard"><h3>%s<span>%s</span><em class="mtag">%s</em></h3><ul class="chips">%s</ul><p>%s</p><p class="mres">%s</p></article>',
          mark(kind, cls), esc(name), esc(tag), paste0("<li>", esc(chips), "</li>", collapse = ""), esc(how), esc(result))
five <- c("Other Arab ancestry", "Yemeni ancestry", "College enrollment", "Nearby Yemeni cafes", "Nearby chains")
pop_res <- sprintf("%s; %s.", score("base_pop"), if (pg$verdict == "worse than baseline") "a little below the baseline on AUC" else "not distinguishable from the baseline")
tables$model_cards <- paste(c(
  mcard("m-base", "square", "Ancestry baseline", "the bar to beat", "Other Arab ancestry",
        "Ranks metro areas by their Other Arab residents. No model.",
        paste0(score("base"), ".")),
  mcard("m-pop", "triangle", "Population only", "second baseline", "Total population",
        "Ranks by size alone, to show how much of the signal is just size.",
        pop_res),
  mcard("m-logit", "circle", "Hazard logit", "main model", five,
        "A standard regression: weighted inputs add up to a yearly chance (a hazard) of a first cafe.",
        sprintf("%s; beats the baseline in %d of %d comparisons.", score("glm"), n_win("glm"), n_each)),
  mcard("m-trees", "diamond", "Boosted trees", "main model", five,
        "Many small decision trees, each correcting the last, give the same yearly chance.",
        sprintf("%s; beats the baseline in %d of %d comparisons.", score("xgb"), n_win("xgb"), n_each)),
  mcard("m-year", "circle", "Hazard logit plus linear year", "extra variant", c(five, "Calendar year"),
        "The hazard logit plus a straight-line trend in year, testing why models under-predict.",
        sprintf("The only win for any model, and outside the 12: its %s Brier score (the average miss of the predicted chances; lower is better) beats the baseline's by %s, with no gain in AUC.", N$win_oot, N$year_brier_oot))
), collapse = "\n")
glm_imp <- importance |> filter(model == "glm")
clear <- glm_imp$label[glm_imp$lo > 0 | glm_imp$hi < 0]
clear_txt <- if (length(clear) == 0) "In the hazard logit every input's range includes zero" else if (length(clear) == 1) sprintf("In the hazard logit only %s keeps its whole range away from zero", clear) else sprintf("In the hazard logit %s keep their whole ranges away from zero", paste(clear, collapse = " and "))
N$imp_sentence <- if (identical(clear, "Other Arab ancestry") && imp_ord[1] == "log_arab_other") {
  sprintf("Both lean mostly on Other Arab ancestry, the baseline's own input (the logit's only range clear of zero); the trees also lean on %s. Leaning on an input is not causing cafes to open.", tolower(imp_lab[[imp_ord[2]]]))
} else sprintf("%s, and the boosted trees lean most on %s. Leaning on an input is not the same as causing cafes to open.", clear_txt, imp_lab[[imp_ord[1]]])
# chart titles that state the finding; each falls back to a neutral title when the data would not support the sentence
N$imp_title <- if (identical(clear, "Other Arab ancestry") && imp_ord[1] == "log_arab_other") "Both models lean mainly on Other Arab ancestry, the ancestry ranking's own input" else "What the models lean on"
N$gaps_title <- if (nrow(excl) == 0) sprintf("All %d gaps to the ancestry baseline have intervals that cross zero", nrow(gm)) else sprintf("None of the %d gaps to the ancestry baseline is clear enough to count as a win or a loss", nrow(gm))
g_rise <- growth$year[which(growth$hi > growth$hi[1])[1]]
N$g_rise <- g_rise
# venues with no dated evidence: their earliest date is the placeholder floor, which sets the upper edge of the band in its first years
is_floor <- vapply(strsplit(cafes$date_source, ";", fixed = TRUE), function(s) "floor_2010" %in% s, NA)
stopifnot(!anyNA(is_floor), any(is_floor), length(unique(as.character(cafes$date_lower[is_floor]))) == 1,
          all(cafes$date_confidence[is_floor] == "low"), all(as.Date(cafes$date_lower[is_floor]) == min(as.Date(opened$date_lower))))
N$n_floor <- sum(is_floor)
N$floor_year <- format(as.Date(cafes$date_lower[is_floor][1]), "%Y")
N$g_year0 <- growth$year[1]
N$g_pre <- growth$hi[growth$year == 2019]
N$g_total <- tail(growth$lo, 1)
N$g_post <- N$g_total - N$g_pre
N$g_hi0 <- growth$hi[1]
g0 <- one(growth, year == yr0)
N$g_aria <- sprintf("At the end of %d between %d and %d venues had opened, depending on each opening date inside its window; by the %s snapshot, %d had, and %d more are listed as coming soon.",
                    yr0, g0$lo, g0$hi, last_month, tail(growth$lo, 1), st_n[["coming_soon"]])

# ---- the limits list ----
scen_txt <- if (N$n_scen_worse == N$n_scen) {
  sprintf("In all %d single-date runs the hazard logit's pooled AUC is below the baseline's, so no date assumption I tried made the extra inputs help.", N$n_scen)
} else sprintf("In %d of %d single-date runs the hazard logit's pooled AUC is below the baseline's, so whether the extra inputs add anything to the ancestry ranking depends on the date assumptions.", N$n_scen_worse, N$n_scen)
lim <- function(id, title, short, full)
  sprintf('<li><strong>%s</strong> %s<details class="more" id="%s"><summary>Details</summary><p>%s</p></details></li>', title, short, id, full)
li <- c(
  lim("lim-counts", "Small event counts.",
      sprintf("The backtest rests on %s first cafes (%s across date draws), so every interval is wide.", N$events_all, N$events_all_rng),
      sprintf("The pooled backtest rests on %s first cafes (%s across date draws) and the out-of-time check on %s (%s); the earlier test years %s have only %s (%s). Before %d the panel has at most %s first %s a year. The hazard logit has %d numbers to estimate (one per input plus a baseline level) and a median of %s to %s first cafes to learn from each time it is retrained, so its estimated effects are unstable, and the boosted trees have even less to learn from. Adding or dropping one metro area can move any measure noticeably, which is why every interval on this page is wide. My intervals also ignore the uncertainty that comes from fitting the models, so they may be too narrow.",
              N$events_all, N$events_all_rng, N$events_oot, N$events_oot_rng, N$win_early, N$events_early, N$events_early_rng,
              yr_multi, N$early_max, N$early_max_cafe, n_param, N$train_min, N$train_max)),
  lim("lim-dates", "Uncertain opening dates.",
      sprintf("No cafe has one known opening date, so I redrew every date %d times.", n_draws),
      sprintf("No cafe has a single known opening date. For %s of %s venues (%s) the window is low confidence, and the typical low-confidence window is about %d years wide, because the Internet Archive holds few early copies of the chains' store-locator pages. I handled this by redrawing every date %d times inside its window and retraining the models each time, so the intervals on this page include date uncertainty. Single date assignments (all earliest, all latest, all at the midpoint) are scenarios and not bounds. %s",
              N$n_low, N$n_all, N$pct_low, N$low_yrs, n_draws, scen_txt)),
  lim("lim-coverage", "Coverage gaps.",
      "Independents are under-counted, and Michigan appears only through chain stores.",
      sprintf("Michigan appears in the file only through chain stores: all %d Michigan venues are chain stores and none is an independent, even though my draft data card places about %s%% of the national Yemeni-ancestry estimate in the Detroit-Warren-Dearborn area. Buffalo has %s in the city itself, %s, and the news sites that could have shown whether the search missed Buffalo venues blocked my check. Visalia has no chain store in the file, and the hazard logit ranks Visalia %s in the draft forecast (%s by Other Arab ancestry). My draft data card lists Buffalo and Visalia as the fourth and fifth largest Yemeni-ancestry metro areas. Independents are the main gap, because their listings depend on OpenStreetMap volunteers, so the map shows a minimum count and not the full picture.",
              N$n_mi, N$detroit_share, paste(N$n_buf, plural(nrow(buf), "venue", "venues")), N$buf_kind, N$vis_rank, N$vis_base)),
  lim("lim-closures", "Closures are invisible.",
      sprintf("Only %d closed %s appear, so the models learn mostly from stores that lasted.", N$cl_n, N$cl_word),
      sprintf("The venue list is a snapshot from %s. Only %d closed %s appear, found by comparing older Internet Archive captures, and a store that opened and closed between two captures never appears. The two inputs that count nearby cafes and nearby chains treat closed stores as still open, because the data have no closing dates, so the models learn mostly from stores that lasted long enough to be found, which is a survivorship bias.",
              last_month, N$cl_n, N$cl_word)),
  lim("lim-ancestry", "Arab ancestry is measured indirectly.",
      "The census has no Arab race category, so the ancestry inputs rest on a self-reported ancestry question.",
      "The census race question has no Arab or Middle Eastern category, so most Arab Americans are counted as White and race data cannot identify them. The models instead use the American Community Survey's open-ended ancestry question, where people write in their origin. The baseline and the main ancestry input come from the \"Other Arab\" line of table B04006, which folds Yemeni ancestry together with other smaller Arab groups, so the baseline measures a broad Arab presence rather than a Yemeni community specifically. The Yemeni input counts people who wrote Yemeni in the Census Bureau's sample microdata. Both counts are floors, because many people of Arab origin write \"American\" or leave the question blank, and both are noisy in small metro areas, where the models use the estimates without their margins of error. A Middle Eastern or North African category added to the federal standards in 2024 may measure this population directly in later data. Section 12 of the methodology has the full note."),
  lim("lim-outcome", "The outcome is chain diffusion, not community presence.",
      "A first chain cafe shows where a chain opens, not where Yemeni communities are.",
      sprintf("The outcome is the first store of a tracked chain in a metro area, so even a good forecast would show only where a chain might open, which depends on franchise networks, real estate and chain strategy as much as on where Yemeni Americans live. A metro area with a long-standing Yemeni community and no chain cafe counts as no event. Counting the first venue of any kind, independents included, as an extra check gives a hazard logit AUC gap to the baseline of %s (95%% interval %s to %s), again not distinguishable from zero. \"Yemeni\" in the data means presented as Yemeni, because no row documents who owns the venue.",
              N$any_auc, N$any_lo, N$any_hi))
)
tables$li_limits <- paste(li, collapse = "\n")
# a table that scrolls sideways has to take keyboard focus, so it can be scrolled without a mouse
tables <- lapply(tables, function(x) gsub('<div class="table-responsive">', '<div class="table-responsive" tabindex="0" role="region" aria-label="Data table; scrolls sideways on a narrow screen">', x, fixed = TRUE))

# ---- fill the template ----
tpl <- paste(readLines(file.path(site_dir, "template", "index.html"), encoding = "UTF-8"), collapse = "\n")
vals <- c(lapply(N, as.character), tables)
tokens <- unique(regmatches(tpl, gregexpr("\\{\\{[a-z0-9_]+\\}\\}", tpl))[[1]])
missing <- setdiff(gsub("[{}]", "", tokens), names(vals))
if (length(missing)) stop("Template tokens with no value: ", paste(missing, collapse = ", "))
for (t in gsub("[{}]", "", tokens)) tpl <- gsub(paste0("{{", t, "}}"), vals[[t]], tpl, fixed = TRUE)
if (grepl(">NA<|\\bNA\\b</", tpl)) stop("A literal NA reached the page text.")
writeLines(tpl, file.path(dist, "index.html"), useBytes = TRUE)
# the card for the website's Political data page, filled from the same numbers
fill <- function(txt) {
  for (t in unique(gsub("[{}]", "", regmatches(txt, gregexpr("[{][{][a-z0-9_]+[}][}]", txt))[[1]]))) {
    if (is.null(vals[[t]])) stop("Template token with no value: ", t)
    txt <- gsub(paste0("{{", t, "}}"), vals[[t]], txt, fixed = TRUE)
  }
  txt
}
card <- fill(paste(readLines(file.path(site_dir, "template", "card.html"), encoding = "UTF-8"), collapse = "\n"))
writeLines(card, file.path(dist, "political-data-card.html"), useBytes = TRUE)
invisible(file.copy(file.path(site_dir, "template", "yemeni-coffee.js"), file.path(dist, "yemeni-coffee.js")))
invisible(file.copy(file.path(site_dir, "make_site_page.R"), file.path(dist, "make_site_page.R")))

# numbers file: every figure the page text quotes, plus where the copy came from
write_json(c(prov, list(numbers = lapply(N, function(x) if (length(x) == 1) as.character(x) else x))),
           file.path(dist, "numbers.json"), auto_unbox = TRUE, pretty = TRUE)
message("Wrote ", length(list.files(dist)), " files to ", dist)
