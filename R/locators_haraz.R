# Haraz store locator (state index page -> one page per state, store cards in the HTML)
haraz_index_url <- "https://harazcoffeehouse.com/pages/locations-and-hours"

# state pages linked from the index
haraz_state_urls <- function(index_path) {
  h <- paste(readLines(index_path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  unique(regmatches(h, gregexpr("https://harazcoffeehouse\\.com/pages/[a-z-]+-locations", h))[[1]])
}

# stores on one state page
haraz_parse_state <- function(url, hit) {
  doc <- xml2::read_html(hit$path, encoding = "UTF-8")
  li <- xml2::xml_find_all(doc, "//main//ul[@role='list']/li[.//h3]")
  state_name <- tools::toTitleCase(gsub("-", " ", sub(".*/pages/(.*)-locations$", "\\1", url)))
  tibble::tibble(
    name = trimws(xml2::xml_text(xml2::xml_find_first(li, ".//h3"))),
    address_raw = trimws(xml2::xml_text(xml2::xml_find_first(li, ".//p"))),
    state_page = state.abb[match(state_name, state.name)],
    source_url = url, fetched_at = hit$fetched_at
  )
}

# split "street, city, ST zip"
haraz_split_address <- function(x) {
  m <- regmatches(x, regexec("^(.*),\\s*([^,]+?),?\\s+([A-Z]{2})\\s+(\\d{5})$", x))[[1]]
  if (!length(m)) return(list(street = x, city = NA_character_, state = NA_character_, zip = NA_character_))
  list(street = m[2], city = m[3], state = m[4], zip = m[5])
}

# census match -> city, state, zip
haraz_split_matched <- function(x) {
  p <- strsplit(x, ",\\s*")[[1]]
  n <- length(p)
  if (is.na(x) || n < 4) return(list(city = NA_character_, state = NA_character_, zip = NA_character_))
  list(city = tools::toTitleCase(tolower(p[n - 2])), state = p[n - 1], zip = p[n])
}

scrape_haraz <- function(write = TRUE) {
  idx <- fetch_cached(haraz_index_url, "locators/haraz")
  urls <- haraz_state_urls(idx$path)
  raw <- purrr::map_dfr(urls, function(u) haraz_parse_state(u, fetch_cached(u, "locators/haraz")))

  # geocode; a state is appended only when the source address has none
  has_state <- grepl("\\b[A-Z]{2}\\b\\s*(\\d{5})?$", raw$address_raw)
  query <- ifelse(has_state, raw$address_raw, paste0(raw$address_raw, ", ", raw$state_page))
  geo <- geocode_addresses(query)

  # retry failures without unit numbers
  retry <- which(is.na(geo$lat))
  if (length(retry)) {
    q2 <- trimws(gsub("\\s+", " ", gsub("(#|\\b(Ste|Suite|Suit)\\b\\.?)\\s*[A-Za-z0-9-]+", "", query[retry], ignore.case = TRUE)))
    q2 <- gsub("\\s+,", ",", q2)
    g2 <- geocode_addresses(q2)
    geo[retry, ] <- g2
  }
  fail <- raw$name[is.na(geo$lat)]
  if (length(fail)) message("Haraz: Census geocode failed: ",
                            paste0(raw$name[is.na(geo$lat)], " (", raw$address_raw[is.na(geo$lat)], ")", collapse = "; "))

  parts <- lapply(raw$address_raw, haraz_split_address)
  mt <- lapply(geo$matched_address, haraz_split_matched)
  pick <- function(f) mapply(function(p, m) if (!is.na(p[[f]])) p[[f]] else m[[f]], parts, mt)
  state <- pick("state")
  state <- ifelse(is.na(state), raw$state_page, state)

  slug <- gsub("(^-|-$)", "", gsub("[^a-z0-9]+", "-", tolower(raw$name)))
  out <- tibble::tibble(
    cafe_id = paste0("haraz_", tolower(state), "_", slug),
    name = paste("Haraz Coffee House", raw$name),
    chain = "Haraz",
    address = vapply(parts, function(p) p$street, ""),
    city = pick("city"), state = state, zip = pick("zip"),
    lat = geo$lat, lon = geo$lon,
    hours = NA_character_, hours_raw = NA_character_,
    status = "open",
    location_source = "store_locator",
    source_url = raw$source_url,
    fetched_at = raw$fetched_at
  )
  if (write) {
    dir.create(here::here("data", "clean", "locators"), recursive = TRUE, showWarnings = FALSE)
    readr::write_csv(out, here::here("data", "clean", "locators", "haraz.csv"))
  }
  out
}
