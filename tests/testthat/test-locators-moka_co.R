# load scraper and cleaned file
for (f in list.files(here::here("R"), full.names = TRUE)) source(f)
path <- here::here("data", "clean", "locators", "moka_co.csv")
skip_if_not(file.exists(path))
d <- readr::read_csv(path, show_col_types = FALSE, col_types = readr::cols(zip = "c"))

test_that("moka_co columns and ids", {
  expect_equal(names(d), c("cafe_id", "name", "chain", "address", "city", "state", "zip",
                           "lat", "lon", "hours", "hours_raw", "status", "location_source",
                           "source_url", "fetched_at"))
  expect_false(anyDuplicated(d$cafe_id) > 0)
  expect_true(all(d$chain == "Moka & Co"))
})

test_that("moka_co required fields present", {
  expect_false(anyNA(d$name))
  expect_false(anyNA(d$address))
  expect_false(anyNA(d$state))
  expect_true(all(grepl("^[A-Z]{2}$", d$state)))
  expect_true(all(d$status %in% c("open", "coming_soon")))
  expect_true(all(d$location_source == "store_locator"))
})

test_that("moka_co coordinates valid where geocoded", {
  g <- d[!is.na(d$lat), ]
  expect_true(all(g$lat > 24 & g$lat < 50))
  expect_true(all(g$lon > -125 & g$lon < -66))
  expect_equal(is.na(d$lat), is.na(d$lon))
})

test_that("moka_co row count matches the page", {
  # page lists 41 stores, observed 2026-11-19
  expect_equal(nrow(d), 41)
})

test_that("no more than 2 rows lack coordinates (Census misses, 2026-11-19)", {
  d <- readr::read_csv(here::here("data", "clean", "locators", "moka_co.csv"), show_col_types = FALSE)
  expect_lte(sum(is.na(d$lat) | is.na(d$lon)), 2)
})
