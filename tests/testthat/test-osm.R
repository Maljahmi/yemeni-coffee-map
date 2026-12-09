library(testthat)

# load
osm_path <- here::here("data", "clean", "locators", "osm_yemeni.csv")
skip_if_not(file.exists(osm_path), "osm not built yet")
source(here::here("R", "combine_locators.R"))
source(here::here("R", "osm.R"))
osm <- readr::read_csv(osm_path, col_types = readr::cols(.default = "c"))
osm$lat <- as.numeric(osm$lat); osm$lon <- as.numeric(osm$lon)
base_files <- list.files(here::here("data", "clean", "locators"), "[.]csv$", full.names = TRUE)
base_files <- base_files[basename(base_files) != "osm_yemeni.csv"]
base <- combine_locators(base_files, here::here("data", "manual", "coordinates.csv"))

test_that("osm file has exactly the locator columns", {
  expect_equal(names(osm), locator_cols)
})

test_that("osm ids unique, source valid", {
  expect_equal(anyDuplicated(osm$cafe_id), 0L)
  expect_true(all(osm$location_source == "osm"))
  expect_true(all(osm$location_source %in%
                    c("store_locator", "store_locator_manual", "all_the_places", "osm")))
  expect_true(all(grepl("^https://www[.]openstreetmap[.]org/(node|way|relation)/", osm$source_url)))
})

test_that("osm coordinates inside the U.S. bounding box", {
  expect_false(anyNA(osm$lat) || anyNA(osm$lon))
  expect_true(all(dplyr::between(osm$lat, 18, 72) & dplyr::between(osm$lon, -180, -64)))
})

test_that("no osm row duplicates a locator store", {
  b <- base[!is.na(base$lat), ]
  dm <- osm_dist_m(osm, b)
  for (i in seq_len(nrow(osm))) {
    near <- which(dm[i, ] <= 150)
    if (!length(near)) next
    sim <- stringdist::stringsim(norm_name(osm$name[i]), norm_name(b$name[near]), method = "jw")
    ch <- chain_key(osm_chain_of(osm$name[i]))
    expect_true(all(sim < 0.8 & dm[i, near] > 30 & (is.na(ch) | !(chain_key(b$chain[near]) %in% ch))),
                info = osm$cafe_id[i])
  }
})

test_that("no google-derived fields anywhere", {
  for (f in osm_path[file.exists(osm_path)]) {
    d <- readr::read_csv(f, col_types = readr::cols(.default = "c"))
    expect_false(any(grepl("google|place_id|places", names(d), ignore.case = TRUE)), info = f)
    expect_false(any(grepl("google", unlist(d), ignore.case = TRUE)), info = f)
  }
})

test_that("no osm chain row lies within 300 m of a same-chain locator store", {
  full <- combine_locators(base_files, here::here("data", "manual", "coordinates.csv"))
  b <- full[!is.na(full$lat), ]
  ch <- chain_key(osm_chain_of(osm$name))
  idx <- which(!is.na(ch))
  dm <- osm_dist_m(osm[idx, ], b)
  for (k in seq_along(idx)) {
    same <- !is.na(b$chain) & chain_key(b$chain) == ch[idx[k]]
    expect_true(all(dm[k, same] > 300), info = osm$cafe_id[idx[k]])
  }
})

test_that("every osm row has a state among the 50 states and DC", {
  expect_false(anyNA(osm$state))
  expect_true(all(osm$state %in% c(state.abb, "DC")))
})

test_that("yemeni restaurants stay out of the cafe file", {
  rp <- here::here("data", "clean", "osm_yemeni_restaurants.csv")
  skip_if_not(file.exists(rp), "restaurant file not built yet")
  r <- readr::read_csv(rp, col_types = readr::cols(.default = "c"))
  expect_equal(names(r)[seq_along(locator_cols)], locator_cols)
  expect_true(all(c("venue_type", "ownership_basis", "last_confirmed") %in% names(r)))
  expect_true(all(r$venue_type %in% c("restaurant", "unclear")))
  expect_equal(length(intersect(r$cafe_id, osm$cafe_id)), 0L)
  expect_true(all(r$state %in% c(state.abb, "DC")))
})
