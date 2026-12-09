# MOKAFE store locator (bold address lines in one Shopify rich-text block)
mokafe_url <- "https://mymokafe.com/pages/locations"

# split "street, city, ST zip"
mokafe_split_address <- function(x) {
  m <- regmatches(x, regexec("^(.*),\\s*([^,]+?),?\\s+([A-Z]{2})\\s+(\\d{5})$", x))[[1]]
  if (!length(m)) return(list(street = x, city = NA_character_, state = NA_character_, zip = NA_character_))
  list(street = m[2], city = sub(" Township$", "", m[3]), state = m[4], zip = m[5])
}

scrape_mokafe <- function(write = TRUE) {
  hit <- fetch_cached(mokafe_url, "locators/mokafe")
  doc <- xml2::read_html(hit$path, encoding = "UTF-8")
  lines <- trimws(xml2::xml_text(xml2::xml_find_all(doc, "//div[contains(@class,'rich-text__text')]//p/strong")))
  lines <- lines[grepl("^MOKAF", lines)]

  # label before first ": " (or before " • " when the label has no colon)
  has_colon <- grepl(": ", lines, fixed = TRUE)
  name <- ifelse(has_colon, sub(": .*$", "", lines), sub("\\s+•.*$", "", lines))
  address_raw <- ifelse(has_colon, sub("^[^:]*: ", "", lines), sub("^[^•]*•\\s*", "", lines))

  parts <- lapply(address_raw, mokafe_split_address)

  # geocode "street, city, ST zip" (drops "Township" from the city)
  query <- vapply(parts, function(p) sprintf("%s, %s, %s %s", p$street, p$city, p$state, p$zip), "")
  geo <- geocode_addresses(query)
  if (anyNA(geo$lat)) message("MOKAFE: Census geocode failed: ",
                              paste0(name[is.na(geo$lat)], " (", address_raw[is.na(geo$lat)], ")", collapse = "; "))
  street <- vapply(parts, function(p) p$street, "")
  state <- vapply(parts, function(p) p$state, "")
  zip <- vapply(parts, function(p) p$zip, "")

  # store slug from street number, street and state
  slug <- gsub("(^-|-$)", "", gsub("[^a-z0-9]+", "-", tolower(paste(street, state))))
  out <- tibble::tibble(
    cafe_id = paste0("mokafe_", slug),
    name = name,
    chain = "MOKAFÉ",
    address = street,
    city = vapply(parts, function(p) p$city, ""),
    state = state, zip = zip,
    lat = geo$lat, lon = geo$lon,
    hours = NA_character_, hours_raw = NA_character_,
    status = "open",
    location_source = "store_locator",
    source_url = mokafe_url,
    fetched_at = hit$fetched_at
  )
  if (write) {
    dir.create(here::here("data", "clean", "locators"), recursive = TRUE, showWarnings = FALSE)
    readr::write_csv(out, here::here("data", "clean", "locators", "mokafe.csv"))
  }
  out
}
