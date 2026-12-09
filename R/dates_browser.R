# captures read by hand in a browser, in the same shape as wb_captures

read_browser_captures <- function(manifest, files = NULL) {
  m <- readr::read_csv(manifest, col_types = readr::cols(.default = "c"))
  tibble::tibble(chain = m$chain, timestamp = m$timestamp, original = m$original,
                 file = here::here(m$file), cached = TRUE)
}
