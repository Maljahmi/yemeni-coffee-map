# official permit, license and inspection records (Task 1.9)

# cached json get; hub hosts get a 60 second interval
permit_get <- function(url, subdir = "permits", interval_s = 5, max_age_days = 30) {
  hit <- fetch_cached(url, subdir, ext = "json", max_age_days = max_age_days, interval_s = interval_s)
  list(path = hit$path, fetched_at = hit$fetched_at, cached = hit$cached,
       data = jsonlite::read_json(hit$path, simplifyVector = TRUE))
}

# soda resource url with a where clause
soda_url <- function(host, id, where, select = NULL, limit = 200, order = NULL) {
  q <- c(`$where` = where, `$select` = select, `$order` = order, `$limit` = as.character(limit))
  paste0("https://", host, "/resource/", id, ".json?",
         paste0(names(q), "=", vapply(q, curl::curl_escape, ""), collapse = "&"))
}

permit_bound_types <- c("lower", "upper")

# one window per store: largest lower bound and smallest upper bound over its records
permit_store_windows <- function(permits) {
  p <- tibble::as_tibble(permits)
  p <- p[p$bound %in% permit_bound_types, ]
  if (!nrow(p)) {
    return(tibble::tibble(cafe_id = character(), lower = as.Date(character()), upper = as.Date(character()),
                          portals = character(), urls = character()))
  }
  p |>
    dplyr::mutate(record_date = as.Date(record_date)) |>
    dplyr::group_by(cafe_id) |>
    dplyr::summarise(
      lower = if (any(bound == "lower")) max(record_date[bound == "lower"]) else as.Date(NA),
      upper = if (any(bound == "upper")) min(record_date[bound == "upper"]) else as.Date(NA),
      portals = paste(unique(portal), collapse = "; "), urls = paste(unique(record_url), collapse = " "),
      .groups = "drop")
}
