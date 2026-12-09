# Idea 1: geography for the hazard panel

# metropolitan CBSAs and their counties (2023 delineation)
model_metro_counties <- function(deli_path) {
  read_delineation(deli_path) |> dplyr::filter(cbsa_type == "metro")
}

# metro polygons, store points and a store-to-CBSA distance matrix (meters, EPSG 5070)
model_geo <- function(cafes, metro, county_shp, zip_county_file) {
  crs_m <- 5070
  cty <- sf::st_read(county_shp, quiet = TRUE) |> sf::st_transform(crs_m)
  cty <- cty[, "GEOID"]
  zc <- readr::read_csv(zip_county_file, col_types = readr::cols(.default = "c"))

  # one polygon per metro CBSA
  m <- dplyr::inner_join(cty, metro, by = c(GEOID = "geoid"))
  poly <- m |>
    dplyr::group_by(cbsa_code, cbsa_title) |>
    dplyr::summarise(geometry = sf::st_union(geometry), .groups = "drop")

  # store points, with the county centroid for stores that have no point
  pt <- !is.na(cafes$lat) & !is.na(cafes$lon)
  geom <- sf::st_sfc(rep(list(sf::st_point()), nrow(cafes)), crs = crs_m)
  geom[pt] <- sf::st_geometry(sf::st_transform(
    sf::st_as_sf(cafes[pt, c("lon", "lat")], coords = c("lon", "lat"), crs = 4326), crs_m))
  county_fips <- rep(NA_character_, nrow(cafes))
  if (any(!pt)) {
    cf <- county_by_zip(cafes[!pt, ], zc)
    county_fips[!pt] <- cf
    cen <- sf::st_centroid(sf::st_geometry(cty))[match(cf, cty$GEOID)]
    ok <- !is.na(cf) & !sf::st_is_empty(cen)
    geom[which(!pt)[ok]] <- cen[ok]
  }
  placed <- !sf::st_is_empty(geom)
  stores_sf <- sf::st_sf(cafe_id = cafes$cafe_id, geometry = geom)

  # county of each point; nearest county within 2 km when the generalized outline misses a shore point
  hit <- sf::st_intersects(stores_sf, cty)
  idx <- vapply(hit, function(h) if (length(h)) h[1] else NA_integer_, integer(1))
  miss <- which(placed & is.na(idx))
  if (length(miss)) {
    near <- sf::st_nearest_feature(stores_sf[miss, ], cty)
    dist <- as.numeric(sf::st_distance(stores_sf[miss, ], cty[near, ], by_element = TRUE))
    idx[miss] <- ifelse(dist < 2000, near, NA_integer_)
  }
  county_fips <- dplyr::coalesce(cty$GEOID[idx], county_fips)
  store_cbsa <- tibble::tibble(cafe_id = cafes$cafe_id, county_fips = county_fips, placed = placed) |>
    dplyr::left_join(dplyr::distinct(metro, geoid, cbsa_code), by = c(county_fips = "geoid"))

  # distance from every placed store to every metro polygon (0 inside)
  dmat <- matrix(NA_real_, nrow(poly), nrow(cafes), dimnames = list(poly$cbsa_code, cafes$cafe_id))
  dmat[, placed] <- t(sf::st_distance(stores_sf[placed, ], poly))
  list(cbsa = sf::st_drop_geometry(poly), store_cbsa = store_cbsa, dist = dmat)
}

# store table used by every panel: window dates, tracked flag, chain label, CBSA
model_stores <- function(cafes, geo) {
  s <- cafes |>
    dplyr::left_join(geo$store_cbsa[c("cafe_id", "cbsa_code", "placed")], by = "cafe_id") |>
    dplyr::mutate(
      lo = as.Date(date_lower), hi = as.Date(date_upper),
      is_cafe = venue_type == "cafe",
      tracked = is_cafe & (!is.na(chain) | grepl("^Delah", name)),
      chain_label = dplyr::case_when(!is.na(chain) ~ chain, grepl("^Delah", name) ~ "Delah", TRUE ~ NA_character_),
      existing = is_cafe & status %in% c("open", "closed") & placed,
      coming_soon = is_cafe & status == "coming_soon")
  s[, c("cafe_id", "name", "chain", "group_type", "venue_type", "status", "chain_label", "tracked",
        "existing", "coming_soon", "placed", "cbsa_code", "lo", "hi")]
}
