acs_file <- here::here("data", "clean", "acs_cbsa_year.csv")
cov_file <- here::here("output", "acs_county_coverage.csv")

test_that("acs_cbsa_year has one row per CBSA-year with the expected columns", {
  skip_if_not(file.exists(acs_file))
  d <- readr::read_csv(acs_file, col_types = readr::cols(cbsa_code = "c", .default = readr::col_guess()),
                       show_col_types = FALSE)
  need <- c("cbsa_code", "cbsa_title", "cbsa_type", "end_year", "pop_total", "pop_total_moe",
            "arab_total", "arab_total_moe", "arab_other", "arab_other_moe", "college_enrolled",
            "college_enrolled_moe", "yemeni_est", "yemeni_moe", "yemeni_n_sample",
            "yemeni_share_split_puma", "yemeni_low_sample", "yemeni_moe_imputed",
            "carried_forward", "ct_approx")
  expect_true(all(need %in% names(d)))
  expect_equal(anyDuplicated(d[c("cbsa_code", "end_year")]), 0L)
  expect_true(all(nchar(d$cbsa_code) == 5))
  expect_true(all(d$cbsa_type %in% c("metro", "micro")))
})

test_that("every CBSA has every covered year", {
  skip_if_not(file.exists(acs_file))
  d <- readr::read_csv(acs_file, col_types = readr::cols(cbsa_code = "c"), show_col_types = FALSE)
  n <- dplyr::count(d, cbsa_code)
  expect_equal(length(unique(n$n)), 1L)
  expect_setequal(unique(d$end_year), 2012:2025)
  expect_setequal(unique(d$end_year[d$carried_forward]), 2025L)
})

test_that("counts and margins are nonnegative and margins are present", {
  skip_if_not(file.exists(acs_file))
  d <- readr::read_csv(acs_file, col_types = readr::cols(cbsa_code = "c"), show_col_types = FALSE)
  cnt <- c("pop_total", "arab_total", "arab_other", "college_enrolled")
  for (v in c(cnt, paste0(cnt, "_moe"))) {
    expect_false(anyNA(d[[v]]), info = v)
    expect_true(all(d[[v]] >= 0), info = v)
  }
  y <- d[d$end_year >= 2016, ]
  expect_false(anyNA(y$yemeni_est)); expect_false(anyNA(y$yemeni_moe))
  expect_true(all(y$yemeni_est >= 0 & y$yemeni_moe >= 0 & y$yemeni_n_sample >= 0))
  expect_true(all(is.na(d$yemeni_est[d$end_year < 2016])))
})

test_that("zero-sample Yemeni cells are flagged and have an imputed margin", {
  skip_if_not(file.exists(acs_file))
  d <- readr::read_csv(acs_file, col_types = readr::cols(cbsa_code = "c"), show_col_types = FALSE)
  z <- d[d$end_year >= 2016 & d$yemeni_n_sample == 0, ]
  expect_true(all(z$yemeni_est == 0))
  expect_true(all(z$yemeni_moe_imputed))
  expect_true(all(z$yemeni_moe > 0))
})

test_that("every delineation county appears in every year's county table", {
  skip_if_not(file.exists(cov_file))
  g <- readr::read_csv(cov_file, show_col_types = FALSE)
  expect_equal(nrow(g), 0L)
})
