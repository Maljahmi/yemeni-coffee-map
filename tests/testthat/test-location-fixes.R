library(testthat)

# setup
cafes_path <- here::here("data", "clean", "yemeni_cafes.csv")
skip_if_not(file.exists(cafes_path), "cafe dataset not built yet")
cafes <- readr::read_csv(cafes_path, show_col_types = FALSE, col_types = readr::cols(.default = "c"))
coords <- readr::read_csv(here::here("data", "manual", "coordinates.csv"), show_col_types = FALSE,
                          col_types = readr::cols(.default = "c"))
checks <- readr::read_csv(here::here("data", "manual", "location_checks.csv"), show_col_types = FALSE,
                          col_types = readr::cols(.default = "c"))
own <- readr::read_csv(here::here("data", "manual", "own_site_stores.csv"), show_col_types = FALSE,
                       col_types = readr::cols(.default = "c"))

test_that("every manual coordinate is applied and every blank has an explanation", {
  filled <- coords[!is.na(coords$lat), ]
  hit <- cafes[match(filled$cafe_id, cafes$cafe_id), ]
  ok <- !is.na(hit$cafe_id)
  expect_equal(as.numeric(hit$lat[ok]), as.numeric(filled$lat[ok]))
  blank <- coords[is.na(coords$lat) & coords$cafe_id %in% cafes$cafe_id, ]
  expect_true(all(grepl("Unresolved|dedup", blank$note)))
  # closed stores read from captures carry no point and are covered by their own file
  expect_equal(sum(is.na(cafes$lat) & cafes$status != "closed"), sum(grepl("Unresolved", coords$note)))
})

test_that("location check log is complete and uses only allowed sources", {
  expect_named(checks, c("visited_on", "url", "site", "cafe_id", "what_was_checked", "result"))
  expect_false(anyNA(checks))
  expect_true(all(grepl("^20[0-9]{2}-[0-9]{2}-[0-9]{2}$", checks$visited_on)))
  expect_false(any(grepl("google[.]com|maps[.]app|yelp|instagram|facebook", checks$url, ignore.case = TRUE)))
})

test_that("stores copied from a cafe's own website are sourced and placed", {
  expect_equal(nrow(own), 7)
  expect_true(all(grepl("^https://delahcoffee[.]com/", own$source_url)))
  d <- cafes[cafes$location_source == "own_website", ]
  expect_setequal(d$cafe_id, own$cafe_id)
  expect_false(anyNA(d$lat))
  expect_true(all(is.na(d$chain)))
})

test_that("the OSM copy of Delah Oakland was folded into the own-website row", {
  expect_false("osm_node_311252186" %in% cafes$cafe_id)
  expect_true("delah_oakland-w-grand-ave" %in% cafes$cafe_id)
})

test_that("city is filled from Census place polygons for OSM rows", {
  expect_lte(sum(is.na(cafes$city)), 2)
  expect_equal(cafes$city[cafes$cafe_id == "osm_node_12306490648"], "Redwood City")
})

test_that("osm_place_of fills only missing cities", {
  skip_if_not(file.exists(file.path(here::here("data", "raw", "tigris"), "cb_2024_06_place_500k.shp")),
              "place polygons not cached")
  source(here::here("R", "osm.R"))
  out <- osm_place_of(c(NA, "Elsewhere", NA), c(37.8716, 37.8716, NA), c(-122.2727, -122.2727, NA), c("CA", "CA", "CA"))
  expect_equal(out, c("Berkeley", "Elsewhere", NA))
})
