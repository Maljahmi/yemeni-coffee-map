# arwa locator scraper
scrape_arwa <- function(url = "https://arwacoffee.com/locations/") {
  hit <- fetch_cached(url, "locators/arwa")
  doc <- rvest::read_html(hit$path)
  secs <- rvest::html_elements(doc, "section.location-section")
  rows <- purrr::map_dfr(secs, function(s) {
    ps <- rvest::html_text2(rvest::html_elements(s, ".info-address p"))
    ps <- ps[!grepl("protected", ps)]
    tibble::tibble(
      store_slug = rvest::html_attr(s, "id"),
      name = rvest::html_text2(rvest::html_element(s, "h2")),
      address = trimws(ps[1]),
      status = "open"
    )
  })
  arwa_finish(rows, hit, url)
}

# state names to codes
arwa_state_abbr <- function(x) {
  nm <- c(Texas = "TX", Illinois = "IL", California = "CA", Florida = "FL", Georgia = "GA",
          Connecticut = "CT", Massachusetts = "MA")
  ifelse(x %in% names(nm), nm[x], x)
}

# state and zip from address tail
arwa_parse_tail <- function(addr) {
  m <- stringr::str_match(addr, "([A-Za-z]{2,}) ([0-9]{5})(?:-[0-9]{4})?$")
  tibble::tibble(state = unname(arwa_state_abbr(m[, 2])), zip = m[, 3])
}

# geocode and assemble schema columns
arwa_finish <- function(rows, hit, url) {
  tail_df <- arwa_parse_tail(rows$address)
  geo <- geocode_addresses(rows$address)
  city_geo <- stringr::str_to_title(
    stringr::str_match(geo$matched_address, ",[[:space:]]*([^,]+),[[:space:]]*[A-Z]{2},")[, 2])
  city_cm <- stringr::str_match(
    rows$address, ",[[:space:]]*([A-Za-z .]+),[[:space:]]*[A-Za-z]{2,}[[:space:]]+[0-9]{5}")[, 2]
  dplyr::bind_cols(rows, tail_df) |>
    dplyr::mutate(
      cafe_id = paste0("arwa_", store_slug), chain = "Arwa",
      city = dplyr::coalesce(city_geo, city_cm),
      lat = geo$lat, lon = geo$lon,
      hours = NA_character_, hours_raw = NA_character_,
      location_source = "store_locator", source_url = url,
      fetched_at = hit$fetched_at
    ) |>
    dplyr::select(cafe_id, name, chain, address, city, state, zip, lat, lon, hours,
                  hours_raw, status, location_source, source_url, fetched_at)
}
