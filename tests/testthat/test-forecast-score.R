# Scoring script for the 2027 forecast. Every store below is MADE UP for the test; none is a real venue.

source(here::here("scripts", "score_forecast_2027.R"))

d <- as.Date

# six made-up areas A to F; A and B lead the logit, C and D the trees, E and F the ancestry baseline
fc <- tibble::tibble(
  cbsa_code = LETTERS[1:6], cbsa_name = paste("Made-up area", LETTERS[1:6]),
  logit_rank = c(1, 2, 3, 4, 5, 6), trees_rank = c(3, 4, 1, 2, 5, 6), ancestry_rank = c(5, 6, 3, 4, 1, 2),
  logit_score = c(.6, .5, .4, .3, .2, .1), trees_score = c(.4, .3, .6, .5, .2, .1), ancestry_other_arab = c(10, 20, 30, 40, 60, 50),
  coming_soon_flag = c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE))

mk <- function(cbsa, lo, hi, chain = "ChainX", existing = TRUE, tracked = TRUE)
  tibble::tibble(cbsa_code = cbsa, chain_label = chain, existing = existing, tracked = tracked, lo = d(lo), hi = d(hi))

test_that("hits follow the bounds: certain, possible and opened before the year", {
  st <- dplyr::bind_rows(
    mk("A", "2027-02-01", "2027-03-01"),                          # certain
    mk("B", "2026-12-01", "2027-03-01"),                          # straddles January 1: possible
    mk("C", "2026-03-01", "2026-04-01"),                          # opened before 2027
    mk("C", "2027-05-01", "2027-06-01"),                          # a later store does not make C a 2027 first
    mk("D", "2027-05-01", "2027-06-01", existing = FALSE),        # coming soon or unplaced: ignored
    mk("E", "2027-05-01", "2027-06-01", tracked = FALSE),         # independent venue: ignored
    mk("F", "2027-05-01", "2027-06-01", chain = "NewChain"))      # new chain
  r <- score_forecast(fc, st, chains = "ChainX", k = 2, n_draws = 50)
  a <- r$areas
  expect_equal(a$certain, c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE))
  expect_equal(a$possible, c(TRUE, TRUE, FALSE, FALSE, FALSE, FALSE))
  expect_equal(a$opened_before_year, c(FALSE, FALSE, TRUE, FALSE, FALSE, FALSE))
  expect_equal(a$hit_share[1], 1); expect_equal(a$hit_share[3], 0); expect_equal(a$hit_share[6], 0)
  expect_true(a$hit_share[2] > 0 && a$hit_share[2] < 1)
  m <- r$methods
  expect_equal(m$hits_certain[m$method == "hazard_logit"], 1)
  expect_equal(m$hits_possible[m$method == "hazard_logit"], 2)
  expect_equal(m$hits_possible[m$method == "boosted_trees"], 0)       # C and D lead the trees: no hit
  expect_equal(m$opened_before_year[m$method == "boosted_trees"], 1)
  expect_equal(m$hits_median[m$method == "ancestry_baseline"], 0)
  expect_equal(m$hits_median_excluding_announced[m$method == "hazard_logit"], stats::median(colSums(attr(score_areas(fc, st, chains = "ChainX", n_draws = 50), "hit_matrix")[2, , drop = FALSE])))
  expect_equal(r$context$events_certain, 1); expect_equal(r$context$expected_hits_if_random, 2 * stats::median(r$context$events_median) / 6)
})

test_that("the paired sign test counts hits in one top list only", {
  # A and B lead the logit; E and F lead the baseline. Hits: A and B in 2027, E not.
  st <- dplyr::bind_rows(mk("A", "2027-02-01", "2027-03-01"), mk("B", "2027-02-01", "2027-03-01"), mk("E", "2027-02-01", "2027-03-01"))
  p <- score_forecast(fc, st, chains = "ChainX", k = 2, n_draws = 10)$paired
  l <- p[p$model == "hazard_logit", ]
  expect_equal(c(l$model_only_hits, l$baseline_only_hits, l$both_hits), c(2, 1, 0))
  expect_equal(l$p_sign_two_sided, stats::binom.test(2, 3, 0.5)$p.value)
  expect_match(l$read, "not distinguishable")
  st6 <- mk("C", "2027-02-01", "2027-03-01")
  expect_equal(score_forecast(fc, st6, chains = "ChainX", k = 2, n_draws = 10)$paired$read[1], "no areas in one list only")
})

test_that("a window reaching back before the snapshot is cut at the snapshot", {
  st <- mk("A", "2020-01-01", "2028-03-31")                       # founding-date window: a store of 2027 almost surely
  expect_true(score_areas(fc, st, n_draws = 100)$hit_share[1] > 0.5)
  expect_true(score_areas(fc, st, n_draws = 5)$certain[1] == FALSE && score_areas(fc, st, n_draws = 5)$possible[1])
  old <- mk("A", "2020-01-01", "2026-06-01")                      # a store the snapshot missed stays an earlier opening
  expect_true(score_areas(fc, old, n_draws = 5)$opened_before_year[1])
})

test_that("year boundaries are inclusive", {
  expect_true(score_areas(fc, mk("A", "2027-01-01", "2027-01-01"), n_draws = 3)$certain[1])
  expect_true(score_areas(fc, mk("A", "2027-12-31", "2027-12-31"), n_draws = 3)$certain[1])
  expect_true(score_areas(fc, mk("A", "2026-12-31", "2026-12-31"), n_draws = 3)$opened_before_year[1])
  expect_false(score_areas(fc, mk("A", "2028-01-01", "2028-01-01"), n_draws = 3)$possible[1])
})

test_that("the later-file check stops on a missing chain or old fetch dates", {
  ok <- tibble::tibble(chain = c("A", "B"), status = "open", fetched_at = "2028-04-10T00:00:00Z")
  expect_silent(check_later_file(ok, c("A", "B")))
  expect_error(check_later_file(ok, c("A", "B", "C")), "missing")
  expect_error(check_later_file(dplyr::mutate(ok, fetched_at = "2026-11-19T00:00:00Z"), c("A", "B")), "fetched")
})

test_that("a new chain counts only when no chain list is given", {
  st <- mk("F", "2027-05-01", "2027-06-01", chain = "NewChain")
  expect_equal(sum(score_forecast(fc, st, chains = "ChainX", k = 6, n_draws = 10)$areas$certain), 0)
  expect_equal(sum(score_forecast(fc, st, chains = NULL, k = 6, n_draws = 10)$areas$certain), 1)
})

test_that("scoring is repeatable and the AUC helper is right", {
  st <- mk("B", "2026-12-01", "2027-03-01")
  expect_identical(score_areas(fc, st, n_draws = 20)$hit_share, score_areas(fc, st, n_draws = 20)$hit_share)
  expect_equal(auc_score(c(1, 0, 1, 0), c(.9, .8, .7, .1)), 0.75)
  expect_true(is.na(auc_score(c(0, 0), c(.1, .2))))
})

test_that("the frozen release files hold 333 areas and a fixed top 20 per method", {
  f <- readr::read_csv(here::here("release", "forecast-2027", "forecast_2027_all_areas.csv"), col_types = readr::cols(cbsa_code = "c"), show_col_types = FALSE)
  expect_equal(nrow(f), 333); expect_equal(anyDuplicated(f$cbsa_code), 0)
  expect_equal(sum(f$logit_rank <= 20), 20); expect_equal(sum(f$trees_rank <= 20), 20); expect_equal(sum(f$ancestry_rank <= 20), 20)
  expect_equal(sort(f$logit_rank), 1:333); expect_equal(sort(f$trees_rank), 1:333)
  top <- readr::read_csv(here::here("release", "forecast-2027", "forecast_2027_top20_by_method.csv"), col_types = readr::cols(cbsa_code = "c"), show_col_types = FALSE)
  expect_equal(nrow(top), 60)
  expect_setequal(top$cbsa_code[top$method == "hazard_logit"], f$cbsa_code[f$logit_rank <= 20])
})

# end to end through the geography code, on the frozen venue file plus MADE UP rows
raw <- Sys.getenv("RAW_DIR", here::here("data", "raw"))
have_raw <- length(list.files(file.path(raw, "census", "geo"), "xlsx$")) == 1 && file.exists(file.path(raw, "geo", "cb_2023_county", "cb_2023_us_county_500k.shp"))

test_that("end to end: the frozen file scores zero, and made-up 2027 stores land in the right areas", {
  skip_if_not(have_raw)
  old <- setwd(here::here()); on.exit(setwd(old))
  Sys.setenv(RAW_DIR = raw)
  frozen <- here::here("data", "clean", "yemeni_cafes.csv")
  fc2 <- readr::read_csv(here::here("release", "forecast-2027", "forecast_2027_all_areas.csv"), col_types = readr::cols(cbsa_code = "c"), show_col_types = FALSE)
  r0 <- score_forecast(fc2, build_stores(frozen), chains = readr::read_csv(here::here("release", "forecast-2027", "tracked_chains.csv"), show_col_types = FALSE)$tracked_chain, n_draws = 20)
  expect_equal(r0$context$events_possible, 0)
  # an unplaced tracked store (no point, a ZIP outside the county table) is caught by the script's guard, not dropped
  expect_true(all(build_stores(frozen)$placed[build_stores(frozen)$tracked & build_stores(frozen)$status == "open"]))
  expect_equal(sum(r0$methods$hits_possible), 0)

  cafes <- readr::read_csv(frozen, show_col_types = FALSE, col_types = readr::cols(.default = "c"))
  fake <- function(id, lat, lon, lo, hi, chain = "Haraz") {
    x <- cafes[1, ]; x[1, ] <- NA
    x$cafe_id <- id; x$name <- paste("MADE UP TEST ROW", id); x$chain <- chain; x$venue_type <- "cafe"; x$status <- "open"
    x$lat <- lat; x$lon <- lon; x$date_lower <- lo; x$date_upper <- hi; x
  }
  later <- dplyr::bind_rows(cafes,
    fake("madeup-hartford", "41.7658", "-72.6734", "2027-02-01", "2027-03-01"),          # Hartford, certain
    fake("madeup-pittsburgh", "40.4406", "-79.9959", "2026-12-15", "2027-03-01"),        # Pittsburgh, straddles
    fake("madeup-modesto", "37.6391", "-120.9969", "2026-05-01", "2026-06-01"),          # Modesto, before 2027
    fake("madeup-stlouis", "38.6270", "-90.1994", "2027-04-01", "2027-05-01", "NewChain")) # St. Louis, new chain
  tmp <- tempfile(fileext = ".csv"); readr::write_csv(later, tmp)
  stores <- build_stores(tmp)
  p <- score_forecast(fc2, stores, chains = c("Haraz", "Qamaria"), n_draws = 30)$methods
  l <- p[p$method == "hazard_logit", ]
  expect_equal(l$hits_certain, 1); expect_equal(l$hits_possible, 2); expect_equal(l$opened_before_year, 1)
  s <- score_forecast(fc2, stores, chains = NULL, n_draws = 30)$methods
  expect_equal(s$hits_possible[s$method == "hazard_logit"], 3)       # St. Louis counts only when new chains count
})
