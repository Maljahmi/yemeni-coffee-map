# final deduplication across all sources

dedup_max_m <- 150
dedup_min_sim <- 0.85

# street line: house number plus street name, lowercase
street_line <- function(address) {
  x <- stringr::str_extract(address, "^[^,#]+")
  x <- stringr::str_to_lower(stringr::str_replace_all(x, "[^A-Za-z0-9 ]", " "))
  x <- stringr::str_replace_all(x, "\\b(suite|ste|unit|apt)\\b.*$", "")
  stringr::str_squish(x)
}

# name key: ASCII, no apostrophes, generic words dropped
dedup_norm_name <- function(x) {
  norm_name(gsub("'", "", stringi::stri_trans_general(x, "Latin-ASCII")))
}

house_no <- function(street) stringr::str_extract(street, "^[0-9]+")

# candidate pairs from the three rules
dup_pairs <- function(stores) {
  s <- tibble::as_tibble(stores) |>
    dplyr::mutate(.chain = chain_key(chain), .street = street_line(address),
                  .city = tolower(city), .nm = dedup_norm_name(name))
  empty <- tibble::tibble(a = character(), b = character(), rule = character(),
                          reason = character(), distance_m = double(), name_sim = double())
  # rules 1 and 2: geocoded pairs within 150 m
  geo <- s[!is.na(s$lat) & !is.na(s$lon), ]
  near <- fuzzyjoin::geo_inner_join(geo, geo, by = c("lon", "lat"), method = "haversine",
                                    unit = "km", max_dist = dedup_max_m / 1000,
                                    distance_col = "dist_km") |>
    dplyr::filter(cafe_id.x < cafe_id.y)
  r12 <- if (nrow(near)) {
    near |>
      dplyr::mutate(
        name_sim = stringdist::stringsim(.nm.x, .nm.y, method = "jw"),
        distance_m = dist_km * 1000,
        both_chain = !is.na(.chain.x) & !is.na(.chain.y),
        rule = dplyr::case_when(
          both_chain & .chain.x == .chain.y ~ "1_same_chain_within_150m",
          is.na(.chain.x) & is.na(.chain.y) & name_sim >= dedup_min_sim ~ "2_independent_name_within_150m",
          TRUE ~ NA_character_)) |>
      dplyr::filter(!is.na(rule)) |>
      dplyr::transmute(a = cafe_id.x, b = cafe_id.y, rule,
                       reason = dplyr::if_else(
                         rule == "1_same_chain_within_150m",
                         paste0("same chain, ", round(distance_m), " m apart"),
                         paste0("no chain, ", round(distance_m), " m apart, name similarity ", round(name_sim, 2))),
                       distance_m, name_sim)
  } else empty
  # rule 3: a row without coordinates, same chain and state
  nox <- s[is.na(s$lat) | is.na(s$lon), ]
  r3 <- if (nrow(nox)) {
    cand <- dplyr::inner_join(nox, s, by = c(".chain", "state"), suffix = c(".x", ".y"),
                              relationship = "many-to-many") |>
      dplyr::filter(!is.na(.chain), cafe_id.x != cafe_id.y)
    cand <- cand |>
      dplyr::mutate(
        city_zip = !is.na(.city.x) & !is.na(.city.y) & .city.x == .city.y &
          !is.na(zip.x) & !is.na(zip.y) & zip.x == zip.y,
        street_eq = !is.na(.street.x) & !is.na(.street.y) & .street.x == .street.y,
        veto = !is.na(house_no(.street.x)) & !is.na(house_no(.street.y)) &
          house_no(.street.x) != house_no(.street.y),
        rule = dplyr::case_when(
          veto ~ NA_character_,
          street_eq ~ "3b_no_coordinates_same_street",
          city_zip ~ "3a_no_coordinates_same_city_zip",
          TRUE ~ NA_character_))
    cand |>
      dplyr::filter(!is.na(rule)) |>
      dplyr::transmute(a = pmin(cafe_id.x, cafe_id.y), b = pmax(cafe_id.x, cafe_id.y), rule,
                       reason = dplyr::if_else(
                         rule == "3b_no_coordinates_same_street",
                         paste0("same chain and state, one row has no coordinates, same street address (",
                                .street.x, ")"),
                         paste0("same chain, city and ZIP, one row has no coordinates (",
                                city.x, " ", zip.x, ")")),
                       distance_m = NA_real_, name_sim = NA_real_) |>
      dplyr::distinct(a, b, .keep_all = TRUE)
  } else empty
  dplyr::bind_rows(r12, r3) |> dplyr::distinct(a, b, .keep_all = TRUE)
}

# connected components of the pair graph
dup_clusters <- function(ids, pairs) {
  g <- igraph::graph_from_data_frame(pairs[, c("a", "b")], directed = FALSE,
                                     vertices = data.frame(name = ids))
  stats::setNames(igraph::components(g)$membership, igraph::V(g)$name)
}

source_rank <- c(store_locator = 1, store_locator_manual = 2, own_website = 2.5, news_story = 2.7, all_the_places = 3, osm = 4)

# merge each cluster into one kept row
dedup_stores <- function(stores, store_dates) {
  stores <- tibble::as_tibble(stores)
  pairs <- dup_pairs(stores)
  empty_merges <- tibble::tibble(
    merge_id = integer(), kept_id = character(), dropped_id = character(), rule = character(),
    reason = character(), distance_m = double(), name_sim = double(),
    kept_name = character(), dropped_name = character(), kept_source = character(),
    dropped_source = character(), fields_filled = character(), date_note = character())
  if (!nrow(pairs)) return(list(stores = stores, merges = empty_merges, pairs = pairs))
  memb <- dup_clusters(stores$cafe_id, pairs)
  stores$.cl <- unname(memb[stores$cafe_id])
  multi <- names(which(table(stores$.cl) > 1))
  fill_cols <- c("address", "city", "zip", "lat", "lon")
  merges <- list()
  keep <- stores[!stores$.cl %in% multi, ]
  dates_out <- list()
  for (cl in multi) {
    grp <- stores[stores$.cl == cl, ]
    grp <- grp[order(source_rank[grp$location_source], rowSums(is.na(grp[fill_cols])), grp$cafe_id), ]
    kept <- grp[1, ]
    dates <- store_dates[match(grp$cafe_id, store_dates$cafe_id), ]
    for (i in seq_len(nrow(grp))[-1]) {
      d <- grp[i, ]
      filled <- character()
      for (col in fill_cols) {
        if (is.na(kept[[col]]) && !is.na(d[[col]])) {
          kept[[col]] <- d[[col]]; filled <- c(filled, col)
        }
      }
      p <- pairs[(pairs$a == kept$cafe_id & pairs$b == d$cafe_id) |
                   (pairs$b == kept$cafe_id & pairs$a == d$cafe_id), ]
      if (!nrow(p)) p <- pairs[pairs$a == d$cafe_id | pairs$b == d$cafe_id, ][1, ]
      merges[[length(merges) + 1]] <- tibble::tibble(
        kept_id = kept$cafe_id, dropped_id = d$cafe_id, rule = p$rule[1], reason = p$reason[1],
        distance_m = p$distance_m[1], name_sim = p$name_sim[1],
        kept_name = kept$name, dropped_name = d$name,
        kept_source = kept$location_source, dropped_source = d$location_source,
        fields_filled = paste(filled, collapse = ";"), date_note = "")
    }
    keep <- dplyr::bind_rows(keep, kept)
    # intersect the windows of every row in the cluster
    lo <- max(dates$date_lower); up <- min(dates$date_upper)
    # only rows that supply the merged lower or upper bound are credited as sources
    use <- if (lo <= up) which(dates$date_lower == lo | dates$date_upper == up) else seq_len(nrow(dates))
    dates_out[[kept$cafe_id]] <- list(
      lower = if (lo <= up) lo else dates$date_lower[1],
      upper = if (lo <= up) up else dates$date_upper[1],
      source = paste(unique(unlist(strsplit(dates$date_source[use], ";"))), collapse = ";"),
      note = if (lo <= up) "" else "merged rows' date windows do not overlap; kept row's window used")
  }
  merges <- dplyr::bind_rows(merges) |>
    dplyr::mutate(merge_id = dplyr::row_number(), .before = 1)
  out <- keep |>
    dplyr::select(-.cl) |>
    dplyr::arrange(chain, state, city, name)
  # window changes recorded for the merge file and the date join
  win <- tibble::tibble(cafe_id = names(dates_out),
                        date_lower = as.Date(vapply(dates_out, function(x) format(x$lower), "", USE.NAMES = FALSE)),
                        date_upper = as.Date(vapply(dates_out, function(x) format(x$upper), "", USE.NAMES = FALSE)),
                        date_source = vapply(dates_out, function(x) x$source, "", USE.NAMES = FALSE),
                        date_note = vapply(dates_out, function(x) x$note, "", USE.NAMES = FALSE))
  merges$date_note <- win$date_note[match(merges$kept_id, win$cafe_id)]
  list(stores = out, merges = merges, pairs = pairs, windows = win)
}
