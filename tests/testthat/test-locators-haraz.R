library(testthat)

# load
path <- here::here("data", "clean", "locators", "haraz.csv")
skip_if_not(file.exists(path), "Haraz locator CSV not built yet")
x <- readr::read_csv(path, show_col_types = FALSE, col_types = readr::cols(zip = "c"))

# store cards shown on the 16 state pages, observed 2026-11-19 (index page shows no total)
page_counts <- c(MI = 6, NC = 9, TX = 13, CA = 7, NY = 4, WI = 2, IL = 7, PA = 3,
                 VA = 3, NJ = 3, TN = 1, FL = 5, MD = 2, GA = 1, SC = 1, MN = 1)

test_that("columns are in the agreed order", {
  expect_identical(names(x), c("cafe_id", "name", "chain", "address", "city", "state", "zip",
                               "lat", "lon", "hours", "hours_raw", "status", "location_source",
                               "source_url", "fetched_at"))
})

test_that("row count matches the state pages", {
  expect_equal(nrow(x), sum(page_counts))
  by_state <- table(sub("^.*pages/(.*)-locations$", "\\1", x$source_url))
  expect_equal(sum(by_state), 68)
  expect_equal(length(by_state), length(page_counts))
})

test_that("cafe_id is unique and prefixed", {
  expect_false(anyNA(x$cafe_id))
  expect_equal(anyDuplicated(x$cafe_id), 0L)
  expect_true(all(startsWith(x$cafe_id, "haraz_")))
})

test_that("name, address and state are present", {
  expect_false(anyNA(x$name))
  expect_false(anyNA(x$address))
  expect_false(anyNA(x$state))
  expect_true(all(grepl("^[A-Z]{2}$", x$state)))
})

test_that("coordinates are valid U.S. values", {
  # 6 Census geocode failures observed 2026-11-19; the rest must be valid
  expect_equal(is.na(x$lat), is.na(x$lon))
  expect_lte(sum(is.na(x$lat)), 6)
  g <- x[!is.na(x$lat), ]
  expect_true(all(dplyr::between(g$lat, 18, 72)))
  expect_true(all(dplyr::between(g$lon, -180, -64)))
})

test_that("status and source values are valid", {
  expect_true(all(x$status %in% c("open", "coming_soon")))
  expect_true(all(x$location_source == "store_locator"))
  expect_true(all(x$chain == "Haraz"))
})
