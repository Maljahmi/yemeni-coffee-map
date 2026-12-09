# 2023 cbsa delineation, tract-to-puma relationship files, tract populations, ct crosswalk
geo_urls <- list(
  delineation = "https://www2.census.gov/programs-surveys/metro-micro/geographies/reference-files/2023/delineation-files/list1_2023.xlsx",
  tract_puma10 = "https://www2.census.gov/geo/docs/maps-data/data/rel/2010_Census_Tract_to_2010_PUMA.txt",
  tract_puma20 = "https://www2.census.gov/geo/docs/maps-data/data/rel2020/2020_Census_Tract_to_2020_PUMA.txt",
  ct_towns = "https://www2.census.gov/geo/docs/reference/ct_change/ct_cou_to_cousub_crosswalk.txt"
)

geo_path <- function(key, offline = FALSE) {
  u <- geo_urls[[key]]
  fetch_cached(u, subdir = "census/geo", ext = tools::file_ext(u), max_age_days = 3650,
               timeout_s = 300, offline = offline)$path
}

# states plus dc (puerto rico is outside the u.s. cafe universe)
state_fips <- sprintf("%02d", c(1, 2, 4:6, 8:13, 15:42, 44:51, 53:56))

# tract populations: acs 2019 5-year uses 2010 tracts, acs 2021 5-year uses 2020 tracts (old ct counties)
tract_pop <- function(tract_year, offline = FALSE) {
  acs_year <- c(`2010` = 2019, `2020` = 2021)[[as.character(tract_year)]]
  purrr::map(state_fips, function(st) {
    u <- sprintf("https://api.census.gov/data/%d/acs/acs5?get=B01003_001E&for=tract:*&in=state:%s&in=county:*",
                 acs_year, st)
    m <- census_get(u, subdir = "census/tract_pop", offline = offline)
    tibble::tibble(state = m[, "state"], county = m[, "county"], tract = m[, "tract"],
                   pop = acs_clean_num(m[, "B01003_001E"]))
  }) |> dplyr::bind_rows()
}

# ct town populations (acs 2021 5-year, old county geography)
ct_town_pop <- function(offline = FALSE) {
  u <- "https://api.census.gov/data/2021/acs/acs5?get=B01003_001E&for=county%20subdivision:*&in=state:09&in=county:*"
  m <- census_get(u, subdir = "census/tract_pop", offline = offline)
  tibble::tibble(old_county = m[, "county"], cousub = m[, "county subdivision"],
                 pop = acs_clean_num(m[, "B01003_001E"]))
}
