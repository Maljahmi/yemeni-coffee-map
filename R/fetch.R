# settings
ua_string <- "yemeni-coffee-research/0.1 (academic dataset)"
fetch_interval_s <- 5

# documented robots exceptions (data/METHODOLOGY.md, section 3)
robots_exceptions <- c("nominatim.openstreetmap.org", "overpass-api.de")

# raw file naming
raw_slug <- function(url) {
  s <- gsub("[^A-Za-z0-9]+", "_", sub("^https?://", "", url))
  if (nchar(s) > 80) s <- paste0(substr(s, 1, 60), "_", substr(rlang::hash(url), 1, 12))
  s
}

parse_raw_ts <- function(path) {
  as.POSIXct(sub(".*_(\\d{8}T\\d{6}Z)\\.[a-z]+$", "\\1", basename(path)),
             format = "%Y%m%dT%H%M%SZ", tz = "UTC")
}

# robots check
assert_robots_ok <- function(url) {
  host <- httr2::url_parse(url)$hostname
  path <- httr2::url_parse(url)$path
  ok <- suppressMessages(robotstxt::paths_allowed(path, domain = host, bot = ua_string,
                                                  warn = FALSE))
  if (!isTRUE(ok)) stop("robots.txt disallows ", url)
  invisible(TRUE)
}

# polite cached fetch: reads the frozen cache (any age) unless YC_ONLINE=1
fetch_cached <- function(url, subdir, ext = "html", max_age_days = 1,
                         interval_s = fetch_interval_s, timeout_s = 120, offline = FALSE,
                         secret_query = NULL) {
  offline <- offline || Sys.getenv("YC_ONLINE") != "1"
  dir <- here::here("data", "raw", subdir)
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  slug <- raw_slug(url)
  hits <- list.files(dir, pattern = paste0("^", slug, "_\\d{8}T\\d{6}Z\\.", ext, "$"),
                     full.names = TRUE)
  if (length(hits)) {
    newest <- sort(hits, decreasing = TRUE)[1]
    ts <- parse_raw_ts(newest)
    if (offline || difftime(Sys.time(), ts, units = "days") < max_age_days) {
      return(list(url = url, path = newest, fetched_at = ts, cached = TRUE))
    }
  }
  if (offline) stop("not cached and offline (set YC_ONLINE=1 to fetch): ", url)
  host <- httr2::url_parse(url)$hostname
  if (!host %in% robots_exceptions) assert_robots_ok(url)
  req <- httr2::request(url)
  # secret query values (API keys) stay out of file names and the cache key
  if (length(secret_query)) req <- httr2::req_url_query(req, !!!secret_query)
  resp <- req |>
    httr2::req_user_agent(ua_string) |>
    httr2::req_timeout(timeout_s) |>
    httr2::req_options(accept_encoding = "gzip,deflate") |>
    httr2::req_throttle(capacity = 1, fill_time_s = interval_s, realm = host) |>
    httr2::req_retry(max_tries = 3, backoff = function(i) 5 * 2^i) |>
    httr2::req_perform()
  ts <- as.POSIXct(format(Sys.time(), tz = "UTC"), tz = "UTC")
  path <- file.path(dir, paste0(slug, "_", format(ts, "%Y%m%dT%H%M%SZ"), ".", ext))
  writeBin(httr2::resp_body_raw(resp), path)
  manifest <- here::here("data", "raw", "MANIFEST.csv")
  readr::write_csv(tibble::tibble(source = host, file = file.path(subdir, basename(path)),
                                  retrieved = format(ts, "%Y-%m-%d"),
                                  sha256 = digest::digest(path, algo = "sha256", file = TRUE)),
                   manifest, append = file.exists(manifest))
  list(url = url, path = path, fetched_at = ts, cached = FALSE)
}
