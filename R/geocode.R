# empty result
geocode_miss <- function(address) {
  tibble::tibble(address = address, lat = NA_real_, lon = NA_real_,
                 matched_address = NA_character_, geocoder = NA_character_)
}

# census geocoder, one address
geocode_census <- function(address) {
  url <- paste0(
    "https://geocoding.geo.census.gov/geocoder/locations/onelineaddress?address=",
    utils::URLencode(address, reserved = TRUE),
    "&benchmark=Public_AR_Current&format=json"
  )
  hit <- fetch_cached(url, "geocode", ext = "json", max_age_days = 365, interval_s = 1)
  js <- jsonlite::fromJSON(hit$path, simplifyVector = FALSE)
  m <- js$result$addressMatches
  if (!length(m)) return(geocode_miss(address))
  tibble::tibble(address = address,
                 lat = m[[1]]$coordinates$y,
                 lon = m[[1]]$coordinates$x,
                 matched_address = m[[1]]$matchedAddress,
                 geocoder = "census")
}

# strip suite and unit numbers
strip_unit <- function(address) {
  x <- gsub("(,?\\s*(suite|ste\\.?|unit|bldg|building)\\s*[A-Za-z0-9-]+)", "", address,
            ignore.case = TRUE)
  x <- gsub(",?\\s*#\\s*[A-Za-z0-9-]+", "", x)
  trimws(gsub("\\s+", " ", x))
}

# nominatim fallback, one address
geocode_nominatim <- function(address) {
  q <- strip_unit(address)
  url <- paste0(
    "https://nominatim.openstreetmap.org/search?q=",
    utils::URLencode(q, reserved = TRUE),
    "&format=jsonv2&countrycodes=us&limit=1&addressdetails=1"
  )
  hit <- fetch_cached(url, "geocode", ext = "json", max_age_days = 365, interval_s = 1.1)
  js <- jsonlite::fromJSON(hit$path, simplifyVector = FALSE)
  # address-level matches only
  if (!length(js) || is.null(js[[1]]$address$house_number)) return(geocode_miss(address))
  tibble::tibble(address = address,
                 lat = as.numeric(js[[1]]$lat),
                 lon = as.numeric(js[[1]]$lon),
                 matched_address = js[[1]]$display_name,
                 geocoder = paste0("nominatim:", js[[1]]$addresstype))
}

# many addresses, census first
geocode_addresses <- function(addresses, fallback = TRUE) {
  out <- purrr::map_dfr(addresses, geocode_census)
  miss <- which(is.na(out$lat))
  if (fallback && length(miss)) {
    out[miss, ] <- purrr::map_dfr(addresses[miss], geocode_nominatim)
  }
  out
}
