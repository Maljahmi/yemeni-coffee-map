# pipeline wrappers for the date windows

# list pages whose captures are read, by chain
wb_list_page_patterns <- list(
  "Arwa" = "^/locations/?$",
  "Haraz" = "^/pages/([a-z-]+-)?locations(-and-hours)?$",
  "MOKAFÉ" = "^/pages/locations$",
  "Moka & Co" = "^/locations/?$",
  "Qahwah House" = "^/locations/?$",
  "Qamaria" = "^/cafes/?$"
)

# cdx listing for every chain
wb_fetch_listings <- function() {
  purrr::pmap_dfr(wb_chain_queries, function(chain, prefix, pattern) {
    caps <- wb_list_captures(prefix, pattern)
    caps$chain <- chain
    caps
  })
}

# fetch every capture of the chain list pages
wb_fetch_all_captures <- function(listing) {
  listing$path <- sub("^https?://(www[.])?[^/]+", "", listing$original)
  sel <- purrr::map_dfr(names(wb_list_page_patterns), function(ch) {
    listing[listing$chain == ch & grepl(wb_list_page_patterns[[ch]], listing$path), ]
  })
  sel <- sel[order(sel$chain, sel$timestamp), ]
  purrr::pmap_dfr(sel, function(timestamp, original, digest, statuscode, chain, path) {
    hit <- wb_fetch_capture(timestamp, original)
    tibble::tibble(chain = chain, timestamp = timestamp, original = original,
                   file = if (is.null(hit)) NA_character_ else hit$path,
                   cached = if (is.null(hit)) NA else hit$cached)
  })
}

# captures that could not be fetched or listed no stores
wb_unusable_captures <- function(stores, fetched) {
  purrr::map_dfr(unique(fetched$chain), function(ch) {
    caps <- wb_chain_captures(ch, stores, fetched)
    caps[!caps$usable, c("chain", "timestamp", "original", "n_listed")]
  }) |>
    dplyr::bind_rows(
      fetched[is.na(fetched$file), c("chain", "timestamp", "original")] |>
        dplyr::mutate(n_listed = NA_integer_))
}

# gdelt queries: one full-range job per chain and one per independent name
gdelt_jobs <- function(stores, today = as.Date("2026-11-19")) {
  filters <- "sourcelang:english sourcecountry:US"
  chain_start <- c("Haraz" = 2020, "Qahwah House" = 2017, "Arwa" = 2022,
                   "Qamaria" = 2020, "MOKAFÉ" = 2017, "Moka & Co" = 2024)
  # yearly windows: full-range queries returned empty results from GDELT
  chains <- purrr::imap_dfr(gdelt_chain_terms, function(term, chain) {
    yrs <- chain_start[[chain]]:as.integer(format(today, "%Y"))
    tibble::tibble(kind = "chain", label = chain,
                   query = paste(term, gdelt_open_terms, filters),
                   start = as.Date(paste0(yrs, "-01-01")),
                   end = pmin(as.Date(paste0(yrs, "-12-31")), today))
  })
  ind <- stores |>
    dplyr::filter(is.na(chain)) |>
    dplyr::mutate(nm = trimws(gsub("[\"'’&]", " ", name)), city = dplyr::coalesce(city, "")) |>
    dplyr::distinct(nm, city)
  dplyr::bind_rows(chains, tibble::tibble(
    kind = "independent", label = trimws(paste(ind$nm, ind$city)),
    query = trimws(paste0("\"", ind$nm, "\" ", ifelse(nzchar(ind$city), paste0("\"", ind$city, "\" "), ""),
                          gdelt_open_terms, " ", filters)),
    start = as.Date("2017-01-01"), end = today))
}

# run all gdelt jobs; failed jobs are retried once after a pause, windows at the 250 cap split by quarter
gdelt_fetch_all <- function(stores, retry_wait_s = 960, offline = FALSE) {
  jobs <- gdelt_jobs(stores)
  try_job <- function(j) {
    res <- tryCatch(gdelt_search(j$query, j$start, j$end, offline = offline), error = function(e) {
      message("gdelt failed: ", j$label, " ", j$start, ": ", substr(conditionMessage(e), 1, 100))
      NULL
    })
    if (is.null(res)) return(NULL)
    message(sprintf("%-11s %-28s %s n=%d", j$kind, substr(j$label, 1, 28), j$start, nrow(res)))
    if (nrow(res)) { res$kind <- j$kind; res$label <- j$label }
    res
  }
  out <- list(); failed <- list()
  run <- function(j) {
    r <- try_job(j)
    if (is.null(r)) { failed[[length(failed) + 1]] <<- j; return(invisible(NULL)) }
    out[[length(out) + 1]] <<- r
    if (nrow(r) >= 250 && j$kind == "chain") {
      q <- seq(j$start, j$end, by = "3 months")
      for (k in seq_along(q)) {
        jq <- j; jq$start <- q[k]; jq$end <- min(q[k] + 92, j$end)
        run(jq)
      }
    }
  }
  for (i in seq_len(nrow(jobs))) run(jobs[i, ])
  if (length(failed) && !offline) {
    # blocked queries stay blocked for a while, so wait before one more pass
    retry <- dplyr::bind_rows(failed); failed <- list()
    message("waiting ", retry_wait_s, " s before retrying ", nrow(retry), " failed jobs")
    Sys.sleep(retry_wait_s)
    for (i in seq_len(nrow(retry))) run(retry[i, ])
  }
  failed_jobs <- if (length(failed)) dplyr::bind_rows(failed) else NULL
  if (!is.null(failed_jobs)) {
    write_dates_csv(failed_jobs[, c("kind", "label", "start", "end")],
                    here::here("output", "gdelt_failed_jobs.csv"))
  }
  dplyr::bind_rows(out)
}
