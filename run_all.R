# Reproduces every table and figure from the frozen data under data/raw, data/manual and data/clean.
# Run from the project root:  Rscript run_all.R
# Nothing is fetched unless YC_ONLINE=1 is set (see "Collection" in README.md).
setwd(here::here())
renv::restore(prompt = FALSE)
targets::tar_make(reporter = "timestamp")
testthat::test_dir("tests/testthat", reporter = "summary", stop_on_failure = TRUE)
status <- system2("Rscript", file.path("site", "make_site_page.R"))
stopifnot(status == 0L)
writeLines(c(paste("RNGkind:", paste(RNGkind(), collapse = ", ")), "", capture.output(sessionInfo())),
           file.path("output", "session_info.txt"))
