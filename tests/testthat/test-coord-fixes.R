library(testthat)

# setup
source(here::here("R", "combine_locators.R"))
stores <- tibble::tibble(cafe_id = c("a", "b", "c"),
                         lat = c(40, NA, NA), lon = c(-74, NA, NA))
fix_path <- tempfile(fileext = ".csv")
readr::write_csv(tibble::tibble(cafe_id = c("a", "b", "c"),
                                lat = c("1", "41.5", ""), lon = c("1", "-87.5", "")),
                 fix_path, na = "")

test_that("hand coordinates fill gaps only", {
  out <- apply_coord_fixes(stores, fix_path)
  expect_equal(out$lat, c(40, 41.5, NA))
  expect_equal(out$lon, c(-74, -87.5, NA))
})

test_that("manual sheets exist with the expected headers", {
  q <- readr::read_csv(here::here("data", "manual", "qamaria.csv"), show_col_types = FALSE)
  expect_named(q, c("name", "address", "city", "state", "zip", "status", "hours_raw"))
  k <- readr::read_csv(here::here("data", "manual", "coordinates.csv"), show_col_types = FALSE)
  expect_true(all(c("cafe_id", "lat", "lon") %in% names(k)))
})
