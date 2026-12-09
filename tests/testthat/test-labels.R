source(here::here("R", "cafe_labels.R"))

st <- function(id, name, chain = NA_character_, src = "store_locator") {
  tibble::tibble(cafe_id = id, name = name, chain = chain, location_source = src)
}
tg <- function(id, amenity = NA_character_, cuisine = NA_character_, yem_cuisine = FALSE, yem_name = FALSE) {
  tibble::tibble(cafe_id = id, amenity = amenity, cuisine = cuisine, yem_cuisine = yem_cuisine, yem_name = yem_name)
}

test_that("chain, own-site and capture listings are cafes", {
  s <- dplyr::bind_rows(st("a", "Haraz One", "Haraz"), st("b", "Delah Coffee", src = "own_website"),
                        st("c", "Old store", "Arwa", "wayback_capture"))
  expect_equal(label_venue_type(s, tg(character())), rep("cafe", 3))
})

test_that("OpenStreetMap rows follow amenity, then cuisine, and a coffee name on a restaurant is unclear", {
  s <- dplyr::bind_rows(st("a", "Sana'a Cafe", src = "osm"), st("b", "Yemeni Kitchen", src = "osm"),
                        st("c", "Mokha Cafe", src = "osm"), st("d", "Al Bunn", src = "osm"))
  t <- dplyr::bind_rows(tg("a", "cafe"), tg("b", "restaurant"), tg("c", "restaurant"), tg("d", NA, "coffee_shop"))
  expect_equal(label_venue_type(s, t), c("cafe", "restaurant", "unclear", "cafe"))
})

test_that("a venue override replaces the rule", {
  s <- st("a", "Austin, TX", "Arwa")
  o <- tibble::tibble(cafe_id = "a", venue_type = "unclear")
  expect_equal(label_venue_type(s, tg(character()), o), "unclear")
})

test_that("small multi-site groups are named, chains win, the rest are independent", {
  s <- dplyr::bind_rows(st("a", "Delah Coffee Paterson"), st("b", "Sana'a Cafe Oakland"), st("c", "Heyma Cafe"),
                        st("d", "Haraz One", "Haraz"), st("e", "Corner Cafe"))
  expect_equal(label_group_type(s), c(rep("small_multi_site_group", 3), "chain", "independent"))
})

test_that("ownership basis uses the chain table, then OpenStreetMap tags", {
  ev <- tibble::tibble(group = "Haraz", ownership_basis = "not_documented")
  s <- dplyr::bind_rows(st("a", "Haraz One", "Haraz"), st("b", "X", src = "osm"), st("c", "Y", src = "osm"), st("d", "Z", src = "osm"))
  t <- dplyr::bind_rows(tg("b", yem_cuisine = TRUE), tg("c", yem_name = TRUE), tg("d"))
  expect_equal(label_ownership(s, t, ev), c("not_documented", "osm_cuisine_tag", "name_signal", "not_documented"))
})

test_that("verification flags carry their reasons", {
  s <- st("a", "A"); s <- dplyr::bind_rows(s, st("b", "B"))
  f <- tibble::tibble(cafe_id = "b", verification_reason = "no Yemeni link")
  v <- label_verification(s, f)
  expect_equal(v$needs_verification, c(FALSE, TRUE))
  expect_equal(v$verification_reason, c(NA, "no Yemeni link"))
})
