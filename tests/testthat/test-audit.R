log_path <- here::here("data", "manual", "recall_audit_requests.csv")
find_path <- here::here("data", "manual", "recall_audit_findings.csv")
cafes_path <- here::here("data", "clean", "yemeni_cafes.csv")

test_that("the audit stayed within its approved request cap and excluded sources", {
  skip_if_not(file.exists(log_path))
  lg <- readr::read_csv(log_path, show_col_types = FALSE)
  expect_lte(nrow(lg), 150)
  expect_false(any(grepl("google|yelp|instagram|facebook", lg$url, ignore.case = TRUE)))
  # a host that answered 403 or 429 is never requested again after that answer
  bad <- lg[lg$status %in% c(403, 429), ]
  for (i in seq_len(nrow(bad))) {
    later <- lg[lg$host == bad$host[i] & lg$fetched_at > bad$fetched_at[i], ]
    expect_equal(nrow(later), 0L, info = bad$host[i])
  }
})

test_that("every audit finding marked as added is in the dataset with a news source and a window", {
  skip_if_not(file.exists(find_path) && file.exists(cafes_path))
  f <- readr::read_csv(find_path, show_col_types = FALSE)
  x <- readr::read_csv(cafes_path, show_col_types = FALSE)
  added <- f$dataset_id[!is.na(f$dataset_id) & grepl("^audit_", f$dataset_id)]
  expect_true(length(added) >= 1)
  hit <- x[x$cafe_id %in% added, ]
  expect_equal(nrow(hit), length(added))
  expect_true(all(hit$location_source == "news_story"))
  expect_true(all(hit$venue_type == "cafe"))
  expect_true(all(hit$date_lower <= hit$date_upper))
  expect_true(all(grepl("^https://", hit$source_url)))
})
