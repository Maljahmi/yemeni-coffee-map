# combine wayback, gdelt and fallback bounds into one window per store

date_floor <- as.Date("2010-01-01")
coming_soon_upper <- as.Date("2027-12-31")

# one store's window
combine_store_window <- function(chain, status, fetch_date, founding, wb, gd, nw = NULL, pm = NULL) {
  base_lower <- if (!is.na(founding)) founding else date_floor
  base_src <- if (!is.na(founding)) "chain_founding" else "floor_2010"
  if (status == "coming_soon") {
    return(list(lower = fetch_date, upper = coming_soon_upper, source = "coming_soon_assumption",
                confidence = "low", note = "listed as coming soon; opening not yet observed", class = "coming_soon"))
  }
  # candidate bounds
  has_wb <- !is.null(wb) && nrow(wb) == 1
  has_gd <- !is.null(gd) && nrow(gd) == 1
  has_nw <- !is.null(nw) && nrow(nw) == 1
  has_pm <- !is.null(pm) && nrow(pm) == 1
  bounds <- function(use_wb, use_gd, use_nw, use_pm = FALSE) {
    lo <- c(base_lower, if (use_wb) wb$lower, if (use_gd) gd$lower, if (use_nw) nw$lower, if (use_pm) pm$lower)
    up <- c(fetch_date, if (use_wb) wb$upper, if (use_gd) gd$upper, if (use_nw) nw$upper, if (use_pm) pm$upper)
    list(lo = max(lo, na.rm = TRUE), up = min(up, na.rm = TRUE))
  }
  use_wb <- has_wb; use_gd <- has_gd; use_nw <- has_nw; use_pm <- has_pm; note <- ""
  # a story dated before the chain's founding date outranks that date
  if (use_nw && !is.na(nw$upper) && nw$upper < base_lower) {
    base_lower <- date_floor; base_src <- "floor_2010"
    note <- "news story predates the chain founding date; founding date not used"
  }
  b <- bounds(use_wb, use_gd, use_nw, use_pm)
  # a permit window that contradicts the other bounds is dropped (a new permit often follows an owner change)
  if (b$lo > b$up && use_pm) {
    use_pm <- FALSE
    note <- trimws(paste(note, "permit or license record conflicts with other bounds and was dropped (probably a new permit after an owner change)"))
    b <- bounds(use_wb, use_gd, use_nw, use_pm)
  }
  if (b$lo > b$up && use_nw) {
    if (isTRUE(nw$exact) && use_wb) {
      use_wb <- FALSE
      note <- trimws(paste(note, "news exact date overrides an earlier Wayback listing (probably a pre-opening listing)"))
    } else {
      use_nw <- FALSE
      note <- trimws(paste(note, "news window conflicts with other bounds and was dropped"))
    }
    b <- bounds(use_wb, use_gd, use_nw, use_pm)
  }
  if (b$lo > b$up && use_gd) {
    use_gd <- FALSE; note <- "gdelt window conflicts with other bounds and was dropped"
    b <- bounds(use_wb, use_gd, use_nw, use_pm)
  }
  conflict <- b$lo > b$up
  if (conflict) {
    note <- paste(trimws(paste(note, "bounds conflict; lower set to upper")), collapse = " ")
    b$lo <- b$up
  }
  width <- as.numeric(b$up - b$lo)
  # a bound counts as a fallback only when no evidence window supplies the same date
  ev_lo <- c(if (use_wb) wb$lower, if (use_gd) gd$lower, if (use_nw) nw$lower, if (use_pm) pm$lower)
  ev_up <- c(if (use_wb) wb$upper, if (use_gd) gd$upper, if (use_nw) nw$upper, if (use_pm) pm$upper)
  lower_fallback <- b$lo == base_lower && !any(ev_lo == b$lo, na.rm = TRUE)
  upper_fallback <- b$up == fetch_date && !any(ev_up == b$up, na.rm = TRUE)
  src <- c(if (use_wb) "wayback", if (use_gd) "gdelt", if (use_nw) "news_search", if (use_pm) "permit_record",
           if (lower_fallback) base_src, if (upper_fallback) "locator_fetch")
  pm_pair <- use_pm && !is.na(pm$lower) && !is.na(pm$upper)
  news_exact <- use_nw && isTRUE(nw$exact) && !is.na(nw$lower) && !is.na(nw$upper)
  conf <- if (conflict || lower_fallback || upper_fallback || width > 365) "low"
          else if (width <= 90 && use_wb && !is.na(wb$lower) && !is.na(wb$upper)) "high"
          else if (width <= 90 && use_wb && use_gd && !is.na(gd$lower)) "high"
          else if (width <= 90 && news_exact) "high"
          else if (width <= 90 && pm_pair) "high"
          else if (width <= 90 && use_pm && (use_wb || use_nw || use_gd)) "high"
          else "medium"
  cls <- if (use_wb) "wayback" else if (use_gd) "gdelt" else if (use_nw) "news" else if (use_pm) "permit" else if (base_src == "chain_founding") "founding_fallback" else "undated"
  list(lower = b$lo, upper = b$up, source = paste(unique(src), collapse = ";"),
       confidence = conf, note = note, class = cls)
}

# window table for all stores
build_store_dates <- function(stores, wb, gd, founding, nw = NULL, pm = NULL) {
  if (is.null(nw)) nw <- tibble::tibble(cafe_id = character())
  if (is.null(pm)) pm <- tibble::tibble(cafe_id = character())
  stores <- tibble::as_tibble(stores)
  fd <- stats::setNames(as.Date(founding$founding_date), founding$chain)
  fflag <- if ("flag" %in% names(founding)) stats::setNames(founding$flag, founding$chain) else character()
  out <- purrr::pmap_dfr(
    list(stores$cafe_id, stores$chain, stores$status, as.Date(stores$fetched_at)),
    function(id, chain, status, fetch_date) {
      f <- if (!is.na(chain) && chain %in% names(fd)) fd[[chain]] else as.Date(NA)
      w <- combine_store_window(chain, status, fetch_date, f,
                                wb[wb$cafe_id == id, ], gd[gd$cafe_id == id, ], nw[nw$cafe_id == id, ], pm[pm$cafe_id == id, ])
      # a flagged founding date used as the lower bound is noted on the row
      if (grepl("chain_founding", w$source) && !is.na(chain) && !is.na(fflag[chain]) && nzchar(fflag[chain])) {
        w$note <- trimws(paste(w$note, paste0("lower bound is the chain founding date, flagged: ", fflag[chain])))
      }
      tibble::tibble(cafe_id = id, date_lower = w$lower, date_upper = w$upper,
                     date_source = w$source, date_confidence = w$confidence,
                     date_notes = w$note, date_class = w$class)
    })
  out
}
