# wayback cdx listings and capture fetches

wb_cdx_base <- "https://web.archive.org/cdx/search/cdx"

# cdx listing patterns per chain: url prefix and a regex on the original url
wb_chain_queries <- tibble::tribble(
  ~chain,        ~prefix,                          ~pattern,
  "Haraz",       "harazcoffeehouse.com/pages/*",   ".*locations?.*",
  "Arwa",        "arwacoffee.com/*",               ".*location.*",
  "MOKAFÉ",      "mymokafe.com/pages/*",           ".*location.*",
  "Moka & Co",   "mokanco.com/*",                  ".*location.*",
  "Qahwah House", "qahwahhouse.com/*",             ".*location.*",
  "Qamaria",     "qamariacoffee.com/*",            ".*(cafes|location).*"
)

# cdx url for one listing
wb_cdx_url <- function(prefix, pattern, from = NULL, to = NULL) {
  q <- c(url = prefix, output = "json", fl = "timestamp,original,digest,statuscode",
         filter = "statuscode:200", filter = paste0("original:", pattern),
         collapse = "digest")
  if (!is.null(from)) q <- c(q, from = from)
  if (!is.null(to)) q <- c(q, to = to)
  enc <- vapply(q, utils::URLencode, "", reserved = TRUE)
  paste0(wb_cdx_base, "?", paste(names(q), enc, sep = "=", collapse = "&"))
}

# list captures for one chain
wb_list_captures <- function(prefix, pattern, from = NULL, to = NULL) {
  hit <- fetch_cached(wb_cdx_url(prefix, pattern, from, to), "wayback/cdx",
                      ext = "json", max_age_days = 30)
  j <- jsonlite::fromJSON(hit$path)
  if (length(j) == 0 || nrow(j) < 2) {
    return(tibble::tibble(timestamp = character(), original = character(),
                          digest = character(), statuscode = character()))
  }
  out <- tibble::as_tibble(j[-1, , drop = FALSE], .name_repair = "minimal")
  names(out) <- j[1, ]
  out
}

# raw capture url (id_ flavor returns original html without wayback markup)
wb_capture_url <- function(timestamp, original) {
  paste0("https://web.archive.org/web/", timestamp, "id_/", original)
}

# fetch one capture, NULL on failure
wb_fetch_capture <- function(timestamp, original) {
  tryCatch(
    fetch_cached(wb_capture_url(timestamp, original), "wayback/captures",
                 ext = "html", max_age_days = Inf),
    error = function(e) {
      message("wayback fetch failed: ", timestamp, " ", original, ": ", conditionMessage(e))
      NULL
    }
  )
}

# normalize text for matching
wb_norm <- function(x) {
  x <- tolower(iconv(x, to = "ASCII//TRANSLIT"))
  x <- gsub("[^a-z0-9]+", " ", x)
  trimws(gsub("[[:space:]]+", " ", x))
}

# visible plus script text of a capture, normalized
wb_page_text <- function(path) {
  doc <- tryCatch(xml2::read_html(path, encoding = "UTF-8"), error = function(e) NULL)
  if (is.null(doc)) return(NA_character_)
  wb_norm(xml2::xml_text(doc))
}

# match key per store: street number plus first street word of 4+ letters
wb_store_keys <- function(stores) {
  addr <- wb_norm(stores$address)
  num <- sub("^([0-9]+( [0-9]+)?) .*$", "\\1", addr)
  has_num <- grepl("^[0-9]+ ", addr)
  words <- strsplit(sub("^[0-9]+( [0-9]+)? ", "", addr), " ")
  tok <- vapply(words, function(w) {
    w <- w[nchar(w) >= 4 & !w %in% c("north", "south", "east", "west")]
    if (length(w)) w[1] else NA_character_
  }, "")
  tibble::tibble(cafe_id = stores$cafe_id, num = ifelse(has_num, num, NA_character_), tok = tok,
                 city = wb_norm(stores$city),
                 pattern = ifelse(has_num & !is.na(tok), paste0("\\b", num, "\\b.{0,40}\\b", tok, "\\b"), NA_character_))
}

# which stores a page lists
wb_listed_ids <- function(text, keys) {
  if (is.na(text)) return(character())
  ok <- !is.na(keys$pattern)
  hit <- vapply(keys$pattern[ok], function(p) grepl(p, text, perl = TRUE), logical(1))
  keys$cafe_id[ok][hit]
}

# haraz state pages list one state only, so absence there says nothing
wb_is_partial <- function(chain, path) {
  chain == "Haraz" & grepl("^/pages/[a-z-]+-locations$", path) & path != "/pages/locations"
}

# per-capture listing table for one chain
wb_chain_captures <- function(ch, stores, fetched) {
  st <- stores[stores$chain %in% ch & stores$status == "open", ]
  keys <- wb_store_keys(st)
  caps <- fetched[fetched$chain == ch & !is.na(fetched$file), ]
  caps <- caps[order(caps$timestamp), ]
  caps$path <- sub("^https?://(www[.])?[^/]+", "", caps$original)
  caps$ids <- lapply(caps$file, function(f) wb_listed_ids(wb_page_text(f), keys))
  caps$n_listed <- lengths(caps$ids)
  prev_max <- c(0, head(cummax(caps$n_listed), -1))
  caps$usable <- caps$n_listed >= 1 & caps$n_listed >= 0.8 * prev_max
  caps$complete <- caps$usable & !wb_is_partial(ch, caps$path)
  caps
}

# first listing and last earlier complete capture without the store
wb_evidence <- function(stores, fetched) {
  purrr::map_dfr(unique(fetched$chain), function(ch) {
    caps <- wb_chain_captures(ch, stores, fetched)
    ids <- unique(unlist(caps$ids))
    purrr::map_dfr(ids, function(id) {
      listed <- vapply(caps$ids, function(x) id %in% x, logical(1))
      first <- which(listed)[1]
      prior <- which(caps$complete & !listed & caps$timestamp < caps$timestamp[first])
      tibble::tibble(
        cafe_id = id, chain = ch,
        upper = as.Date(substr(caps$timestamp[first], 1, 8), "%Y%m%d"),
        upper_url = wb_capture_url(caps$timestamp[first], caps$original[first]),
        lower = if (length(prior)) as.Date(substr(caps$timestamp[max(prior)], 1, 8), "%Y%m%d") else as.Date(NA),
        lower_url = if (length(prior)) wb_capture_url(caps$timestamp[max(prior)], caps$original[max(prior)]) else NA_character_
      )
    })
  })
}
