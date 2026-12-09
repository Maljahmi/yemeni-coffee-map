# read the cafe dataset with typed columns
yemeni_cafes <- function(path = here::here("data", "clean", "yemeni_cafes.csv")) {
  readr::read_csv(
    path,
    col_types = readr::cols(
      cafe_id = readr::col_character(),
      name = readr::col_character(),
      chain = readr::col_character(),
      group_type = readr::col_character(),
      venue_type = readr::col_character(),
      ownership_basis = readr::col_character(),
      address = readr::col_character(),
      city = readr::col_character(),
      state = readr::col_character(),
      zip = readr::col_character(),
      lat = readr::col_double(),
      lon = readr::col_double(),
      hours = readr::col_character(),
      hours_raw = readr::col_character(),
      status = readr::col_character(),
      location_source = readr::col_character(),
      source_url = readr::col_character(),
      fetched_at = readr::col_datetime(format = "%Y-%m-%dT%H:%M:%SZ"),
      last_confirmed = readr::col_date(),
      opening_date = readr::col_date(),
      date_lower = readr::col_date(),
      date_upper = readr::col_date(),
      date_source = readr::col_character(),
      date_confidence = readr::col_character(),
      date_notes = readr::col_character(),
      needs_verification = readr::col_logical(),
      verification_reason = readr::col_character()
    )
  )
}
