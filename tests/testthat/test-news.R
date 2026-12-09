library(testthat)

source(here::here("R", "dates_news.R"), local = TRUE)
news_path <- here::here("data", "manual", "news_dates.csv")
news <- readr::read_csv(news_path, show_col_types = FALSE, col_types = readr::cols(.default = "c"))

test_that("story windows follow the evidence rules", {
  w <- function(...) news_story_window(...)
  d <- as.Date
  expect_equal(do.call(c, w("exact_date", d("2024-06-11"), "2024-05-04")), c(d("2024-04-20"), d("2024-05-18")))
  expect_equal(do.call(c, w("month_only", d("2025-03-27"), "2025-03")), c(d("2025-03-01"), d("2025-03-31")))
  expect_equal(do.call(c, w("month_only", d("2024-03-01"), "2024-02")), c(d("2024-02-01"), d("2024-02-29")))
  expect_equal(do.call(c, w("published_only", d("2025-02-03"), NA)), c(d("2024-12-05"), d("2025-02-03")))
  expect_equal(do.call(c, w("coming_soon", d("2023-09-04"), "2023-12")), c(d("2023-09-04"), NA))
  expect_equal(do.call(c, w("open_by", d("2024-11-11"), NA)), c(d(NA), d("2024-11-11")))
  expect_equal(do.call(c, w("range", d("2025-11-14"), "2025-05-14/2025-07-14")), c(d("2025-05-14"), d("2025-07-14")))
})

test_that("a store's window is the tightest range its stories allow", {
  sw <- tibble::tibble(cafe_id = "x", story_url = c("a", "b"), evidence_type = c("coming_soon", "exact_date"),
                       lower = as.Date(c("2025-02-02", "2025-02-01")), upper = as.Date(c(NA, "2025-03-01")))
  r <- news_store_windows(sw)
  expect_equal(r$lower, as.Date("2025-02-02"))
  expect_equal(r$upper, as.Date("2025-03-01"))
  expect_true(r$exact)
})

test_that("an exact story wins when stories disagree", {
  sw <- tibble::tibble(cafe_id = "x", story_url = c("a", "b"), evidence_type = c("month_only", "exact_date"),
                       lower = as.Date(c("2024-11-01", "2025-01-24")), upper = as.Date(c("2024-11-30", "2025-02-21")))
  r <- news_store_windows(sw)
  expect_equal(r$lower, as.Date("2025-01-24"))
  expect_match(r$note, "disagree")
})

test_that("news file has only allowed types, sources and dates", {
  expect_true(all(news$evidence_type %in% news_types))
  expect_true(all(nzchar(news$story_url)) && all(grepl("^https://", news$story_url)))
  expect_true(all(nzchar(news$outlet)))
  pub <- as.Date(news$pub_date)
  expect_false(anyNA(pub))
  expect_true(all(pub <= as.Date(news$searched_on)))
  need_stated <- news$evidence_type %in% c("exact_date", "month_only", "range")
  expect_false(anyNA(news$stated_open_date[need_stated]))
  expect_false(anyDuplicated(news[c("cafe_id", "story_url", "evidence_type")]) > 0)
})

test_that("no Google content in the news file", {
  expect_false(any(grepl("google|goo[.]gl|maps[.]app|ChIJ|place_id", unlist(news), ignore.case = TRUE)))
})

test_that("news file and cafe table agree", {
  cafes_path <- here::here("data", "clean", "yemeni_cafes.csv")
  skip_if_not(file.exists(cafes_path), "cafe dataset not built yet")
  cafes <- readr::read_csv(cafes_path, show_col_types = FALSE)
  expect_true(all(news$cafe_id %in% cafes$cafe_id))
  used <- cafes[grepl("news_search", cafes$date_source), ]
  expect_true(all(used$cafe_id %in% news$cafe_id))
  expect_true(all(used$status != "coming_soon"))
  expect_true(all(used$date_lower <= used$date_upper))
})

test_that("not-found list does not overlap the news file", {
  nf_path <- here::here("output", "news_not_found.csv")
  skip_if_not(file.exists(nf_path), "not-found list not built yet")
  nf <- readr::read_csv(nf_path, show_col_types = FALSE)
  expect_false(any(nf$cafe_id %in% news$cafe_id))
  searched <- readr::read_csv(here::here("data", "manual", "news_searched.csv"), show_col_types = FALSE)
  expect_true(all(nf$cafe_id %in% searched$cafe_id))
  expect_true(all(nzchar(nf$reason)))
})

source(here::here("R", "dates_combine.R"), local = TRUE)

test_that("an exact news date overrides an earlier Wayback listing", {
  d <- as.Date
  wb <- tibble::tibble(lower = d(NA), upper = d("2023-05-28"))
  nw <- tibble::tibble(lower = d("2023-09-23"), upper = d("2023-10-21"), exact = TRUE)
  r <- combine_store_window("Haraz", "open", d("2026-11-19"), d("2020-01-01"), wb, NULL, nw)
  expect_equal(c(r$lower, r$upper), c(d("2023-09-23"), d("2023-10-21")))
  expect_equal(r$confidence, "high")
  expect_match(r$note, "overrides")
})

test_that("a news story before the founding date outranks the founding date", {
  d <- as.Date
  nw <- tibble::tibble(lower = d("2023-12-01"), upper = d("2023-12-31"), exact = FALSE)
  r <- combine_store_window("Moka & Co", "open", d("2026-11-19"), d("2024-01-01"), NULL, NULL, nw)
  expect_equal(c(r$lower, r$upper), c(d("2023-12-01"), d("2023-12-31")))
  expect_equal(r$confidence, "medium")
  expect_match(r$note, "predates")
})

test_that("a news window that is not exact loses to a conflicting Wayback bound", {
  d <- as.Date
  wb <- tibble::tibble(lower = d(NA), upper = d("2023-05-28"))
  nw <- tibble::tibble(lower = d("2023-09-01"), upper = d("2023-09-30"), exact = FALSE)
  r <- combine_store_window("Haraz", "open", d("2026-11-19"), d("2020-01-01"), wb, NULL, nw)
  expect_equal(r$upper, d("2023-05-28"))
  expect_match(r$note, "dropped")
})
