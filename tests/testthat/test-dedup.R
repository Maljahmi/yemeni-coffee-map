source(here::here("R", "osm.R"))
source(here::here("R", "dedup.R"))

mk <- function(id, chain, lat, lon, name = id, address = NA, city = NA, state = "NY", zip = NA,
               src = "store_locator") {
  tibble::tibble(cafe_id = id, name = name, chain = chain, address = address, city = city,
                 state = state, zip = zip, lat = lat, lon = lon, hours = NA_character_,
                 hours_raw = NA_character_, status = "open", location_source = src,
                 source_url = "u", fetched_at = as.POSIXct("2026-11-19", tz = "UTC"))
}
dts <- function(ids) tibble::tibble(cafe_id = ids, date_lower = as.Date("2020-01-01"),
                                    date_upper = as.Date("2026-11-19"), date_source = "chain_founding",
                                    date_confidence = "low")

test_that("same chain within 150 m merges, whatever the name", {
  s <- dplyr::bind_rows(mk("a", "Haraz", 40.7000, -74.0000, "Haraz One"),
                        mk("b", "Haraz", 40.7005, -74.0000, "Haraz Coffee", src = "osm"))
  r <- dedup_stores(s, dts(s$cafe_id))
  expect_equal(nrow(r$stores), 1L)
  expect_equal(r$stores$cafe_id, "a")
  expect_equal(r$merges$rule, "1_same_chain_within_150m")
})

test_that("same chain 400 m apart does not merge", {
  s <- dplyr::bind_rows(mk("a", "Haraz", 40.7000, -74.0000), mk("b", "Haraz", 40.7036, -74.0000))
  expect_equal(nrow(dedup_stores(s, dts(s$cafe_id))$stores), 2L)
})

test_that("different chains close together never merge", {
  s <- dplyr::bind_rows(mk("a", "Haraz", 40.7000, -74.0000), mk("b", "Moka & Co", 40.7003, -74.0000))
  expect_equal(nrow(dedup_stores(s, dts(s$cafe_id))$stores), 2L)
})

test_that("independents merge on distance plus fuzzy name only", {
  s <- dplyr::bind_rows(mk("a", NA, 37.80, -122.27, "Sana'a Cafe"), mk("b", NA, 37.8003, -122.27, "Sanaa Café"),
                        mk("c", NA, 37.8004, -122.27, "Totally Different Bakery"))
  r <- dedup_stores(s, dts(s$cafe_id))
  expect_equal(sort(r$stores$cafe_id), c("a", "c"))
  expect_equal(r$merges$rule, "2_independent_name_within_150m")
})

test_that("a row without coordinates matches on chain, city and ZIP", {
  s <- dplyr::bind_rows(
    mk("a", "Arwa", NA, NA, city = "Spring", state = "TX", zip = "77388", address = "5550 FM 2920"),
    mk("b", "Arwa", 30.05, -95.4, city = "Spring", state = "TX", zip = "77388", address = "Somewhere Rd", src = "osm"))
  r <- dedup_stores(s, dts(s$cafe_id))
  expect_equal(nrow(r$stores), 1L)
  expect_equal(r$merges$rule, "3a_no_coordinates_same_city_zip")
  expect_false(is.na(r$stores$lat))
})

test_that("a row without coordinates matches on street address when city is missing", {
  s <- dplyr::bind_rows(
    mk("a", "Haraz", NA, NA, city = "Sterling", state = "VA", zip = "20164", address = "21800 Towncenter Plz #253"),
    mk("b", "Haraz", 39.01, -77.37, state = "VA", zip = "20163", address = "21800 Towncenter Plz", src = "osm"))
  r <- dedup_stores(s, dts(s$cafe_id))
  expect_equal(r$stores$cafe_id, "a")
  expect_equal(r$merges$rule, "3b_no_coordinates_same_street")
  expect_equal(r$stores$zip, "20164")
})

test_that("different house numbers veto a city and ZIP match", {
  s <- dplyr::bind_rows(
    mk("a", "Haraz", NA, NA, city = "Dearborn", state = "MI", zip = "48126", address = "13810 Michigan Ave"),
    mk("b", "Haraz", 42.3, -83.2, city = "Dearborn", state = "MI", zip = "48126", address = "22667 Michigan Ave"))
  expect_equal(nrow(dedup_stores(s, dts(s$cafe_id))$stores), 2L)
})

test_that("merged windows are intersected", {
  s <- dplyr::bind_rows(mk("a", "Haraz", 40.7000, -74.0000), mk("b", "Haraz", 40.7002, -74.0000, src = "osm"))
  d <- dts(s$cafe_id); d$date_lower[2] <- as.Date("2023-01-01"); d$date_upper[2] <- as.Date("2025-01-01")
  r <- dedup_stores(s, d)
  expect_equal(r$windows$date_lower, as.Date("2023-01-01"))
  expect_equal(r$windows$date_upper, as.Date("2025-01-01"))
})

test_that("merged date_source credits only rows that supply a bound", {
  s <- dplyr::bind_rows(mk("a", "Haraz", 40.7000, -74.0000), mk("b", "Haraz", 40.7002, -74.0000, src = "osm"))
  d <- dts(s$cafe_id)
  d$date_lower[2] <- as.Date("2026-06-03"); d$date_upper[2] <- as.Date("2026-07-01"); d$date_source[2] <- "news_search"
  r <- dedup_stores(s, d)
  expect_equal(r$windows$date_source, "news_search")
})

test_that("browser-read captures load with existing text files", {
  source(here::here("R", "dates_browser.R"))
  m <- here::here("data", "manual", "wayback_browser", "captures.csv")
  x <- read_browser_captures(m)
  expect_true(nrow(x) >= 5)
  expect_true(all(file.exists(x$file)))
  expect_true(all(c("chain", "timestamp", "original", "file") %in% names(x)))
})
