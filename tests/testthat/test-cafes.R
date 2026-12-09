library(testthat)

# load
cafes_path <- here::here("data", "clean", "yemeni_cafes.csv")
schema <- readr::read_csv(here::here("data", "cafe_schema.csv"), show_col_types = FALSE)

test_that("schema lists every required field from the design brief", {
  needed <- c("date_source", "date_lower", "date_upper", "date_confidence",
              "lat", "lon", "hours", "opening_date", "chain")
  expect_true(all(needed %in% schema$column))
})

skip_if_not(file.exists(cafes_path), "cafe dataset not built yet")
cafes <- readr::read_csv(cafes_path, show_col_types = FALSE)

test_that("columns match the schema", {
  expect_setequal(names(cafes), schema$column)
})

test_that("cafe IDs are unique and present", {
  expect_false(anyNA(cafes$cafe_id))
  expect_equal(anyDuplicated(cafes$cafe_id), 0L)
})

test_that("coordinates fall inside the U.S. bounding box", {
  expect_true(all(dplyr::between(cafes$lat, 18, 72), na.rm = TRUE))
  expect_true(all(dplyr::between(cafes$lon, -180, -64), na.rm = TRUE))
})

test_that("every store has bounded, sourced dates", {
  expect_false(anyNA(cafes$date_lower))
  expect_false(anyNA(cafes$date_upper))
  expect_true(all(cafes$date_lower <= cafes$date_upper))
  expect_true(all(nzchar(cafes$date_source)))
  expect_true(all(cafes$date_confidence %in% c("high", "medium", "low")))
})

test_that("point estimates sit inside their bounds", {
  d <- cafes[!is.na(cafes$opening_date), ]
  expect_true(all(d$opening_date >= d$date_lower & d$opening_date <= d$date_upper))
})

test_that("every row has the required fields except coordinates for listed gaps", {
  req <- schema$column[schema$required == "yes"]
  miss <- vapply(setdiff(req, c("lat", "lon")), function(cn) sum(is.na(cafes[[cn]])), numeric(1))
  expect_true(all(miss == 0), info = paste(names(miss)[miss > 0], collapse = ", "))
  nocoord <- cafes[is.na(cafes$lat) | is.na(cafes$lon), ]
  expect_true(all(!is.na(nocoord$state) & !is.na(nocoord$zip)))
  expect_lte(nrow(nocoord), 9)
})

test_that("status and source values are from the allowed sets", {
  expect_true(all(cafes$status %in% c("open", "coming_soon", "closed")))
  expect_true(all(cafes$location_source %in% c("store_locator", "store_locator_manual", "own_website",
                                               "news_story", "wayback_capture", "all_the_places", "osm")))
})

test_that("label columns hold only their allowed values", {
  expect_true(all(cafes$venue_type %in% c("cafe", "restaurant", "unclear")))
  expect_true(all(cafes$group_type %in% c("chain", "small_multi_site_group", "independent")))
  expect_true(all(cafes$ownership_basis %in% c("self_identified", "osm_cuisine_tag", "name_signal", "not_documented")))
  expect_true(all(cafes$group_type == "chain" | is.na(cafes$chain)))
  expect_false(anyNA(cafes$needs_verification))
  expect_true(all(!cafes$needs_verification | nzchar(cafes$verification_reason)))
})

test_that("restaurants stay out of the cafe count", {
  expect_false(any(cafes$venue_type == "restaurant"))
})

test_that("last_confirmed matches the fetch date", {
  expect_equal(as.Date(cafes$last_confirmed), as.Date(cafes$fetched_at))
})

test_that("coordinates fall inside the listed state", {
  skip_if_not(file.exists(file.path(here::here("data", "raw", "tigris"), "cb_2024_us_state_500k.shp")),
              "tigris state polygons not cached")
  source(here::here("R", "osm.R"), local = TRUE)
  g <- cafes[!is.na(cafes$lat) & !is.na(cafes$lon), ]
  inside <- osm_state_of(g$lat, g$lon)
  expect_equal(sum(inside != g$state, na.rm = TRUE), 0L,
               info = paste(g$cafe_id[which(inside != g$state)], collapse = ", "))
  expect_false(anyNA(inside))
})

test_that("no Google content in any column", {
  chr <- cafes[vapply(cafes, is.character, logical(1))]
  hits <- vapply(chr, function(x) sum(grepl("google|goo[.]gl|maps[.]app|ChIJ|place_id", x, ignore.case = TRUE)), numeric(1))
  expect_true(all(hits == 0), info = paste(names(hits)[hits > 0], collapse = ", "))
  expect_false(any(grepl("google", cafes$location_source, ignore.case = TRUE)))
})

test_that("merge file agrees with the final table", {
  mp <- here::here("output", "dedup_merges.csv")
  skip_if_not(file.exists(mp), "merge file not built yet")
  m <- readr::read_csv(mp, show_col_types = FALSE)
  expect_true(all(m$kept_id %in% cafes$cafe_id))
  expect_false(any(m$dropped_id %in% cafes$cafe_id))
  expect_true(all(nzchar(m$rule)) && all(nzchar(m$reason)))
})

test_that("yemeni_cafes() returns typed columns", {
  source(here::here("R", "yemeni_cafes.R"), local = TRUE)
  x <- yemeni_cafes()
  expect_equal(nrow(x), nrow(cafes))
  expect_s3_class(x$date_lower, "Date")
  expect_s3_class(x$date_upper, "Date")
  expect_s3_class(x$fetched_at, "POSIXct")
  expect_type(x$lat, "double")
  expect_type(x$zip, "character")
})
