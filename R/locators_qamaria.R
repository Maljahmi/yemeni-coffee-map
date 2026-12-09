# qamaria, hand-copied from qamariacoffee.com/cafes
scrape_qamaria <- function(manual = here::here("data", "manual", "qamaria.csv"),
                           url = "https://www.qamariacoffee.com/cafes") {
  rows <- readr::read_csv(manual, col_types = readr::cols(.default = "c")) |>
    dplyr::mutate(zip = stringr::str_pad(zip, 5, pad = "0"))
  if (!nrow(rows)) {
    message("Qamaria: manual sheet is empty, skipped")
    return(invisible(NULL))
  }
  full <- paste0(rows$address, ", ", rows$city, ", ", rows$state, " ", rows$zip)
  geo <- geocode_addresses(full)
  out <- rows |>
    dplyr::mutate(
      cafe_id = paste0("qamaria_", gsub("[^a-z0-9]+", "-", tolower(paste(city, state)))),
      chain = "Qamaria",
      lat = geo$lat, lon = geo$lon,
      hours = NA_character_,
      status = dplyr::coalesce(status, "open"),
      location_source = "store_locator_manual",
      source_url = url,
      fetched_at = as.POSIXct(file.mtime(manual), tz = "UTC")
    ) |>
    dplyr::select(cafe_id, name, chain, address, city, state, zip, lat, lon, hours,
                  hours_raw, status, location_source, source_url, fetched_at)
  readr::write_csv(out, here::here("data", "clean", "locators", "qamaria.csv"))
  out
}
