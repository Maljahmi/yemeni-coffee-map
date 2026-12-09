# final cafe table

# join date windows and labels, order columns by schema
build_cafes <- function(dedup, store_dates, schema, tags, evidence, flags, overrides) {
  s <- dedup$stores
  d <- store_dates[, c("cafe_id", "date_lower", "date_upper", "date_source", "date_confidence", "date_notes")]
  out <- dplyr::left_join(s, d, by = "cafe_id")
  w <- dedup$windows
  if (!is.null(w) && nrow(w)) {
    i <- match(w$cafe_id, out$cafe_id)
    out$date_lower[i] <- w$date_lower
    out$date_upper[i] <- w$date_upper
    out$date_source[i] <- w$date_source
    out$date_notes[i] <- trimws(paste(out$date_notes[i], w$date_note))
  }
  out$opening_date <- as.Date(NA)
  out$date_lower <- as.Date(out$date_lower)
  out$date_upper <- as.Date(out$date_upper)
  out$venue_type <- label_venue_type(out, tags, overrides)
  out$group_type <- label_group_type(out)
  out$ownership_basis <- label_ownership(out, tags, evidence)
  v <- label_verification(out, flags)
  out$needs_verification <- v$needs_verification
  out$verification_reason <- v$verification_reason
  out$last_confirmed <- as.Date(out$fetched_at)
  dplyr::arrange(out[, schema$column], chain, state, city, name)
}

# write csv with ISO dates, UTC timestamps and empty strings for missing
write_cafes_csv <- function(cafes, path) {
  out <- cafes
  out$fetched_at <- format(out$fetched_at, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  readr::write_csv(out, path, na = "")
  path
}

write_merges_csv <- function(merges, path) {
  readr::write_csv(merges, path, na = "")
  path
}
