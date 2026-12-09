# venue type, ownership basis, group type and verification flags

coffee_name_pattern <- "caf[eé]|coffee|qahwa|qahwah|qishr|mokha|moka|\\btea\\b"
food_name_pattern <- "restaurant|kitchen|mandi|grill|bbq|burger|kebab"
coffee_cuisine_pattern <- "coffee|tea|cafe|bakery|pastry|dessert"

# source category: chain, own-site and capture listings are cafes; OpenStreetMap rows follow their own tags
venue_category <- function(stores, tags) {
  t <- tags[match(stores$cafe_id, tags$cafe_id), ]
  amenity <- t$amenity
  cuisine <- tolower(dplyr::coalesce(t$cuisine, ""))
  osm <- stores$location_source == "osm" & is.na(stores$chain)
  dplyr::case_when(
    !osm ~ "cafe",
    !is.na(amenity) & amenity == "cafe" ~ "cafe",
    !is.na(amenity) & amenity == "restaurant" ~ "restaurant",
    grepl(coffee_cuisine_pattern, cuisine) ~ "cafe",
    TRUE ~ "restaurant")
}

# one rule for every row: the source category decides, and a conflict with the name is unclear
label_venue_type <- function(stores, tags, overrides = NULL) {
  cat <- venue_category(stores, tags)
  nm <- tolower(dplyr::coalesce(stores$name, ""))
  out <- dplyr::case_when(
    cat == "cafe" & grepl(food_name_pattern, nm) & !grepl(coffee_name_pattern, nm) ~ "unclear",
    cat == "cafe" ~ "cafe",
    cat == "restaurant" & grepl(coffee_name_pattern, nm) ~ "unclear",
    TRUE ~ "restaurant")
  if (!is.null(overrides) && nrow(overrides)) {
    i <- match(stores$cafe_id, overrides$cafe_id)
    out <- ifelse(is.na(i), out, overrides$venue_type[i])
  }
  out
}

# small multi-site groups named in the review; every other row without a chain is independent
small_group_pattern <- "^delah|sana.?a|^heyma"
label_group_type <- function(stores) {
  dplyr::case_when(
    !is.na(stores$chain) ~ "chain",
    grepl(small_group_pattern, tolower(dplyr::coalesce(stores$name, ""))) ~ "small_multi_site_group",
    TRUE ~ "independent")
}

# evidence table keyed by chain name, or "Delah Coffee" for that group
label_ownership <- function(stores, tags, evidence) {
  key <- dplyr::case_when(
    !is.na(stores$chain) ~ stores$chain,
    grepl("^delah", tolower(dplyr::coalesce(stores$name, ""))) ~ "Delah Coffee",
    # a single venue documented in the evidence table by its cafe_id
    stores$cafe_id %in% evidence$group ~ stores$cafe_id,
    TRUE ~ NA_character_)
  hit <- evidence$ownership_basis[match(key, evidence$group)]
  t <- tags[match(stores$cafe_id, tags$cafe_id), ]
  osm_basis <- dplyr::case_when(
    dplyr::coalesce(t$yem_cuisine, FALSE) ~ "osm_cuisine_tag",
    dplyr::coalesce(t$yem_name, FALSE) ~ "name_signal",
    TRUE ~ "not_documented")
  dplyr::coalesce(hit, osm_basis)
}

# flags: needs_verification and its reason
label_verification <- function(stores, flags) {
  i <- match(stores$cafe_id, flags$cafe_id)
  tibble::tibble(needs_verification = !is.na(i),
                 verification_reason = flags$verification_reason[i])
}

# tag columns of every classified OpenStreetMap hit, keyed by cafe_id
osm_tag_table <- function(b) {
  b$classified |>
    dplyr::transmute(cafe_id = paste0("osm_", osm_type, "_", osm_id), amenity, cuisine, yem_cuisine, yem_name)
}

# the flagged restaurant layer, kept outside the cafe file
label_restaurant_layer <- function(rest, tags, evidence) {
  rest$venue_type <- label_venue_type(rest, tags)
  rest$ownership_basis <- label_ownership(rest, tags, evidence)
  rest$last_confirmed <- as.Date(rest$fetched_at)
  rest
}
