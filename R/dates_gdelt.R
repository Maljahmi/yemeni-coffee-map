# gdelt doc 2.0 artlist queries

gdelt_base <- "https://api.gdeltproject.org/api/v2/doc/doc"

# query terms per chain
gdelt_chain_terms <- c(
  "Haraz" = "\"Haraz Coffee\"",
  "Qahwah House" = "\"Qahwah House\"",
  "Arwa" = "(\"Arwa Coffee\" OR \"Arwa Yemeni\")",
  "Qamaria" = "Qamaria",
  "MOKAFÉ" = "(Mokafe OR \"Mokafe Coffee\")",
  "Moka & Co" = "(\"Moka & Co\" OR \"Moka and Co\" OR \"Moka Co\")"
)

gdelt_open_terms <- "(\"now open\" OR \"grand opening\" OR opens OR opening OR opened)"

# gdelt url for one query and window
gdelt_url <- function(query, start, end, maxrecords = 250) {
  q <- c(query = query, mode = "artlist", format = "json", maxrecords = maxrecords,
         startdatetime = format(start, "%Y%m%d000000"),
         enddatetime = format(end, "%Y%m%d235959"), sort = "datedesc")
  enc <- vapply(q, utils::URLencode, "", reserved = TRUE)
  paste0(gdelt_base, "?", paste(names(q), enc, sep = "=", collapse = "&"))
}

# run one query, tibble of articles (url, title, seendate, domain, language, sourcecountry)
gdelt_search <- function(query, start, end, maxrecords = 250, offline = FALSE) {
  url <- gdelt_url(query, start, end, maxrecords)
  hit <- fetch_cached(url, "gdelt", ext = "json", max_age_days = 30, interval_s = 15,
                      offline = offline)
  txt <- paste(readLines(hit$path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  j <- tryCatch(jsonlite::fromJSON(txt), error = function(e) NULL)
  if (is.null(j)) {
    if (nzchar(trimws(txt))) {
      file.remove(hit$path)
      stop("gdelt returned non-JSON (first 200 chars): ", substr(txt, 1, 200))
    }
    return(gdelt_empty())
  }
  if (is.null(j$articles) || length(j$articles) == 0) return(gdelt_empty())
  tibble::as_tibble(j$articles) |>
    dplyr::mutate(seen_date = as.Date(substr(seendate, 1, 8), format = "%Y%m%d"),
                  query = query, window_start = start, window_end = end,
                  n_returned = dplyr::n())
}

gdelt_empty <- function() {
  tibble::tibble(url = character(), url_mobile = character(), title = character(),
                 seendate = character(), socialimage = character(), domain = character(),
                 language = character(), sourcecountry = character(),
                 seen_date = as.Date(character()), query = character(),
                 window_start = as.Date(character()), window_end = as.Date(character()),
                 n_returned = integer())
}

# normalize for title matching
gd_norm <- function(x) {
  x <- tolower(iconv(x, to = "ASCII//TRANSLIT"))
  trimws(gsub("[[:space:]]+", " ", gsub("[^a-z0-9]+", " ", x)))
}

# does a normalized title contain a normalized phrase as whole words
gd_has <- function(title, phrase) {
  !is.na(phrase) & nzchar(phrase) & grepl(paste0("(^| )", phrase, "( |$)"), title)
}

# drop whole-word phrases (city names) from a normalized title
gd_drop_phrases <- function(t, phrases) {
  for (p in unique(phrases[nzchar(phrases)])) t <- gsub(paste0("(^| )", p, "( |$)"), " ", t)
  t
}

# headline words that mark an opening story, and the chain name each headline may carry
gd_open_words <- "(^| )(open|opens|opened|opening|new|arrives|arrived|debut|debuts|launches|launched|expands|brings|welcomes|coming)( |$)"
gd_chain_tokens <- c("Haraz" = "haraz", "Qahwah House" = "qahwah house", "Arwa" = "arwa",
                     "Qamaria" = "qamaria", "MOKAFÉ" = "mokafe", "Moka & Co" = "moka")

# match headlines to stores: chain needs unique city plus chain name (or opening word and "yemeni"), independent needs name
# only opening-word headlines give the 60-day window
gdelt_match <- function(articles, stores, window_days = 60) {
  empty_ev <- tibble::tibble(cafe_id = character(), upper = as.Date(character()),
                             lower = as.Date(character()), url = character(),
                             title = character(), n_matched_articles = integer())
  if (!nrow(articles)) return(list(evidence = empty_ev, unmatched = articles))
  arts <- articles |>
    dplyr::distinct(url, .keep_all = TRUE) |>
    dplyr::mutate(t = gd_norm(title))
  st <- stores |>
    dplyr::filter(status == "open") |>
    dplyr::mutate(city_n = gd_norm(city), name_n = gd_norm(gsub("[\"'’]", "", name)))
  hits <- purrr::pmap_dfr(list(arts$url, arts$t, arts$kind, arts$label), function(u, t, kind, label) {
    if (kind == "chain") {
      named <- gd_has(t, gd_chain_tokens[[label]])
      cand <- st[st$chain %in% label & vapply(st$city_n, function(cn) gd_has(t, cn), logical(1)), ]
      if (!nrow(cand)) return(tibble::tibble())
      t2 <- gd_drop_phrases(t, cand$city_n)
      opening <- grepl(gd_open_words, t2) && grepl("yemeni", t2)
      if (!(named || opening)) return(tibble::tibble())
      by_city <- split(cand, cand$city_n)
      # one store per city only; several stores in a city are ambiguous
      cand <- dplyr::bind_rows(Filter(function(d) nrow(d) == 1, by_city))
    } else {
      cand <- st[is.na(st$chain) & vapply(st$name_n, function(nm) gd_has(t, nm), logical(1)), ]
      if (nrow(cand) > 1) {
        cand <- cand[vapply(cand$city_n, function(cn) gd_has(t, cn), logical(1)), ]
        if (nrow(cand) != 1) cand <- cand[0, ]
      }
    }
    if (!nrow(cand)) return(tibble::tibble())
    t2 <- gd_drop_phrases(t, cand$city_n)
    tibble::tibble(cafe_id = cand$cafe_id, url = u, is_opening = grepl(gd_open_words, t2))
  })
  if (!nrow(hits)) return(list(evidence = empty_ev, unmatched = dplyr::select(arts, -t)))
  matched <- dplyr::inner_join(hits, arts, by = "url")
  evidence <- matched |>
    dplyr::group_by(cafe_id) |>
    dplyr::slice_min(seen_date, n = 1, with_ties = FALSE) |>
    dplyr::ungroup() |>
    dplyr::transmute(cafe_id, upper = seen_date,
                     lower = dplyr::if_else(is_opening, seen_date - window_days, as.Date(NA)),
                     url, title, n_matched_articles = NA_integer_)
  evidence$n_matched_articles <- as.integer(table(matched$cafe_id)[evidence$cafe_id])
  list(evidence = evidence, unmatched = dplyr::filter(arts, !url %in% matched$url) |> dplyr::select(-t))
}
