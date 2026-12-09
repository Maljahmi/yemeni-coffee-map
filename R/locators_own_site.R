# stores confirmed on a cafe's own website, hand-copied into data/manual/own_site_stores.csv
scrape_own_site <- function(manual = here::here("data", "manual", "own_site_stores.csv"),
                            out = here::here("data", "clean", "locators", "own_site.csv")) {
  rows <- readr::read_csv(manual, col_types = readr::cols(.default = "c"))
  full <- paste0(rows$address, ", ", rows$city, ", ", rows$state, " ", rows$zip)
  geo <- geocode_addresses(full)
  res <- rows |>
    dplyr::mutate(
      chain = NA_character_,
      lat = geo$lat, lon = geo$lon,
      hours = hours,
      location_source = "own_website",
      # UTC time the hand-copied row was geocoded; the page view itself is logged by date in location_checks.csv
      fetched_at = as.POSIXct(processed_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    ) |>
    dplyr::select(cafe_id, name, chain, address, city, state, zip, lat, lon, hours,
                  hours_raw, status, location_source, source_url, fetched_at)
  readr::write_csv(res, out, na = "")
  res
}
