# delineation: county to cbsa (2023 vintage, 50 states plus dc)
read_delineation <- function(path) {
  readxl::read_excel(path, skip = 2) |>
    dplyr::filter(!is.na(`FIPS County Code`)) |>
    dplyr::transmute(
      cbsa_code = `CBSA Code`, cbsa_title = `CBSA Title`,
      cbsa_type = ifelse(grepl("^Metro", `Metropolitan/Micropolitan Statistical Area`), "metro", "micro"),
      geoid = paste0(`FIPS State Code`, `FIPS County Code`)
    ) |>
    dplyr::filter(substr(geoid, 1, 2) != "72")
}

# fips changes since 2012 that matter for the 2023 delineation
county_recode <- c("51515" = "51019", "02270" = "02158", "46113" = "46102")

# ct: old county to planning region shares from 2021 town populations
ct_allocation <- function(towns_path, town_pop) {
  # footer lines of the crosswalk file produce parse warnings and are dropped below
  tw <- suppressWarnings(readr::read_delim(towns_path, delim = "|", skip = 1, quote = "\"", show_col_types = FALSE,
                          col_names = c("st", "old", "old_name", "new", "new_name", "cousub"),
                          col_select = 1:6, col_types = readr::cols(.default = "c")))
  tw |>
    dplyr::filter(grepl("^[0-9]{3}$", old), grepl("^[0-9]{3}$", new)) |>
    dplyr::left_join(town_pop, by = c("old" = "old_county", "cousub" = "cousub")) |>
    dplyr::group_by(old, new) |>
    dplyr::summarise(pop = sum(pop, na.rm = TRUE), .groups = "drop") |>
    dplyr::group_by(old) |>
    dplyr::mutate(share = pop / sum(pop)) |>
    dplyr::ungroup() |>
    dplyr::transmute(old_geoid = paste0("09", old), new_geoid = paste0("09", new), share)
}

# sum estimates, combine margins by root sum of squares
acs_sum_cols <- c("pop_total", "arab_total", "arab_other", "college_ug", "college_grad")

acs_aggregate_counties <- function(county_all, deli, ct_alloc) {
  d <- county_all |>
    dplyr::mutate(geoid = dplyr::coalesce(unname(county_recode[geoid]), geoid), ct_approx = FALSE)
  old_ct <- d$geoid %in% ct_alloc$old_geoid
  alloc <- d[old_ct, ] |>
    dplyr::inner_join(ct_alloc, by = c("geoid" = "old_geoid"), relationship = "many-to-many") |>
    dplyr::mutate(dplyr::across(dplyr::all_of(acs_sum_cols), ~ .x * share),
                  dplyr::across(dplyr::all_of(paste0(acs_sum_cols, "_moe")), ~ .x * share),
                  geoid = new_geoid, ct_approx = TRUE) |>
    dplyr::select(-share, -new_geoid)
  d <- dplyr::bind_rows(d[!old_ct, ], alloc) |>
    dplyr::mutate(ct_approx = ct_approx | grepl("^09", geoid) & end_year <= 2021)
  out <- d |>
    dplyr::inner_join(deli, by = "geoid") |>
    dplyr::group_by(cbsa_code, cbsa_title, cbsa_type, end_year) |>
    dplyr::summarise(
      dplyr::across(dplyr::all_of(acs_sum_cols), ~ sum(.x, na.rm = TRUE)),
      dplyr::across(dplyr::all_of(paste0(acs_sum_cols, "_moe")), ~ sqrt(sum(.x^2, na.rm = TRUE))),
      ct_approx = any(ct_approx), n_counties = dplyr::n(), .groups = "drop") |>
    dplyr::mutate(college_enrolled = college_ug + college_grad,
                  college_enrolled_moe = sqrt(college_ug_moe^2 + college_grad_moe^2))
  attr(out, "county_coverage") <- d |>
    dplyr::distinct(end_year, geoid) |>
    dplyr::right_join(tidyr::crossing(end_year = unique(d$end_year), geoid = unique(deli$geoid)),
                      by = c("end_year", "geoid"), keep = TRUE) |>
    dplyr::filter(is.na(end_year.x)) |>
    dplyr::transmute(end_year = end_year.y, geoid = geoid.y)
  out
}

# puma to county shares by 2010 or 2020 vintage, population weighted from tract populations
puma_county_shares <- function(rel_path, tpop, vintage, ct_alloc) {
  rel <- readr::read_csv(rel_path, col_types = readr::cols(.default = "c"), show_col_types = FALSE) |>
    dplyr::rename(state = STATEFP, county = COUNTYFP, tract = TRACTCE, puma = PUMA5CE)
  j <- dplyr::left_join(rel, tpop, by = c("state", "county", "tract"))
  attr(j, "unmatched_tracts") <- sum(is.na(j$pop))
  unmatched <- attr(j, "unmatched_tracts")
  j <- j |>
    dplyr::filter(state %in% state_fips) |>
    dplyr::mutate(pop = dplyr::coalesce(pop, 0), geoid = paste0(state, county)) |>
    dplyr::group_by(state, puma, geoid) |>
    dplyr::summarise(pop = sum(pop), n_tract = dplyr::n(), .groups = "drop") |>
    dplyr::group_by(state, puma) |>
    dplyr::mutate(share = if (sum(pop) > 0) pop / sum(pop) else n_tract / sum(n_tract)) |>
    dplyr::ungroup() |>
    dplyr::select(state, puma, geoid, share)
  j <- j |>
    dplyr::left_join(dplyr::rename(ct_alloc, ct_share = share), by = c("geoid" = "old_geoid"),
                     relationship = "many-to-many") |>
    dplyr::mutate(share = ifelse(is.na(new_geoid), share, share * ct_share),
                  geoid = dplyr::coalesce(new_geoid, geoid)) |>
    dplyr::select(state, puma, geoid, share)
  j$vintage <- vintage
  attr(j, "unmatched_tracts") <- unmatched
  j
}

# final cbsa-year table: tables 2012-2024, yemeni pums 2016-2024, 2025 carried forward from 2024
build_acs_cbsa_year <- function(tables, yemeni, pums_all, carry_to = 2025L) {
  y_min <- min(yemeni$end_year)
  wt_by_year <- pums_all |>
    dplyr::group_by(end_year) |>
    dplyr::summarise(mean_w = mean(PWGTP), .groups = "drop")
  out <- tables |>
    dplyr::left_join(yemeni, by = c("cbsa_code", "end_year")) |>
    dplyr::left_join(wt_by_year, by = "end_year") |>
    dplyr::mutate(
      has_pums = end_year >= y_min & end_year %in% wt_by_year$end_year,
      yemeni_est = ifelse(has_pums, dplyr::coalesce(yemeni_est, 0), NA_real_),
      yemeni_n_sample = ifelse(has_pums, dplyr::coalesce(yemeni_n_sample, 0L), NA_integer_),
      yemeni_moe_imputed = has_pums & yemeni_n_sample == 0,
      # rule of three: zero records cannot rule out a count of about three sampled persons
      yemeni_moe = ifelse(yemeni_moe_imputed, 3 * mean_w, yemeni_moe),
      yemeni_low_sample = has_pums & yemeni_n_sample < 10,
      carried_forward = FALSE
    ) |>
    dplyr::select(-has_pums, -mean_w)
  last <- dplyr::filter(out, end_year == max(end_year)) |>
    dplyr::mutate(end_year = end_year + 1L, carried_forward = TRUE)
  out <- dplyr::bind_rows(out, dplyr::filter(last, end_year <= carry_to)) |>
    dplyr::arrange(cbsa_code, end_year)
  out |>
    dplyr::select(cbsa_code, cbsa_title, cbsa_type, end_year, pop_total, pop_total_moe,
                  arab_total, arab_total_moe, arab_other, arab_other_moe,
                  college_enrolled, college_enrolled_moe, yemeni_est, yemeni_moe,
                  yemeni_n_sample, yemeni_share_split_puma, yemeni_low_sample,
                  yemeni_moe_imputed, carried_forward, ct_approx, n_counties)
}

write_acs_csv <- function(x, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  readr::write_csv(x, path, na = "")
  path
}

# all counties in the 2023 delineation that a year's table lacks, after recodes and ct allocation
acs_coverage_gaps <- function(agg) attr(agg, "county_coverage")
