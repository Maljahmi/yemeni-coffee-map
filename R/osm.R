# overpass queries over the U.S.
osm_header <- function(timeout = 300) {
  sprintf('[out:json][timeout:%d];area["ISO3166-1"="US"][admin_level=2]->.us;', timeout)
}
osm_timeouts <- c(cuisine = 300, chains = 900, generic = 300)
osm_queries <- list(
  cuisine = 'nwr(area.us)["cuisine"~"yemeni",i];',
  chains = paste0('nwr(area.us)["amenity"="cafe"]',
                  '["name"~"haraz|qahwah house|arwa|mok.f.|qamaria|moka *(&|and) *co",i];'),
  generic = paste0('nwr(area.us)["amenity"="cafe"]',
                   '["name"~"yemen|mokha|mocca|qahwa|qishr|adeni|sana.?a",i];')
)

# one query, cached, at least 10 s apart; a timed-out response is never kept
fetch_overpass <- function(q) {
  body <- paste0(osm_header(osm_timeouts[[q]]), "(", osm_queries[[q]], ");out center tags;")
  url <- paste0("https://overpass-api.de/api/interpreter?data=", utils::URLencode(body, reserved = TRUE))
  hit <- fetch_cached(url, "osm", ext = "json", max_age_days = Inf, interval_s = 10)
  js <- jsonlite::fromJSON(hit$path, simplifyVector = FALSE)
  if (!is.null(js$remark)) {
    file.remove(hit$path)
    stop("overpass remark for query ", q, ": ", js$remark)
  }
  hit
}

# parse elements to a tibble
parse_overpass <- function(hit, query) {
  js <- jsonlite::fromJSON(hit$path, simplifyVector = FALSE)
  pick <- function(t, k) { v <- t[[k]]; if (is.null(v) || identical(v, "")) NA_character_ else as.character(v) }
  purrr::map_dfr(js$elements, function(e) {
    t <- e$tags
    lat <- if (!is.null(e$lat)) e$lat else e$center$lat
    lon <- if (!is.null(e$lon)) e$lon else e$center$lon
    tibble::tibble(
      osm_type = e$type, osm_id = as.character(e$id), query = query,
      name = pick(t, "name"), brand = pick(t, "brand"), amenity = pick(t, "amenity"),
      cuisine = pick(t, "cuisine"),
      housenumber = pick(t, "addr:housenumber"), street = pick(t, "addr:street"),
      city = pick(t, "addr:city"), state = pick(t, "addr:state"), zip = pick(t, "addr:postcode"),
      opening_hours = pick(t, "opening_hours"),
      lat = if (is.null(lat)) NA_real_ else as.numeric(lat),
      lon = if (is.null(lon)) NA_real_ else as.numeric(lon),
      fetched_at = format(hit$fetched_at, "%Y-%m-%dT%H:%M:%SZ")
    )
  })
}

# all queries, stacked
fetch_osm_raw <- function() {
  purrr::map_dfr(names(osm_queries), function(q) parse_overpass(fetch_overpass(q), q))
}

# chain name patterns (name must look like the chain, not just contain a word)
osm_chain_patterns <- c(
  Haraz = "haraz", `Qahwah House` = "qahwah house", Qamaria = "qamaria",
  MOKAFE = "mok.f.", `Moka & Co` = "moka *(&|and) *co($|[^a-z])",
  Arwa = "(^|[^a-z])arwa($|[^a-z]).*(coffee|cafe|yemeni)|(coffee|cafe).*(^|[^a-z])arwa($|[^a-z])"
)
osm_strong_terms <- "yemen|mokha|qishr|adeni|sana.?a"
osm_coffee_cuisine <- "coffee|tea|cafe|bakery|pastry|dessert"

# chain label from name, NA if none
osm_chain_of <- function(name) {
  out <- rep(NA_character_, length(name))
  for (ch in names(osm_chain_patterns)) {
    hit <- is.na(out) & stringr::str_detect(tolower(dplyr::coalesce(name, "")), osm_chain_patterns[[ch]])
    out[hit] <- ch
  }
  out
}

# classify raw hits: keep, or drop with a reason
classify_osm <- function(raw) {
  raw |>
    dplyr::group_by(osm_type, osm_id) |>
    dplyr::summarise(dplyr::across(-query, dplyr::first),
                     queries = paste(sort(unique(query)), collapse = ";"),
                     .groups = "drop") |>
    dplyr::mutate(
      chain = osm_chain_of(name),
      poly_state = osm_state_of(lat, lon),
      state = dplyr::coalesce(state, poly_state),
      yem_cuisine = stringr::str_detect(tolower(dplyr::coalesce(cuisine, "")), "yemeni|yemini"),
      yem_name = stringr::str_detect(tolower(dplyr::coalesce(name, "")), osm_strong_terms),
      is_cafe = dplyr::coalesce(amenity == "cafe", FALSE) |
        stringr::str_detect(tolower(dplyr::coalesce(cuisine, "")), osm_coffee_cuisine),
      in_us = !is.na(poly_state) & dplyr::between(lat, 18, 72) & dplyr::between(lon, -180, -64),
      drop_reason = dplyr::case_when(
        is.na(name) ~ "no_name",
        !in_us ~ "outside_us_or_no_coords",
        is.na(chain) & !yem_cuisine & !yem_name ~ "ambiguous_name_no_yemeni_signal",
        is.na(chain) & !is_cafe ~ "restaurant_not_cafe",
        TRUE ~ NA_character_
      )
    )
}

# accent-free chain label
chain_key <- function(x) stringi::stri_trans_general(x, "Latin-ASCII")

# state polygons from the project tigris cache (never downloaded here)
osm_state_of <- function(lat, lon) {
  shp <- file.path(here::here("data", "raw", "tigris"), "cb_2024_us_state_500k.shp")
  if (!file.exists(shp)) stop("tigris state cache missing: ", shp, "; a download needs approval")
  st <- sf::st_read(shp, quiet = TRUE) |> sf::st_transform(4326)
  st <- st[st$STUSPS %in% c(state.abb, "DC"), ]
  out <- rep(NA_character_, length(lat))
  ok <- !is.na(lat) & !is.na(lon)
  if (any(ok)) {
    pts <- sf::st_as_sf(data.frame(lon = lon[ok], lat = lat[ok]), coords = c("lon", "lat"), crs = 4326)
    sf::sf_use_s2(FALSE)
    hit <- sf::st_intersects(pts, st)
    sf::sf_use_s2(TRUE)
    out[ok] <- vapply(hit, function(h) if (length(h)) st$STUSPS[h[1]] else NA_character_, character(1))
  }
  out
}

# census place names from the project tigris cache, for points with no city tag
osm_place_of <- function(city, lat, lon, state) {
  out <- city
  codes <- unique(tigris::fips_codes[, c("state", "state_code")])
  cache <- here::here("data", "raw", "tigris")
  sf::sf_use_s2(FALSE)
  on.exit(sf::sf_use_s2(TRUE), add = TRUE)
  need <- is.na(city) & !is.na(state) & !is.na(lat) & !is.na(lon)
  for (s in unique(state[need])) {
    shp <- file.path(cache, sprintf("cb_2024_%s_place_500k.shp", codes$state_code[match(s, codes$state)]))
    if (!file.exists(shp)) {
      warning("place polygons missing for ", s, "")
      next
    }
    pl <- sf::st_read(shp, quiet = TRUE) |> sf::st_transform(4326)
    idx <- which(need & state == s)
    pts <- sf::st_as_sf(data.frame(lon = lon[idx], lat = lat[idx]), coords = c("lon", "lat"), crs = 4326)
    hit <- sf::st_intersects(pts, pl)
    out[idx] <- vapply(hit, function(h) if (length(h)) pl$NAME[h[1]] else NA_character_, character(1))
  }
  out
}

# distance matrix in meters, osm rows by locator rows
osm_dist_m <- function(osm, stores) {
  mk <- function(d) sf::st_as_sf(d, coords = c("lon", "lat"), crs = 4326)
  sf::st_distance(mk(osm), mk(stores)) |> unclass()
}

# normalized name for fuzzy matching
norm_name <- function(x) {
  x <- tolower(dplyr::coalesce(x, ""))
  x <- stringr::str_replace_all(x, "[^a-z0-9 ]", " ")
  x <- paste0(" ", x, " ")
  x <- stringr::str_replace_all(x, " (coffee|co|cafe|house|yemeni|the|llc|inc) ", "  ")
  stringr::str_squish(x)
}

# match osm rows to existing locator stores
match_osm_to_stores <- function(osm, stores, max_m = 300, chain_max_m = 300, min_sim = 0.8) {
  has_xy <- !is.na(stores$lat) & !is.na(stores$lon)
  osm$matched_id <- NA_character_
  osm$match_how <- NA_character_
  if (any(has_xy) && nrow(osm)) {
    s <- stores[has_xy, ]
    dm <- osm_dist_m(osm, s)
    for (i in seq_len(nrow(osm))) {
      near <- which(dm[i, ] <= max(max_m, chain_max_m))
      if (!length(near)) next
      same_chain <- !is.na(osm$chain[i]) & chain_key(s$chain[near]) %in% chain_key(osm$chain[i])
      sim <- stringdist::stringsim(norm_name(osm$name[i]), norm_name(s$name[near]), method = "jw")
      # chain rows: same chain within chain_max_m, any name; others: fuzzy name plus distance
      ok <- (same_chain & dm[i, near] <= chain_max_m) | (!same_chain & (sim >= min_sim | dm[i, near] <= 30))
      ok <- ok & (same_chain | dm[i, near] <= 150)
      if (any(ok, na.rm = TRUE)) {
        j <- near[ok][which.min(dm[i, near[ok]])]
        osm$matched_id[i] <- s$cafe_id[j]; osm$match_how[i] <- "distance_name"
      }
    }
  }
  # coordinate-less stores: chain plus city and state
  nx <- stores[!has_xy, ]
  for (i in which(is.na(osm$matched_id) & !is.na(osm$chain))) {
    h <- chain_key(nx$chain) == chain_key(osm$chain[i]) & !is.na(osm$city[i]) & !is.na(osm$state[i]) &
      tolower(nx$city) == tolower(osm$city[i]) & nx$state == osm$state[i]
    if (any(h, na.rm = TRUE)) {
      osm$matched_id[i] <- nx$cafe_id[which(h)[1]]; osm$match_how[i] <- "chain_city_state"
    }
  }
  osm
}

# flag duplicate osm features (same normalized name within 150 m), keep node and fuller tags
dedupe_osm_internal <- function(osm, max_m = 150) {
  if (nrow(osm) < 2) return(dplyr::mutate(osm, internal_dup = FALSE))
  osm <- osm |>
    dplyr::mutate(.rank = (osm_type != "node") + is.na(city) + is.na(street) + is.na(opening_hours)) |>
    dplyr::arrange(.rank, osm_type, osm_id)
  dm <- osm_dist_m(osm, osm)
  nn <- norm_name(osm$name)
  dup <- rep(FALSE, nrow(osm))
  for (i in seq_len(nrow(osm))) {
    if (dup[i]) next
    j <- which(seq_len(nrow(osm)) > i & !dup & dm[i, ] <= max_m &
                 stringdist::stringsim(nn[i], nn, method = "jw") >= 0.85)
    dup[j] <- TRUE
  }
  osm$internal_dup <- dup
  dplyr::select(osm, -.rank)
}

# full build: classify, match, flag
build_osm <- function(raw, stores, dup_file = NULL, excl_file = NULL) {
  cl <- classify_osm(raw)
  kept <- cl[is.na(cl$drop_reason), ]
  kept <- dedupe_osm_internal(kept)
  kept <- match_osm_to_stores(kept, stores)
  # hand-confirmed duplicates the geometry rules miss
  if (!is.null(dup_file)) {
    dups <- readr::read_csv(dup_file, col_types = readr::cols(.default = "c"))
    hit <- match(paste0(kept$osm_type, "/", kept$osm_id), dups$osm_key)
    kept$matched_id[!is.na(hit)] <- dups$cafe_id[hit[!is.na(hit)]]
    kept$match_how[!is.na(hit)] <- "manual_confirmed"
  }
  # rows a hand check showed are not a Yemeni cafe or no longer open, with the reason
  kept$excluded_note <- NA_character_
  if (!is.null(excl_file)) {
    ex <- readr::read_csv(excl_file, col_types = readr::cols(.default = "c"))
    hit <- match(paste0(kept$osm_type, "/", kept$osm_id), ex$osm_key)
    kept$excluded_note[!is.na(hit)] <- ex$reason[hit[!is.na(hit)]]
  }
  kept$final_drop <- dplyr::case_when(
    !is.na(kept$excluded_note) ~ "excluded_after_hand_check",
    kept$internal_dup ~ "osm_internal_duplicate",
    !is.na(kept$matched_id) ~ "already_in_locator_stores",
    TRUE ~ NA_character_)
  list(classified = cl, matched = kept)
}

# shape new osm rows to locator columns
osm_to_locator <- function(matched) shape_osm(matched[is.na(matched$final_drop), ])

# locator-column shaping
shape_osm <- function(new) {
  new |>
    dplyr::transmute(
      cafe_id = paste0("osm_", osm_type, "_", osm_id),
      name, chain,
      address = dplyr::if_else(!is.na(street),
                               stringr::str_squish(paste(dplyr::coalesce(housenumber, ""), street)),
                               NA_character_),
      city = osm_place_of(city, lat, lon, state), state, zip,
      lat, lon,
      hours = opening_hours, hours_raw = opening_hours,
      status = "open", location_source = "osm",
      source_url = paste0("https://www.openstreetmap.org/", osm_type, "/", osm_id),
      fetched_at
    )
}

# coverage per chain: matched, osm-only, locator-only
osm_coverage <- function(matched, stores) {
  ch <- matched[!is.na(matched$chain) & !matched$internal_dup & !matched$final_drop %in% "excluded_after_hand_check", ]
  osm_part <- ch |>
    dplyr::transmute(chain, status = dplyr::if_else(is.na(matched_id), "osm_only", "both"),
                     cafe_id = dplyr::coalesce(matched_id, paste0("osm_", osm_type, "_", osm_id)),
                     name, city, state, lat, lon)
  loc_only <- stores |>
    dplyr::filter(!cafe_id %in% ch$matched_id) |>
    dplyr::mutate(chain = chain_key(chain)) |>
    dplyr::transmute(chain, status = "locator_only", cafe_id, name, city, state, lat, lon)
  dplyr::bind_rows(osm_part, loc_only) |> dplyr::arrange(chain, status, state, city)
}

# coordinate proposals for coordinate-less stores (city+state matches only)
osm_coord_proposals <- function(matched, stores) {
  nx <- stores[is.na(stores$lat) | is.na(stores$lon), ]
  m <- matched[!is.na(matched$match_how) & matched$match_how == "chain_city_state", ]
  m |>
    dplyr::inner_join(dplyr::select(nx, cafe_id, store_name = name), by = c("matched_id" = "cafe_id")) |>
    dplyr::transmute(cafe_id = matched_id, osm_type, osm_id, osm_name = name, lat, lon,
                     note = "OSM chain feature matched on city and state; verify before copying to data/manual/coordinates.csv")
}

# every dropped osm hit with its reason
osm_dropped <- function(b) {
  a <- b$classified[!is.na(b$classified$drop_reason), ] |>
    dplyr::mutate(reason = drop_reason, matched_id = NA_character_)
  m <- b$matched[!is.na(b$matched$final_drop), ] |>
    dplyr::mutate(reason = final_drop, note = excluded_note)
  dplyr::bind_rows(a, m) |>
    dplyr::select(reason, osm_type, osm_id, name, city, state, cuisine, lat, lon, queries, matched_id, note)
}

# write a csv
write_osm_csv <- function(d, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  readr::write_csv(d, path, na = "")
  path
}
# yemeni restaurants set aside from the cafe spine
osm_restaurants <- function(b) {
  shape_osm(b$classified[!is.na(b$classified$drop_reason) & b$classified$drop_reason == "restaurant_not_cafe", ])
}

