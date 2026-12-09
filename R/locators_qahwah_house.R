# Qahwah House store locator (JSON-LD blocks + visible cards in the page HTML)
qh_url <- "https://qahwahhouse.com/locations"

# distance in km
qh_haversine <- function(lat1, lon1, lat2, lon2) {
  r <- pi / 180
  a <- sin((lat2 - lat1) * r / 2)^2 +
    cos(lat1 * r) * cos(lat2 * r) * sin((lon2 - lon1) * r / 2)^2
  12742 * asin(sqrt(a))
}

# split address into street, city, state, zip
qh_split_address <- function(x) {
  x <- trimws(sub(",?\\s*USA$", "", x))
  m <- regmatches(x, regexec("^(.*?),?\\s+([A-Z]{2})(?:\\s+(\\d{5}))?$", x))[[1]]
  if (!length(m)) return(list(street = x, city = NA_character_, state = NA_character_, zip = NA_character_))
  rest <- m[2]
  has_comma <- grepl(",", rest)
  list(street = if (has_comma) sub(",[^,]*$", "", rest) else rest,
       city = if (has_comma) trimws(sub("^.*,", "", rest)) else NA_character_,
       state = m[3], zip = if (nzchar(m[4])) m[4] else NA_character_)
}

# census match -> city, state, zip
qh_split_matched <- function(x) {
  p <- strsplit(x, ",\\s*")[[1]]
  n <- length(p)
  if (is.na(x) || n < 4) return(list(city = NA_character_, state = NA_character_, zip = NA_character_))
  list(city = tools::toTitleCase(tolower(p[n - 2])), state = p[n - 1], zip = p[n])
}

scrape_qahwah_house <- function(write = TRUE, max_km = 5) {
  hit <- fetch_cached(qh_url, "locators/qahwah_house")
  doc <- xml2::read_html(hit$path, encoding = "UTF-8")

  # JSON-LD stores
  ld <- xml2::xml_text(xml2::xml_find_all(doc, "//script[@type='application/ld+json']"))
  ld <- lapply(ld, jsonlite::fromJSON, simplifyVector = FALSE)
  ld <- Filter(function(j) identical(j[["@type"]], "CafeOrCoffeeShop"), ld)

  # visible cards: name, address, hours text, phone
  h4 <- xml2::xml_find_all(doc, "//main//h4[contains(., 'Qahwah House')]")
  cards <- tibble::tibble(
    name = trimws(xml2::xml_text(h4)),
    spans = lapply(h4, function(n) trimws(xml2::xml_text(xml2::xml_find_all(n, "../div/span"))))
  )
  card_hours <- function(nm) {
    s <- cards$spans[cards$name == nm][[1]]
    h <- if (length(s) >= 3) s[2] else NA_character_
    if (is.na(h) || !grepl("[ap]m", h, ignore.case = TRUE)) NA_character_ else h
  }

  raw <- tibble::tibble(
    name = vapply(ld, function(j) j$name, ""),
    id_url = vapply(ld, function(j) j[["@id"]], ""),
    address_raw = vapply(ld, function(j) j$address$streetAddress, ""),
    page_lat = vapply(ld, function(j) as.numeric(j$geo$latitude), 0),
    page_lon = vapply(ld, function(j) as.numeric(j$geo$longitude), 0),
    hours_raw = vapply(name, card_hours, "")
  )
  raw$slug <- sub("#", "-", sub(".*/locations/", "", raw$id_url))

  # geocode every address, compare with page coordinates
  geo <- geocode_addresses(raw$address_raw, fallback = FALSE)
  d_km <- qh_haversine(raw$page_lat, raw$page_lon, geo$lat, geo$lon)
  use_geo <- !is.na(d_km) & d_km > max_km
  bad <- raw$name[use_geo]
  if (length(bad)) message("Qahwah House: page coordinates > ", max_km, " km from Census match, using Census: ",
                           paste(bad, collapse = "; "))
  no_geo <- raw$name[is.na(geo$lat)]
  if (length(no_geo)) message("Qahwah House: Census geocode failed (page coordinates kept): ",
                              paste(no_geo, collapse = "; "))

  parts <- lapply(raw$address_raw, qh_split_address)
  mt <- lapply(geo$matched_address, qh_split_matched)
  pick <- function(f) mapply(function(p, m) if (!is.na(p[[f]])) p[[f]] else m[[f]], parts, mt)

  # Astoria listing has no city or state; the store name says "Astoria Queens"
  astoria <- grepl("Astoria Queens", raw$name, fixed = TRUE)
  city <- pick("city"); state <- pick("state")
  city[astoria & is.na(city)] <- "Astoria"
  state[astoria & is.na(state)] <- "NY"

  out <- tibble::tibble(
    cafe_id = paste0("qahwah_house_", raw$slug),
    name = raw$name,
    chain = "Qahwah House",
    address = vapply(parts, function(p) p$street, ""),
    city = city, state = state, zip = pick("zip"),
    lat = ifelse(use_geo, geo$lat, raw$page_lat),
    lon = ifelse(use_geo, geo$lon, raw$page_lon),
    hours = NA_character_,
    hours_raw = raw$hours_raw,
    status = "open",
    location_source = "store_locator",
    source_url = qh_url,
    fetched_at = hit$fetched_at
  )
  if (write) {
    dir.create(here::here("data", "clean", "locators"), recursive = TRUE, showWarnings = FALSE)
    readr::write_csv(out, here::here("data", "clean", "locators", "qahwah_house.csv"))
  }
  out
}
