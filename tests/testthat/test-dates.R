source(here::here("R", "dates_combine.R"))
source(here::here("R", "dates_wayback.R"))

d0 <- as.Date("2026-11-19")
f <- as.Date("2020-01-01")
wb <- function(lo, up) tibble::tibble(cafe_id = "x", lower = as.Date(lo), upper = as.Date(up))

test_that("wayback pair gives a window with both bounds", {
  w <- combine_store_window("Haraz", "open", d0, f, wb("2024-02-24", "2024-09-01"), NULL)
  expect_equal(w$lower, as.Date("2024-02-24"))
  expect_equal(w$upper, as.Date("2024-09-01"))
  expect_equal(w$source, "wayback")
  expect_equal(w$confidence, "medium")
})

test_that("short wayback pair is high confidence", {
  w <- combine_store_window("Haraz", "open", d0, f, wb("2024-03-01", "2024-04-19"), NULL)
  expect_equal(w$confidence, "high")
})

test_that("no earlier snapshot falls back to the founding date with low confidence", {
  w <- combine_store_window("Haraz", "open", d0, f, wb(NA, "2024-04-19"), NULL)
  expect_equal(w$lower, f)
  expect_match(w$source, "chain_founding")
  expect_equal(w$confidence, "low")
})

test_that("gdelt story window is 60 days and intersects with wayback", {
  gd <- tibble::tibble(cafe_id = "x", lower = as.Date("2024-03-01") - 60, upper = as.Date("2024-03-01"))
  w <- combine_store_window("Haraz", "open", d0, f, wb("2024-01-10", "2024-04-19"), gd)
  expect_equal(w$lower, as.Date("2024-01-10"))
  expect_equal(w$upper, as.Date("2024-03-01"))
  expect_match(w$source, "wayback")
  expect_match(w$source, "gdelt")
})

test_that("conflicting gdelt window is dropped and noted", {
  gd <- tibble::tibble(cafe_id = "x", lower = as.Date("2022-01-01"), upper = as.Date("2022-03-01"))
  w <- combine_store_window("Haraz", "open", d0, f, wb("2024-02-24", "2024-04-19"), gd)
  expect_equal(w$lower, as.Date("2024-02-24"))
  expect_false(grepl("gdelt", w$source))
  expect_match(w$note, "conflicts")
})

test_that("stores with no evidence get fallback bounds and are flagged", {
  w <- combine_store_window(NA, "open", d0, as.Date(NA), NULL, NULL)
  expect_equal(w$lower, date_floor)
  expect_equal(w$upper, d0)
  expect_equal(w$class, "undated")
  expect_equal(w$confidence, "low")
})

test_that("coming-soon stores get the assumed window", {
  w <- combine_store_window("Qamaria", "coming_soon", d0, f, NULL, NULL)
  expect_equal(w$upper, coming_soon_upper)
  expect_equal(w$source, "coming_soon_assumption")
})

test_that("store matching keys find a street number plus street word", {
  st <- tibble::tibble(cafe_id = "a", address = "605 Tasman Drive, Sunnyvale", city = "Sunnyvale")
  k <- wb_store_keys(st)
  expect_true("a" %in% wb_listed_ids(wb_norm("Visit us at 605 Tasman Dr. Sunnyvale CA"), k))
  expect_length(wb_listed_ids(wb_norm("Visit us at 6050 Tasman Dr"), k), 0)
})

dates_path <- here::here("data", "clean", "store_dates.csv")
stores_path <- here::here("data", "clean", "locator_stores.csv")

test_that("every store has a date window with source and confidence", {
  skip_if_not(file.exists(dates_path), "store_dates.csv not built yet")
  d <- readr::read_csv(dates_path, show_col_types = FALSE)
  s <- readr::read_csv(stores_path, show_col_types = FALSE)
  expect_equal(nrow(d), nrow(s))
  expect_setequal(d$cafe_id, s$cafe_id)
  expect_false(anyDuplicated(d$cafe_id) > 0)
  expect_false(anyNA(d$date_lower))
  expect_false(anyNA(d$date_upper))
  expect_true(all(d$date_lower <= d$date_upper))
  expect_false(anyNA(d$date_source))
  expect_true(all(nzchar(d$date_source)))
  expect_true(all(d$date_confidence %in% c("high", "medium", "low")))
})

test_that("every wayback or gdelt bound traces to an evidence row", {
  ev_path <- here::here("output", "date_evidence.csv")
  skip_if_not(file.exists(dates_path) && file.exists(ev_path), "outputs not built yet")
  d <- readr::read_csv(dates_path, show_col_types = FALSE)
  ev <- readr::read_csv(ev_path, show_col_types = FALSE)
  used <- d$cafe_id[grepl("wayback|gdelt", d$date_source)]
  expect_true(all(used %in% ev$cafe_id))
  expect_true(all(!is.na(ev$url)))
})

test_that("a bound that an evidence window supplies is not labeled a fallback", {
  f2 <- as.Date("2023-12-01")
  nw <- tibble::tibble(cafe_id = "x", lower = f2, upper = as.Date("2023-12-31"), exact = FALSE)
  w <- combine_store_window("Moka & Co", "open", d0, f2, NULL, NULL, nw = nw)
  expect_equal(w$lower, f2)
  expect_false(grepl("chain_founding", w$source))
  expect_match(w$source, "news_search")
})
