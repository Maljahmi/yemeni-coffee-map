# evidence table: one row per bound with its url
make_date_evidence <- function(wb, gd) {
  wb_rows <- dplyr::bind_rows(
    wb |> dplyr::filter(!is.na(lower)) |>
      dplyr::transmute(cafe_id, source = "wayback", bound = "lower", date = lower, url = lower_url,
                       detail = "last earlier capture of the list page without the store"),
    wb |> dplyr::transmute(cafe_id, source = "wayback", bound = "upper", date = upper, url = upper_url,
                           detail = "first capture of the list page listing the store"))
  gd_rows <- if (nrow(gd)) {
    gd |> dplyr::transmute(cafe_id, source = "gdelt", bound = "window", date = upper, url = url,
                           detail = ifelse(is.na(lower),
                                           paste0("story first seen ", upper, " (not an opening headline, upper bound only): ", title),
                                           paste0("story first seen ", upper, "; window starts ", lower, ": ", title)))
  } else tibble::tibble()
  dplyr::bind_rows(wb_rows, gd_rows) |> dplyr::arrange(cafe_id, source, bound)
}

# write a csv and return its path
write_dates_csv <- function(x, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  readr::write_csv(x, path, na = "")
  path
}

# stores no source could window
undated_stores <- function(store_dates, stores) {
  store_dates |>
    dplyr::filter(date_class == "undated") |>
    dplyr::left_join(dplyr::select(stores, cafe_id, name, chain, city, state, status), by = "cafe_id")
}
