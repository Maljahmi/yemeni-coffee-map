library(testthat)

# setup
cafes_path <- here::here("data", "clean", "yemeni_cafes.csv")
skip_if_not(file.exists(cafes_path), "cafe dataset not built yet")
cafes <- readr::read_csv(cafes_path, show_col_types = FALSE, col_types = readr::cols(.default = "c"))
ov <- readr::read_csv(here::here("data", "manual", "store_overrides.csv"), show_col_types = FALSE,
                      col_types = readr::cols(.default = "c"))
excl <- readr::read_csv(here::here("data", "manual", "osm_excluded.csv"), show_col_types = FALSE,
                        col_types = readr::cols(.default = "c"))
flags <- readr::read_csv(here::here("data", "manual", "verification_flags.csv"), show_col_types = FALSE,
                         col_types = readr::cols(.default = "c"))
checks <- readr::read_csv(here::here("data", "manual", "location_checks.csv"), show_col_types = FALSE,
                          col_types = readr::cols(.default = "c"))
row <- function(id) cafes[cafes$cafe_id == id, ]

test_that("store overrides use allowed fields and sources and every one is applied", {
  expect_named(ov, c("cafe_id", "field", "value", "checked_on", "source_url", "note"))
  expect_false(anyNA(ov))
  expect_true(all(ov$field %in% c("status", "name", "address", "city", "zip")))
  expect_true(all(ov$value[ov$field == "status"] %in% c("open", "closed", "coming_soon")))
  expect_false(any(grepl("google[.]com|maps[.]app|yelp|instagram|facebook", ov$source_url, ignore.case = TRUE)))
  expect_true(all(ov$cafe_id %in% cafes$cafe_id))
  for (k in seq_len(nrow(ov))) {
    expect_equal(row(ov$cafe_id[k])[[ov$field[k]]], ov$value[k], info = paste(ov$cafe_id[k], ov$field[k]))
  }
})

test_that("rows removed after a hand check are out of the cafe file and listed with their reason", {
  expect_false(anyNA(excl$reason))
  expect_false(any(excl$cafe_id %in% cafes$cafe_id))
  dropped <- readr::read_csv(here::here("output", "osm_dropped.csv"), show_col_types = FALSE, col_types = readr::cols(.default = "c"))
  hit <- dropped[dropped$reason == "excluded_after_hand_check", ]
  expect_setequal(paste0(hit$osm_type, "/", hit$osm_id), excl$osm_key)
  expect_false(anyNA(hit$note))
})

test_that("flags match the rows marked for verification", {
  expect_setequal(cafes$cafe_id[cafes$needs_verification == "TRUE"], flags$cafe_id)
})

test_that("Qamaria Fresno and Chicago are open with news-based windows, Oasis has an exact-date window", {
  fr <- row("qamaria_fresno-ca")
  expect_equal(fr$status, "open")
  expect_equal(c(fr$date_lower, fr$date_upper), c("2025-06-02", "2025-08-01"))
  expect_equal(row("qamaria_chicago-il")$status, "open")
  expect_match(row("qamaria_chicago-il")$date_source, "news_search")
  oa <- row("osm_way_475828553")
  expect_equal(c(oa$date_lower, oa$date_upper), c("2026-03-14", "2026-04-11"))
  expect_equal(oa$date_confidence, "high")
})

test_that("every hand-checked store has a logged check dated 2026-11-23", {
  ids <- c("osm_node_14220872306", "arwa_austin-tx", "haraz_ky_louisville-s-4th-st", "haraz_ky_louisville-highland-ave",
           "osm_node_3363641820", "haraz_mi_detroit-garfield-st", "haraz_ny_astoria-relocating", "haraz_ny_syracuse",
           "haraz_va_sterling", "moka_co_dallas", "qamaria_fresno-ca", "qamaria_chicago-il",
           "qamaria_commerce-n-commerce-rd-mi", "qamaria_new-york-ny", "osm_node_11708133599", "osm_way_475828553",
           "osm_node_13950958443", "osm_node_10859142502", "osm_node_5671323711", "osm_way_1380050084")
  expect_true(all(ids %in% checks$cafe_id[checks$visited_on == "2026-11-23"]))
})

test_that("the two San Francisco Sana'a rows carry different addresses", {
  a <- row("osm_node_13950958443"); b <- row("osm_node_10859142502")
  expect_false(a$address == b$address)
  expect_false(any(grepl("Baxter", readr::read_lines(here::here("data", "manual", "closed_stores.csv")))))
})
