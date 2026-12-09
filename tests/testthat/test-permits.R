library(testthat)

source(here::here("R", "dates_permits.R"), local = TRUE)
source(here::here("R", "dates_combine.R"), local = TRUE)
permits <- readr::read_csv(here::here("data", "manual", "permit_dates.csv"), show_col_types = FALSE,
                           col_types = readr::cols(.default = "c"))
d <- as.Date

test_that("permit records hold only ids, dates, urls and match notes", {
  expect_equal(names(permits), c("cafe_id", "portal", "record_id", "record_url", "date_field",
                                 "record_date", "bound", "match_note", "queried_on"))
  expect_true(all(permits$bound %in% permit_bound_types))
  expect_false(anyNA(as.Date(permits$record_date)))
  expect_true(all(grepl("^https://", permits$record_url)))
  expect_true(all(nchar(permits$match_note) < 300))
  expect_false(any(grepl("google|yelp|instagram", tolower(paste(permits$record_url, permits$portal)))))
})

test_that("a store window takes the largest lower and smallest upper bound", {
  p <- tibble::tibble(cafe_id = "x", portal = "p", record_url = c("a", "b", "c"),
                      record_date = c("2025-01-29", "2025-03-01", "2025-11-17"), bound = c("lower", "lower", "upper"))
  r <- permit_store_windows(p)
  expect_equal(c(r$lower, r$upper), c(d("2025-03-01"), d("2025-11-17")))
})

test_that("a permit pair of 90 days or less is high confidence and a wide pair is medium", {
  r <- combine_store_window("Qahwah House", "open", d("2026-11-19"), d("2017-01-01"), NULL, NULL, NULL,
                            tibble::tibble(lower = d("2026-03-06"), upper = d("2026-05-20")))
  expect_equal(r$confidence, "high")
  r <- combine_store_window("Qahwah House", "open", d("2026-11-19"), d("2017-01-01"), NULL, NULL, NULL,
                            tibble::tibble(lower = d("2025-01-29"), upper = d("2025-11-17")))
  expect_equal(r$confidence, "medium")
  expect_match(r$source, "permit_record")
})

test_that("a permit lower bound alone leaves the fetch-date upper bound and low confidence", {
  r <- combine_store_window(NA, "open", d("2026-11-20"), as.Date(NA), NULL, NULL, NULL,
                            tibble::tibble(lower = d("2024-10-25"), upper = d(NA)))
  expect_equal(c(r$lower, r$upper), c(d("2024-10-25"), d("2026-11-20")))
  expect_equal(r$confidence, "low")
})

test_that("a permit window that contradicts another bound is dropped with a note", {
  nw <- tibble::tibble(lower = d(NA), upper = d("2020-02-28"), exact = FALSE)
  r <- combine_store_window(NA, "open", d("2026-11-20"), as.Date(NA), NULL, NULL, nw,
                            tibble::tibble(lower = d("2024-11-04"), upper = d(NA)))
  expect_equal(r$upper, d("2020-02-28"))
  expect_equal(r$lower, d("2010-01-01"))
  expect_match(r$note, "permit or license record conflicts")
  expect_false(grepl("permit_record", r$source))
})

test_that("permit records agree with the cafe table", {
  cafes_path <- here::here("data", "clean", "yemeni_cafes.csv")
  skip_if_not(file.exists(cafes_path), "cafe dataset not built yet")
  cafes <- readr::read_csv(cafes_path, show_col_types = FALSE)
  expect_true(all(permits$cafe_id %in% cafes$cafe_id))
  used <- cafes[grepl("permit_record", cafes$date_source), ]
  expect_true(all(used$cafe_id %in% permits$cafe_id))
  expect_true(all(used$date_lower <= used$date_upper))
  searched <- readr::read_csv(here::here("data", "manual", "permit_searched.csv"), show_col_types = FALSE)
  excl <- readr::read_csv(here::here("data", "manual", "osm_excluded.csv"), show_col_types = FALSE)
  expect_true(all(searched$cafe_id %in% c(cafes$cafe_id, excl$cafe_id)))
  expect_false(any(searched$cafe_id %in% used$cafe_id))
})
