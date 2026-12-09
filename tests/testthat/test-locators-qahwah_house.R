library(testthat)

# load
path <- here::here("data", "clean", "locators", "qahwah_house.csv")
skip_if_not(file.exists(path), "Qahwah House locator CSV not built yet")
x <- readr::read_csv(path, show_col_types = FALSE, col_types = readr::cols(zip = "c"))

# row count shown on the page ("27 Locations Found", observed 2026-11-19)
page_count <- 27L

test_that("columns are in the agreed order", {
  expect_identical(names(x), c("cafe_id", "name", "chain", "address", "city", "state", "zip",
                               "lat", "lon", "hours", "hours_raw", "status", "location_source",
                               "source_url", "fetched_at"))
})

test_that("row count matches the page", {
  expect_equal(nrow(x), page_count)
})

test_that("cafe_id is unique and prefixed", {
  expect_false(anyNA(x$cafe_id))
  expect_equal(anyDuplicated(x$cafe_id), 0L)
  expect_true(all(startsWith(x$cafe_id, "qahwah_house_")))
})

test_that("name, address and state are present", {
  expect_false(anyNA(x$name))
  expect_false(anyNA(x$address))
  expect_false(anyNA(x$state))
  expect_true(all(grepl("^[A-Z]{2}$", x$state)))
})

test_that("coordinates are valid U.S. values", {
  expect_false(anyNA(x$lat))
  expect_false(anyNA(x$lon))
  expect_true(all(dplyr::between(x$lat, 18, 72)))
  expect_true(all(dplyr::between(x$lon, -180, -64)))
})

test_that("status and source values are valid", {
  expect_true(all(x$status %in% c("open", "coming_soon")))
  expect_true(all(x$location_source == "store_locator"))
  expect_true(all(x$chain == "Qahwah House"))
})
