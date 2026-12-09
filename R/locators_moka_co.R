# moka and co locator scraper
scrape_moka_co <- function(url = "https://mokanco.com/locations/") {
  hit <- fetch_cached(url, "locators/moka_co")
  doc <- rvest::read_html(hit$path)
  posts <- rvest::html_elements(doc, "li.wp-block-post")
  rows <- purrr::map_dfr(posts, function(p) {
    a <- rvest::html_element(p, "h6 a")
    cls <- rvest::html_attr(p, "class")
    exc <- rvest::html_text2(rvest::html_element(p, ".wp-block-post-excerpt__excerpt"))
    tibble::tibble(
      post_id = stringr::str_extract(cls, "post-[0-9]+"),
      store_slug = basename(sub("/$", "", rvest::html_attr(a, "href"))),
      name = rvest::html_text2(a),
      address = trimws(gsub("[[:space:]]+", " ", exc)),
      status = if (grepl("tag-coming-soon", cls)) "coming_soon" else "open"
    )
  })
  rows <- dplyr::distinct(rows, post_id, .keep_all = TRUE)
  moka_finish(rows, hit, url)
}

# state and zip from address tail
moka_parse_tail <- function(addr) {
  m <- stringr::str_match(addr, "([A-Za-z]{2,}),? ([0-9]{5})(?:-[0-9]{4})?$")
  tibble::tibble(state = ifelse(m[, 2] == "Texas", "TX", m[, 2]), zip = m[, 3])
}

# geocode and assemble schema columns
moka_finish <- function(rows, hit, url) {
  rows$address <- sub(",? United States$", "", trimws(rows$address))
  tail_df <- moka_parse_tail(rows$address)
  geo <- geocode_addresses(rows$address)
  city <- stringr::str_to_title(
    stringr::str_match(geo$matched_address, ",[[:space:]]*([^,]+),[[:space:]]*[A-Z]{2},")[, 2])
  city_cm <- trimws(sub(".*,", "", sub(",? [A-Za-z]{2,},? [0-9]{5}(-[0-9]{4})?$", "", rows$address)))
  city_cm[grepl("[0-9]", city_cm)] <- NA_character_
  city <- dplyr::coalesce(city, city_cm)
  rows$post_id <- NULL
  dplyr::bind_cols(rows, tail_df) |>
    dplyr::mutate(
      cafe_id = paste0("moka_co_", store_slug), chain = "Moka & Co",
      city = city, lat = geo$lat, lon = geo$lon,
      hours = NA_character_, hours_raw = NA_character_,
      location_source = "store_locator", source_url = url,
      fetched_at = hit$fetched_at
    ) |>
    dplyr::select(cafe_id, name, chain, address, city, state, zip, lat, lon, hours,
                  hours_raw, status, location_source, source_url, fetched_at)
}
