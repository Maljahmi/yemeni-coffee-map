# setup
for (f in list.files(here::here("R"), pattern = "\\.R$", full.names = TRUE)) source(f)
out_dir <- here::here("data", "clean", "locators")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# chains that write their own csv
scrape_qahwah_house()
scrape_haraz()
scrape_mokafe()

# chains that return a tibble
readr::write_csv(scrape_arwa(), file.path(out_dir, "arwa.csv"))
readr::write_csv(scrape_moka_co(), file.path(out_dir, "moka_co.csv"))

# row counts
for (p in list.files(out_dir, "\\.csv$", full.names = TRUE)) {
  cat(basename(p), nrow(readr::read_csv(p, show_col_types = FALSE)), "\n")
}

# hand-copied chains
scrape_qamaria()

# stores confirmed on a cafe own website
scrape_own_site()
scrape_audit_added()
