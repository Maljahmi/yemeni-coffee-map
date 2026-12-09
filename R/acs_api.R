# census api key from the gitignored .Renviron
census_key <- function() {
  k <- Sys.getenv("CENSUS_API_KEY")
  if (!nzchar(k)) stop("CENSUS_API_KEY is not set in .Renviron")
  k
}

# cached census api call, returns parsed json or a character matrix
census_get <- function(url, subdir = "census", offline = FALSE, as = c("matrix", "json")) {
  as <- match.arg(as)
  res <- tryCatch(
    fetch_cached(url, subdir = subdir, ext = "json", max_age_days = 3650, offline = offline,
                 secret_query = list(key = census_key())),
    error = function(e) stop(gsub(census_key(), "<key>", conditionMessage(e), fixed = TRUE), call. = FALSE)
  )
  txt <- paste(readLines(res$path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  if (!grepl("^\\s*[\\[{]", txt)) {
    file.remove(res$path)
    stop("census returned a non-JSON body for ", url, ": ",
         substr(gsub("\\s+", " ", gsub("<[^>]*>", " ", txt)), 1, 200), call. = FALSE)
  }
  if (as == "json") return(jsonlite::fromJSON(txt, simplifyVector = FALSE))
  m <- jsonlite::fromJSON(txt)
  colnames(m) <- m[1, ]
  m[-1, , drop = FALSE]
}
