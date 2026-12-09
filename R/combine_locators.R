# locator columns
locator_cols <- c("cafe_id", "name", "chain", "address", "city", "state", "zip",
                  "lat", "lon", "hours", "hours_raw", "status", "location_source",
                  "source_url", "fetched_at")

# read and stack chain files
combine_locators <- function(paths, coord_file = NULL, override_file = NULL) {
  stores <- purrr::map_dfr(paths, function(p) {
    readr::read_csv(p, col_types = readr::cols(.default = "c"))
  })
  missing <- setdiff(locator_cols, names(stores))
  if (length(missing)) stop("locator files missing columns: ", paste(missing, collapse = ", "))
  stores <- stores |>
    dplyr::select(dplyr::all_of(locator_cols)) |>
    dplyr::mutate(lat = as.numeric(lat), lon = as.numeric(lon),
                  fetched_at = lubridate::ymd_hms(fetched_at, tz = "UTC"))
  if (!is.null(coord_file)) stores <- apply_coord_fixes(stores, coord_file)
  if (!is.null(override_file)) stores <- apply_store_overrides(stores, override_file)
  dplyr::arrange(stores, chain, state, city, name)
}

# hand-checked field values (status, name, address, city, zip) replace the scraped ones
override_fields <- c("status", "name", "address", "city", "zip")
apply_store_overrides <- function(stores, override_file) {
  ov <- readr::read_csv(override_file, col_types = readr::cols(.default = "c"))
  bad <- setdiff(ov$field, override_fields)
  if (length(bad)) stop("store override fields not allowed: ", paste(bad, collapse = ", "))
  for (k in seq_len(nrow(ov))) {
    i <- match(ov$cafe_id[k], stores$cafe_id)
    if (!is.na(i)) stores[[ov$field[k]]][i] <- ov$value[k]
  }
  stores
}

# hand-entered coordinates fill gaps only
apply_coord_fixes <- function(stores, coord_file) {
  fix <- readr::read_csv(coord_file, col_types = readr::cols(.default = "c")) |>
    dplyr::transmute(cafe_id, fix_lat = as.numeric(lat), fix_lon = as.numeric(lon)) |>
    dplyr::filter(!is.na(fix_lat), !is.na(fix_lon))
  stores |>
    dplyr::left_join(fix, by = "cafe_id") |>
    dplyr::mutate(lat = dplyr::coalesce(lat, fix_lat), lon = dplyr::coalesce(lon, fix_lon)) |>
    dplyr::select(-fix_lat, -fix_lon)
}

# write csv
write_locator_csv <- function(stores, path) {
  readr::write_csv(stores, path, na = "")
  path
}

# write geopackage for qgis
write_locator_gpkg <- function(stores, path) {
  pts <- stores |>
    dplyr::filter(!is.na(lat), !is.na(lon)) |>
    sf::st_as_sf(coords = c("lon", "lat"), crs = 4326, remove = FALSE)
  if (file.exists(path)) file.remove(path)
  sf::st_write(pts, path, layer = "locator_stores", quiet = TRUE)
  path
}
