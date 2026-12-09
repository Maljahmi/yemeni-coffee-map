# venues the recall audit found in approved local sources, hand-copied into data/manual/audit_added_stores.csv
scrape_audit_added <- function(manual = here::here("data", "manual", "audit_added_stores.csv"),
                               out = here::here("data", "clean", "locators", "audit_added.csv")) {
  rows <- readr::read_csv(manual, col_types = readr::cols(.default = "c"))
  full <- paste0(rows$address, ", ", rows$city, ", ", rows$state, ifelse(is.na(rows$zip), "", paste0(" ", rows$zip)))
  geo <- geocode_addresses(full)
  # ZIP from the geocoder's matched address when the story gives none
  ma <- geo$matched_address
  geo_zip <- ifelse(grepl("[0-9]{5}$", ma), substr(ma, nchar(ma) - 4, nchar(ma)), NA_character_)
  res <- rows |>
    dplyr::mutate(
      chain = NA_character_, zip = dplyr::coalesce(zip, geo_zip),
      lat = geo$lat, lon = geo$lon, hours = NA_character_, hours_raw = NA_character_,
      location_source = "news_story",
      fetched_at = as.POSIXct(processed_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) |>
    dplyr::select(cafe_id, name, chain, address, city, state, zip, lat, lon, hours,
                  hours_raw, status, location_source, source_url, fetched_at)
  readr::write_csv(res, out, na = "")
  res
}
