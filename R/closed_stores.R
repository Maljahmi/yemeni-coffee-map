# stores that older Wayback captures list but the current locators do not

# street words that do not identify a street
closed_skip_words <- c("n", "s", "e", "w", "ne", "nw", "se", "sw", "north", "south", "east", "west",
                       "st", "street", "ave", "avenue", "rd", "road", "blvd", "dr", "drive", "ln", "ste")

# house number plus the first street word of 3+ letters or digits
closed_keys <- function(stores) {
  addr <- wb_norm(stores$address)
  num <- sub("^([0-9]+( [0-9]+)?) .*$", "\\1", addr)
  words <- strsplit(sub("^[0-9]+( [0-9]+)? ", "", addr), " ")
  tok <- vapply(words, function(w) {
    w <- w[nchar(w) >= 3 & !w %in% closed_skip_words]
    if (length(w)) w[1] else NA_character_
  }, "")
  tibble::tibble(cafe_id = stores$cafe_id,
                 pattern = ifelse(is.na(tok), NA_character_, paste0("\\b", num, "\\b.{0,12}\\b", tok, "\\b")))
}

# hand-reviewed closed stores
read_closed_manual <- function(path) {
  readr::read_csv(path, col_types = readr::cols(.default = "c")) |>
    dplyr::mutate(lat = as.numeric(lat), lon = as.numeric(lon))
}

# closed stores in the locator columns
closed_locator_rows <- function(manual) {
  tibble::tibble(
    cafe_id = manual$cafe_id, name = manual$name, chain = manual$chain,
    address = manual$address, city = manual$city, state = manual$state, zip = manual$zip,
    lat = manual$lat, lon = manual$lon,
    hours = NA_character_, hours_raw = NA_character_,
    status = "closed", location_source = "wayback_capture",
    source_url = manual$last_seen_url,
    fetched_at = as.POSIXct(manual$last_seen, format = "%Y%m%d%H%M%S", tz = "UTC"))
}

write_closed_locator_csv <- function(rows, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  out <- rows
  out$fetched_at <- format(out$fetched_at, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  readr::write_csv(out, path, na = "")
  path
}

# first listing and last earlier complete capture without the store, for closed stores
wb_closed_evidence <- function(stores, fetched) {
  cl <- stores[stores$status == "closed", ]
  purrr::map_dfr(unique(cl$chain), function(ch) {
    st <- cl[cl$chain == ch, ]
    caps <- wb_chain_captures(ch, stores, fetched)
    keys <- closed_keys(st)
    caps$cids <- lapply(caps$file, function(f) wb_listed_ids(wb_page_text(f), keys))
    purrr::map_dfr(st$cafe_id, function(id) {
      listed <- vapply(caps$cids, function(x) id %in% x, logical(1))
      if (!any(listed)) return(NULL)
      first <- which(listed)[1]
      prior <- which(caps$complete & !listed & caps$timestamp < caps$timestamp[first])
      tibble::tibble(
        cafe_id = id, chain = ch,
        upper = as.Date(substr(caps$timestamp[first], 1, 8), "%Y%m%d"),
        upper_url = wb_capture_url(caps$timestamp[first], caps$original[first]),
        lower = if (length(prior)) as.Date(substr(caps$timestamp[max(prior)], 1, 8), "%Y%m%d") else as.Date(NA),
        lower_url = if (length(prior)) wb_capture_url(caps$timestamp[max(prior)], caps$original[max(prior)]) else NA_character_)
    })
  })
}

# text of a capture with scripts, styles, tags and clock times removed
closed_capture_text <- function(path) {
  t <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = " ")
  t <- gsub("<script[^>]*>.*?</script>|<style[^>]*>.*?</style>", " ", t)
  t <- gsub("<[^>]+>", " ", t)
  t <- gsub("&nbsp;|&#160;|&amp;", " ", t)
  t <- gsub("[0-9]{1,2}[[:space:]]*(am|pm)\\b", " ", t, ignore.case = TRUE)
  t <- gsub("Now Open|Hours of O peration|Open now", " ; ", t)
  gsub("[[:space:]]+", " ", t)
}

# addresses (street, city, state, ZIP) in the cached captures that match no current store
wb_closed_candidates <- function(stores, fetched) {
  rx <- paste0("([0-9][0-9-]{1,8}[[:space:]]+[A-Za-z0-9 .#'-]{3,45}?),?[[:space:]]+",
                "([A-Z][A-Za-z .'-]{2,25}),?[[:space:]]+([A-Z]{2})[[:space:]]+([0-9]{5})")
  caps <- fetched[!is.na(fetched$file), ]
  rows <- purrr::pmap_dfr(list(caps$file, caps$chain, caps$timestamp), function(f, ch, ts) {
    txt <- closed_capture_text(f)
    m <- stringr::str_match_all(txt, rx)[[1]]
    if (!nrow(m)) return(NULL)
    loc <- stringr::str_locate_all(txt, rx)[[1]]
    pre <- substring(txt, pmax(1, loc[, 1] - 45), loc[, 1] - 1)
    tibble::tibble(chain = ch, timestamp = ts, street = m[, 2], city = m[, 3], state = m[, 4], zip = m[, 5],
                   coming_soon = grepl("coming soon|projected opening", pre, ignore.case = TRUE))
  })
  num <- function(s) sub("^([0-9][0-9-]*).*$", "\\1", s)
  rows$num <- num(rows$street)
  cur <- stores[stores$status != "closed" & !is.na(stores$address), ]
  cur_num <- num(cur$address)
  rows$current <- vapply(seq_len(nrow(rows)), function(i) {
    any(cur_num == rows$num[i] & (cur$zip == rows$zip[i] | cur$state == rows$state[i]), na.rm = TRUE)
  }, logical(1))
  rows[!rows$current, ] |>
    dplyr::group_by(chain, num, zip) |>
    dplyr::summarise(street = dplyr::first(street), city = dplyr::first(city), state = dplyr::first(state),
                     captures = dplyr::n_distinct(timestamp),
                     captures_listed_open = dplyr::n_distinct(timestamp[!coming_soon]),
                     first_open = if (any(!coming_soon)) min(timestamp[!coming_soon]) else NA_character_,
                     last_open = if (any(!coming_soon)) max(timestamp[!coming_soon]) else NA_character_,
                     .groups = "drop") |>
    dplyr::filter(captures_listed_open > 0) |>
    dplyr::arrange(chain, first_open)
}
