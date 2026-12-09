source(here::here("R", "dates_wayback.R"))
source(here::here("R", "closed_stores.R"))
source(here::here("R", "cbsa_assign.R"))

test_that("closed-store keys use the house number and first street word", {
  k <- closed_keys(tibble::tibble(cafe_id = c("a", "b"), address = c("655 S 4th St", "119 Garfield St")))
  expect_match("655 s 4th st", k$pattern[1])
  expect_match("119 garfield st", k$pattern[2])
  expect_false(grepl(k$pattern[2], "120 garfield st"))
})

closed_path <- here::here("data", "manual", "closed_stores.csv")
test_that("every closed store has a source, a last-seen date before its first absence and no coming-soon status", {
  skip_if_not(file.exists(closed_path))
  m <- read_closed_manual(closed_path)
  expect_true(nrow(m) >= 1)
  expect_false(anyNA(m$last_seen_url)); expect_false(anyNA(m$evidence))
  expect_true(all(substr(m$last_seen, 1, 8) <= substr(m$first_absent, 1, 8)))
  r <- closed_locator_rows(m)
  expect_true(all(r$status == "closed"))
  expect_false(anyNA(r$fetched_at))
})

test_that("the cafe file carries the closed stores with windows", {
  p <- here::here("data", "clean", "yemeni_cafes.csv")
  skip_if_not(file.exists(p) && file.exists(closed_path))
  x <- readr::read_csv(p, show_col_types = FALSE)
  m <- read_closed_manual(closed_path)
  cl <- x[x$status == "closed", ]
  ov <- readr::read_csv(here::here("data", "manual", "store_overrides.csv"), show_col_types = FALSE)
  hand <- ov$cafe_id[ov$field == "status" & ov$value == "closed"]
  expect_setequal(cl$cafe_id, c(m$cafe_id, hand))
  expect_false(anyNA(cl$date_lower)); expect_false(anyNA(cl$date_upper))
  expect_true(all(cl$location_source[cl$cafe_id %in% m$cafe_id] == "wayback_capture"))
})

test_that("the ZIP crosswalk places stores that have no point", {
  zc <- tibble::tibble(zip = c("60564", "48201"), state = c("IL", "MI"), county_fips = c("17197", "26163"))
  s <- tibble::tibble(state = c("MI", "IL", "TX"), zip = c("48201", "60564", "99999"))
  expect_equal(county_by_zip(s, zc), c("26163", "17197", NA))
})

test_that("CBSA events count open and closed stores and never coming soon", {
  j <- tibble::tibble(cbsa = c("A", "A", "B", "C"), cbsa_title = c("A", "A", "B", "C"),
                      status = c("open", "coming_soon", "coming_soon", "closed"),
                      date_lower = as.Date("2020-01-01"), date_upper = as.Date(c("2022-01-01", "2027-12-31", "2027-12-31", "2021-06-01")),
                      date_confidence = "medium")
  w <- first_cafe_windows(j)
  expect_setequal(w$cbsa, c("A", "C"))
  expect_equal(w$n[w$cbsa == "A"], 1L)
  expect_equal(censored_cbsas(j)$cbsa, "B")
})
