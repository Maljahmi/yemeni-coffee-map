library(testthat)

# load
path <- here::here("data", "clean", "locators", "qamaria.csv")
skip_if_not(file.exists(path), "qamaria not loaded yet")
d <- readr::read_csv(path, col_types = readr::cols(.default = "c"))

test_that("56 U.S. cafes from the 2026-11-19 sweep (Mississauga dropped)", {
  expect_equal(nrow(d), 56)
  expect_equal(sum(d$status == "coming_soon"), 6)
})

test_that("ids unique and required fields present", {
  expect_equal(anyDuplicated(d$cafe_id), 0L)
  expect_false(anyNA(d$name) || anyNA(d$address) || anyNA(d$state))
  expect_true(all(d$status %in% c("open", "coming_soon")))
  expect_true(all(d$location_source == "store_locator_manual"))
})

test_that("coordinates valid where present, few missing", {
  lat <- as.numeric(d$lat); lon <- as.numeric(d$lon)
  ok <- !is.na(lat)
  expect_true(all(dplyr::between(lat[ok], 18, 72) & dplyr::between(lon[ok], -180, -64)))
  expect_lte(sum(!ok), 6)
})
