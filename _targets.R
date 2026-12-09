library(targets)

# packages
tar_option_set(
  packages = c("dplyr", "readr", "stringr", "purrr", "tidyr", "tibble",
               "lubridate", "httr2", "rvest", "jsonlite", "xml2", "sf",
               "fuzzyjoin", "here", "readxl")
)

# census shapefile downloads and unzipped copies live in the project, not the user cache
options(tigris_use_cache = TRUE, tigris_cache_dir = here::here("data", "raw", "tigris"))

# functions
tar_source(here::here("R"))

# pipeline
list(
  tar_target(cafe_schema_file, here::here("data", "cafe_schema.csv"), format = "file"),
  tar_target(cafe_schema, readr::read_csv(cafe_schema_file, show_col_types = FALSE)),

  # chain locators, without osm
  tar_target(base_locator_files,
             here::here("data", "clean", "locators",
                        paste0(c("arwa", "audit_added", "haraz", "moka_co", "mokafe", "own_site", "qahwah_house", "qamaria"), ".csv")),
             format = "file"),
  tar_target(coord_fix_file, here::here("data", "manual", "coordinates.csv"), format = "file"),
  tar_target(override_file, here::here("data", "manual", "store_overrides.csv"), format = "file"),
  tar_target(base_locator_stores, combine_locators(base_locator_files, coord_fix_file, override_file)),

  # openstreetmap
  tar_target(osm_raw, fetch_osm_raw()),
  tar_target(osm_dup_file, here::here("data", "manual", "osm_confirmed_duplicates.csv"), format = "file"),
  tar_target(osm_excluded_file, here::here("data", "manual", "osm_excluded.csv"), format = "file"),
  tar_target(osm_build, build_osm(osm_raw, base_locator_stores, osm_dup_file, osm_excluded_file)),
  tar_target(osm_yemeni_csv,
             write_osm_csv(osm_to_locator(osm_build$matched),
                           here::here("data", "clean", "locators", "osm_yemeni.csv")),
             format = "file"),
  tar_target(osm_tags, osm_tag_table(osm_build)),
  tar_target(ownership_file, here::here("data", "manual", "ownership_evidence.csv"), format = "file"),
  tar_target(ownership_evidence, readr::read_csv(ownership_file, show_col_types = FALSE)),
  tar_target(osm_restaurants_csv,
             write_osm_csv(label_restaurant_layer(osm_restaurants(osm_build), osm_tags, ownership_evidence),
                           here::here("data", "clean", "osm_yemeni_restaurants.csv")),
             format = "file"),
  tar_target(osm_coverage_csv,
             write_osm_csv(osm_coverage(osm_build$matched, base_locator_stores),
                           here::here("output", "coverage_osm_vs_locators.csv")),
             format = "file"),
  tar_target(osm_proposals_csv,
             write_osm_csv(osm_coord_proposals(osm_build$matched, base_locator_stores),
                           here::here("output", "osm_coordinate_proposals.csv")),
             format = "file"),
  tar_target(osm_dropped_csv,
             write_osm_csv(osm_dropped(osm_build), here::here("output", "osm_dropped.csv")),
             format = "file"),

  # stores that older Wayback captures list and the current locators do not
  tar_target(closed_file, here::here("data", "manual", "closed_stores.csv"), format = "file"),
  tar_target(closed_manual, read_closed_manual(closed_file)),
  tar_target(closed_csv,
             write_closed_locator_csv(closed_locator_rows(closed_manual),
                                      here::here("data", "clean", "locators", "closed_wayback.csv")),
             format = "file"),

  # combined locators
  tar_target(locator_files, unique(c(base_locator_files, osm_yemeni_csv, closed_csv)), format = "file"),
  tar_target(locator_stores, combine_locators(locator_files, coord_fix_file, override_file)),
  tar_target(locator_csv,
             write_locator_csv(locator_stores, here::here("data", "clean", "locator_stores.csv")),
             format = "file"),
  tar_target(locator_gpkg,
             write_locator_gpkg(locator_stores, here::here("output", "locator_stores.gpkg")),
             format = "file"),

  # opening-date windows
  tar_target(founding_file, here::here("data", "manual", "chain_founding.csv"), format = "file"),
  tar_target(chain_founding, readr::read_csv(founding_file, show_col_types = FALSE)),
  tar_target(wb_listing, wb_fetch_listings()),
  tar_target(wb_captures, wb_fetch_all_captures(wb_listing)),
  # captures read by hand in a browser (JavaScript pages)
  tar_target(browser_manifest, here::here("data", "manual", "wayback_browser", "captures.csv"), format = "file"),
  tar_target(browser_files, list.files(here::here("data", "manual", "wayback_browser"), "[.]html$", full.names = TRUE), format = "file"),
  tar_target(wb_browser_captures, read_browser_captures(browser_manifest, browser_files)),
  tar_target(wb_captures_all, dplyr::bind_rows(wb_captures, wb_browser_captures)),
  tar_target(wb_windows_open, wb_evidence(locator_stores, wb_captures_all)),
  tar_target(wb_windows_closed, wb_closed_evidence(locator_stores, wb_captures_all)),
  tar_target(wb_windows, dplyr::bind_rows(wb_windows_open, wb_windows_closed)),
  tar_target(closed_candidates_csv,
             write_dates_csv(wb_closed_candidates(locator_stores, wb_captures_all),
                             here::here("output", "closed_store_candidates.csv")),
             format = "file"),
  tar_target(wb_unusable_csv,
             write_dates_csv(wb_unusable_captures(locator_stores, wb_captures_all),
                             here::here("output", "wayback_unusable_captures.csv")),
             format = "file"),
  # every fetch reads the frozen cache under data/raw unless YC_ONLINE=1
  tar_target(gdelt_articles,
             gdelt_fetch_all(locator_stores, offline = Sys.getenv("YC_ONLINE") != "1")),
  tar_target(gdelt_matches, gdelt_match(gdelt_articles, locator_stores)),
  tar_target(gdelt_unmatched_csv,
             write_dates_csv(dplyr::select(gdelt_matches$unmatched, kind, label, seen_date, domain, title, url),
                             here::here("output", "gdelt_unmatched.csv")),
             format = "file"),
  # news stories recorded by hand
  tar_target(news_file, here::here("data", "manual", "news_dates.csv"), format = "file"),
  tar_target(news_dates, readr::read_csv(news_file, show_col_types = FALSE, col_types = readr::cols(.default = "c"))),
  tar_target(news_windows, news_store_windows(news_story_windows(news_dates))),
  tar_target(searched_file, here::here("data", "manual", "news_searched.csv"), format = "file"),
  tar_target(news_searched, readr::read_csv(searched_file, show_col_types = FALSE)),
  tar_target(news_not_found_csv,
             write_dates_csv(news_not_found(locator_stores, news_dates, news_searched),
                             here::here("output", "news_not_found.csv")),
             format = "file"),
  # official permit, license and inspection records recorded by hand
  tar_target(permit_file, here::here("data", "manual", "permit_dates.csv"), format = "file"),
  tar_target(permit_dates, readr::read_csv(permit_file, show_col_types = FALSE, col_types = readr::cols(.default = "c"))),
  tar_target(permit_windows, permit_store_windows(permit_dates)),
  tar_target(store_dates,
             build_store_dates(locator_stores, wb_windows, gdelt_matches$evidence, chain_founding, news_windows, permit_windows)),
  tar_target(store_dates_csv,
             write_dates_csv(store_dates, here::here("data", "clean", "store_dates.csv")),
             format = "file"),
  tar_target(date_evidence_csv,
             write_dates_csv(make_date_evidence(wb_windows, gdelt_matches$evidence),
                             here::here("output", "date_evidence.csv")),
             format = "file"),
  tar_target(undated_csv,
             write_dates_csv(undated_stores(store_dates, locator_stores),
                             here::here("output", "undated_stores.csv")),
             format = "file"),

  # census predictors (ACS 5-year), all requests cached under data/raw/census
  tar_target(acs_deli, read_delineation(geo_path("delineation"))),
  tar_target(acs_ct_alloc, ct_allocation(geo_path("ct_towns"), ct_town_pop())),
  tar_target(acs_county,
             dplyr::left_join(
               dplyr::bind_rows(purrr::map(2012:2024, acs_fetch_county, table = "B04006")),
               dplyr::select(dplyr::bind_rows(purrr::map(2012:2024, acs_fetch_county, table = "B14001")), -name),
               by = c("end_year", "geoid"))),
  tar_target(acs_tables, acs_aggregate_counties(acs_county, acs_deli, acs_ct_alloc)),
  tar_target(acs_coverage_csv,
             write_acs_csv(acs_coverage_gaps(acs_tables), here::here("output", "acs_county_coverage.csv")),
             format = "file"),
  tar_target(acs_shares,
             dplyr::bind_rows(
               puma_county_shares(geo_path("tract_puma10"), tract_pop(2010), "2010", acs_ct_alloc),
               puma_county_shares(geo_path("tract_puma20"), tract_pop(2020), "2020", acs_ct_alloc))),
  tar_target(acs_pums, acs_pums_all(2016:2024)),
  tar_target(acs_yemeni, yemeni_by_cbsa(acs_pums, acs_shares, acs_deli)),
  tar_target(acs_cbsa_year, build_acs_cbsa_year(acs_tables, acs_yemeni, acs_pums)),
  tar_target(acs_cbsa_year_csv,
             write_acs_csv(acs_cbsa_year, here::here("data", "clean", "acs_cbsa_year.csv")),
             format = "file")
,

  # final dedup, joined dates and the released cafe table
  tar_target(cafes_dedup, dedup_stores(locator_stores, store_dates)),
  tar_target(dedup_merges_csv,
             write_merges_csv(cafes_dedup$merges, here::here("output", "dedup_merges.csv")),
             format = "file"),
  tar_target(verify_file, here::here("data", "manual", "verification_flags.csv"), format = "file"),
  tar_target(verify_flags, readr::read_csv(verify_file, show_col_types = FALSE)),
  tar_target(venue_file, here::here("data", "manual", "venue_overrides.csv"), format = "file"),
  tar_target(venue_overrides, readr::read_csv(venue_file, show_col_types = FALSE)),
  tar_target(cafes, build_cafes(cafes_dedup, store_dates, cafe_schema, osm_tags, ownership_evidence,
                                verify_flags, venue_overrides)),
  tar_target(cafes_csv,
             write_cafes_csv(cafes, here::here("data", "clean", "yemeni_cafes.csv")),
             format = "file"),

  # idea 1 hazard forecast: reads the committed clean files
  tar_target(idea1_cafes_file, here::here("data", "clean", "yemeni_cafes.csv"), format = "file"),
  tar_target(idea1_acs_file, here::here("data", "clean", "acs_cbsa_year.csv"), format = "file"),
  tar_target(idea1_deli_file, geo_path("delineation"), format = "file"),
  tar_target(idea1_county_zip,
             fetch_cached("https://www2.census.gov/geo/tiger/GENZ2023/shp/cb_2023_us_county_500k.zip",
                          "geo", ext = "zip", max_age_days = 3650, timeout_s = 300)$path,
             format = "file"),
  tar_target(idea1_county_shp,
             {
               dir <- here::here("data", "raw", "geo", "cb_2023_county")
               utils::unzip(idea1_county_zip, exdir = dir)
               file.path(dir, "cb_2023_us_county_500k.shp")
             },
             format = "file"),
  tar_target(idea1_zip_file, here::here("data", "manual", "zip_county.csv"), format = "file"),
  tar_target(idea1_cafes, readr::read_csv(idea1_cafes_file, show_col_types = FALSE)),
  tar_target(idea1_acs,
             readr::read_csv(idea1_acs_file, col_types = readr::cols(cbsa_code = "c", .default = readr::col_guess()),
                             show_col_types = FALSE)),
  tar_target(idea1_metro, model_metro_counties(idea1_deli_file)),
  tar_target(idea1_geo, model_geo(idea1_cafes, idea1_metro, idea1_county_shp, idea1_zip_file)),
  tar_target(idea1_stores, model_stores(idea1_cafes, idea1_geo)),
  tar_target(idea1_ic_fits,
             model_ic_fits(idea1_stores, model_dates(idea1_stores, "latest"), idea1_geo, idea1_acs)),
  tar_target(idea1_draw_ids, 1:100),
  tar_target(idea1_draws,
             model_run_draw(idea1_draw_ids, idea1_stores, idea1_geo, idea1_acs, idea1_ic_fits,
                            keep_shap = idea1_draw_ids == 1L),
             pattern = map(idea1_draw_ids), iteration = "list"),
  tar_target(idea1_draws_any,
             model_run_draw(idea1_draw_ids, idea1_stores, idea1_geo, idea1_acs, outcome = "any"),
             pattern = map(idea1_draw_ids), iteration = "list"),
  tar_target(idea1_draws_noct,
             model_run_draw(idea1_draw_ids, idea1_stores, idea1_geo, idea1_acs, drop_ct = TRUE),
             pattern = map(idea1_draw_ids), iteration = "list"),
  tar_target(idea1_stores_open, idea1_stores[idea1_stores$status != "closed", ]),
  tar_target(idea1_draws_open,
             model_run_draw(idea1_draw_ids, idea1_stores_open, idea1_geo, idea1_acs),
             pattern = map(idea1_draw_ids), iteration = "list"),
  tar_target(idea1_sensitivity_no_closed_csv,
             {
               path <- here::here("output", "idea1_sensitivity_no_closed.csv")
               readr::write_csv(model_variant_table(idea1_draws_open, "sensitivity: closed stores dropped, 100 date draws"), path)
               path
             },
             format = "file"),
  tar_target(idea1_bracket_earliest,
             list(model_run_draw(1L, idea1_stores, idea1_geo, idea1_acs, idea1_ic_fits, scenario = "earliest", n_boot = 1000L))),
  tar_target(idea1_bracket_latest,
             list(model_run_draw(1L, idea1_stores, idea1_geo, idea1_acs, idea1_ic_fits, scenario = "latest", n_boot = 1000L))),
  tar_target(idea1_bracket_midpoint,
             list(model_run_draw(1L, idea1_stores, idea1_geo, idea1_acs, idea1_ic_fits, scenario = "midpoint", n_boot = 1000L))),
  tar_target(idea1_report,
             model_write_report(idea1_draws, idea1_draws_any, idea1_draws_noct,
                                list(earliest = idea1_bracket_earliest, latest = idea1_bracket_latest,
                                     midpoint = idea1_bracket_midpoint),
                                idea1_ic_fits, idea1_geo, idea1_acs),
             format = "file")
)
