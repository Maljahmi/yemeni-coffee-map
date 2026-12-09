# opening windows from news stories recorded in data/manual/news_dates.csv

news_exact_pad_days <- 14
news_published_pad_days <- 60

# one story's window by evidence type
news_story_window <- function(evidence_type, pub_date, stated_open_date) {
  stated <- stated_open_date
  na <- as.Date(NA)
  if (evidence_type == "exact_date") {
    d <- as.Date(stated)
    return(list(d - news_exact_pad_days, d + news_exact_pad_days))
  }
  if (evidence_type == "month_only") {
    d <- as.Date(paste0(stated, "-01"))
    return(list(d, seq(d, by = "month", length.out = 2)[2] - 1))
  }
  if (evidence_type == "published_only") return(list(pub_date - news_published_pad_days, pub_date))
  if (evidence_type == "coming_soon") return(list(pub_date, na))
  if (evidence_type == "open_by") return(list(na, pub_date))
  if (evidence_type == "range") {
    d <- as.Date(strsplit(stated, "/", fixed = TRUE)[[1]])
    return(list(d[1], d[2]))
  }
  list(na, na)
}

news_types <- c("exact_date", "month_only", "published_only", "coming_soon", "open_by", "range")

# per-story windows for accepted stories
news_story_windows <- function(news) {
  news <- tibble::as_tibble(news)
  news <- news[news$evidence_type %in% news_types, ]
  if (!nrow(news)) {
    return(tibble::tibble(cafe_id = character(), story_url = character(), evidence_type = character(),
                          lower = as.Date(character()), upper = as.Date(character())))
  }
  w <- purrr::pmap(list(news$evidence_type, as.Date(news$pub_date), as.character(news$stated_open_date)),
                   function(e, p, s) {
                     x <- news_story_window(e, p, s)
                     tibble::tibble(lower = x[[1]], upper = x[[2]])
                   })
  dplyr::bind_cols(dplyr::select(news, cafe_id, story_url, evidence_type), dplyr::bind_rows(w))
}

# one window per store: tightest range every story allows, exact stories win a conflict
news_store_windows <- function(story_windows) {
  if (!nrow(story_windows)) {
    return(tibble::tibble(cafe_id = character(), lower = as.Date(character()), upper = as.Date(character()),
                          exact = logical(), stories = integer(), urls = character(), note = character()))
  }
  story_windows |>
    dplyr::group_by(cafe_id) |>
    dplyr::group_modify(function(g, key) {
      pick <- function(d) {
        lo <- suppressWarnings(max(d$lower, na.rm = TRUE)); up <- suppressWarnings(min(d$upper, na.rm = TRUE))
        list(lo = if (is.finite(lo)) lo else as.Date(NA), up = if (is.finite(up)) up else as.Date(NA))
      }
      b <- pick(g); note <- ""
      if (!is.na(b$lo) && !is.na(b$up) && b$lo > b$up) {
        ex <- g[g$evidence_type == "exact_date", ]
        g <- if (nrow(ex)) ex else g[1, ]
        b <- pick(g); note <- "news stories disagree; the most specific story was kept"
      }
      tibble::tibble(lower = b$lo, upper = b$up, exact = any(g$evidence_type == "exact_date"),
                     stories = nrow(g), urls = paste(g$story_url, collapse = " "), note = note)
    }) |>
    dplyr::ungroup()
}

# leads that were found but not usable
news_leads <- c(
  qamaria_tampa = "Tampa Bay 28 story shows the store open but prints no date",
  qamaria_san_antonio = "chamber ribbon-cutting page for 2026-04-10 has no publication date",
  qamaria_mansfield = "D Magazine 2023 story could not be read",
  qamaria_plano = "Community Impact April 2026 edition could not be read",
  qamaria_chicago = "WTTW and Axios Chicago pages could not be read",
  qamaria_new_york = "only a blog repost of a W42ST story",
  qamaria_latham = "only a personal blog post",
  qahwah_house_2237_31st_street = "Give Me Astoria page could not be read (HTTP 522)",
  qahwah_house_ny_34 = "AOL republish of a Food & Wine story names Long Island only",
  haraz_ca_pleasanton = "QSR Magazine page could not be read (403) and its snippet shows no year",
  haraz_il_gurnee = "a Daily Herald story that may list the store could not be read",
  haraz_il_roselle = "a Daily Herald story that may list the store could not be read",
  haraz_il_schaumburg = "a Daily Herald story that may list the store could not be read",
  haraz_nc_concord = "Axios Charlotte page could not be read (403); nothing else found",
  haraz_tx_college_station = "a Community Impact edition could not be read (expired certificate)",
  osm_node_3363641820 = "a WDRB story redirected to the home page and no date could be read",
  arwa_murphy_texas = "chamber page returned 404; only a search snippet for a December 2025 ribbon cutting",
  arwa_bucktown_il = "City Cast story places Arwa in Logan Square; match to this address unconfirmed",
  moka_co_okemos = "City Pulse page returned 404 and its snippet gave no year",
  moka_co_astoria_queens_2 = "West Side Rag summary only; no quote or address",
  mokafe_25_73_steinway_st_ny = "Verdict Foodservice story names Queens without a street",
  osm_node_368204311 = "Local News Matters page could not be read (403); opening date came from a search summary only",
  osm_node_13121933553 = "Fresno Business Journal story could not be matched to the cafe by name",
  osm_node_311252186 = "SF Standard story's year could not be confirmed",
  osm_node_13950958443 = "What Now story gives no opening date and its publication date came from a page summary",
  osm_node_13343576682 = "Axios page could not be read (403)",
  osm_node_8399620911 = "WAMC story describes a Shibam opening in February but never names Latham",
  osm_node_8264940955 = "only a local blog post",
  osm_node_10822653418 = "Citiblog page could not be read (403)",
  osm_way_1380050084 = "Axios Houston page could not be read (403)",
  osm_node_12474926959 = "Dallas Observer and D Magazine pages could not be read (403)")

# searched stores with no accepted story
news_not_found <- function(stores, news, searched) {
  s <- tibble::as_tibble(stores)
  s <- s[s$cafe_id %in% searched$cafe_id & !s$cafe_id %in% news$cafe_id, ]
  lead <- vapply(s$cafe_id, function(id) {
    hit <- names(news_leads)[vapply(names(news_leads), function(k) startsWith(gsub("-", "_", id), k), logical(1))]
    if (length(hit)) news_leads[[hit[1]]] else ""
  }, "")
  tibble::tibble(cafe_id = s$cafe_id, chain = s$chain, city = s$city, state = s$state, status = s$status,
                 reason = ifelse(nzchar(lead), lead, "no dated story found in the news search"))
}
