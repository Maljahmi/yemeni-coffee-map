# Yemeni Coffee in America

An open dataset of every Yemeni coffeehouse I could find in the United States, and the research projects built on that dataset.

By Mohamed Aljahmi, Queens College, CUNY.

<p align="center">
  <img src="docs/img/qahwah-house-oak-creek.jpg" width="49%" alt="A Qahwah House cafe in Oak Creek, Wisconsin">
  <img src="docs/img/yemen-cafe-hamtramck.jpg" width="49%" alt="Yemen Cafe on a commercial street in Hamtramck, Michigan">
</p>
<p align="center"><sub>Left: Qahwah House in Oak Creek, Wisconsin. Right: Yemen Cafe in Hamtramck, Michigan. Photo credits are at the end of this page.</sub></p>

## Why I built this dataset

Over the last decade, Yemeni coffeehouses have opened across the United States, from Dearborn and Brooklyn to suburbs in Wisconsin, Texas and California. Chains such as Qahwah House, Haraz, Qamaria and Arwa serve Yemeni coffee and qishr (a drink brewed from coffee husks) late into the evening, in spaces that are alcohol-free. For many young Arab and Muslim Americans, these cafes have become a common place to meet after dark.

Despite that growth, no public dataset records where these cafes are or when each one opened. Store locators list only today's stores, news coverage is scattered across local outlets, and the commercial map services restrict reuse of their data. Without a dataset, questions about how the cafes spread, which cities come next and what the cafes mean for Yemeni American communities can be answered only by anecdote.

This dataset is my attempt to fill that gap. Each venue has an address, a map point, and an opening date stored as a window (an earliest and a latest possible date), because exact opening dates are rarely published. Every date records where the date came from and how confident the estimate is.

<p align="center">
  <img src="docs/img/mocha-1680.jpg" width="80%" alt="Engraving of the port of Mocha in Yemen, 1680">
</p>
<p align="center"><sub>The Yemeni port of Mocha, in an engraving by Olfert Dapper from 1680. Mocha was the center of the world coffee trade in the 1600s and 1700s, which is where the word "mocha" comes from.</sub></p>

## The dataset

The current release (December 4, 2026) lists **271 venues in 27 states**: 232 stores of six chains and 39 independent cafes or small groups. The list is a minimum count of venues that present themselves as Yemeni, not a census of Yemeni community life.

![Map of U.S. Yemeni coffee venues](docs/img/map.png)

| File | What it holds |
|---|---|
| [`data/clean/yemeni_cafes.csv`](data/clean/yemeni_cafes.csv) | The dataset: one row per venue, 27 columns |
| [`data/DATACARD.md`](data/DATACARD.md) | What the data covers, what it leaves out, and its known gaps |
| [`data/CODEBOOK.md`](data/CODEBOOK.md) ([PDF](data/yemeni-coffee-codebook.pdf)) | Every column, its values and how each value is filled |
| [`data/METHODOLOGY.md`](data/METHODOLOGY.md) ([PDF](data/yemeni-coffee-methodology.pdf)) | How the dataset was made, step by step |

Venue locations come from the chains' own store-locator pages, OpenStreetMap and local news. Opening dates come from archived copies of the locator pages in the Internet Archive's Wayback Machine, "now open" stories in local news, and city permit records. No data from Google Maps, Yelp or other commercial map services is stored or published.

## Project built on the dataset

**The Yemeni Coffee Map**

- *Where does the next Yemeni coffee chain open?* A forecast of which metro areas are likely to get their first chain cafe, comparing a hazard model and a boosted-tree model against a simple ranking by Arab ancestry. Neither model clearly beats the simple ranking, and the page reports that null result in full.

The page is at https://maljahmi.github.io/political-data/yemeni-coffee/.

## Replication package

This repository is the replication package for the dataset and the metro-area forecast. It follows the Social Science Data Editors template.

### Overview

Code in `R/`, `_targets.R` and `run_all.R` turns the frozen inputs in `data/raw/` (not shipped), `data/manual/` and `data/clean/` into the dataset (`data/clean/yemeni_cafes.csv`), the metro-area predictors (`data/clean/acs_cbsa_year.csv`), the model results (`output/idea1_*`) and the page files (`site/dist/`). Collection (scraping and API calls) is separate from analysis and is not needed to reproduce the results. Design decisions written before the models were fitted are in [`docs/DESIGN.md`](docs/DESIGN.md). Method choices and their reasons are in [`data/METHODOLOGY.md`](data/METHODOLOGY.md).

### Data availability

All inputs are public. Third-party copies under `data/raw/` are not shipped, because they are other sites' content; `data/raw/MANIFEST.csv` lists every raw file with its source host, retrieval date and SHA-256 hash, and it is the record of when each source was accessed. The shipped files are the hand-entered tables in `data/manual/` and the derived files in `data/clean/` and `output/`.

| Source | Used for | Terms | Accessed | Redistributed here |
|---|---|---|---|---|
| Chain store-locator pages (Haraz, Qamaria, Moka & Co, Qahwah House, Arwa, MOKAFÉ) and Delah Coffee's site | Store names, addresses, status | Public facts; robots.txt checked before every fetch | 2026-11-19 (Delah by hand 2026-11-21) | Derived rows only (`data/clean/locators/`) |
| OpenStreetMap (Overpass API, Nominatim) | 36 venues; geocoding fallback | ODbL 1.0, (c) OpenStreetMap contributors | 2026-11-19 to 2026-11-23 | Derived rows, under the ODbL |
| U.S. Census Bureau geocoder | Coordinates | Public domain | 2026-11-19 to 2026-11-23 | Derived coordinates |
| Census Bureau Data API (ACS 5-year tables, PUMS) | Ancestry and college-enrollment predictors | Public domain; "This product uses the Census Bureau Data API but is not endorsed or certified by the Census Bureau." | 2026-11-20 | Derived metro-year file (`acs_cbsa_year.csv`) |
| Census delineation file, relationship files, 2023 county outlines, 2024 place and state outlines | Metro areas, county and place assignment | Public domain | 2026-11-20 to 2026-11-21 (state and place outlines: 2025-03) | No |
| Internet Archive Wayback Machine | Opening-date bounds | Terms for reuse not checked (see the data card) | 2026-11-20 | Dates only; captures are cited by URL in `output/date_evidence.csv` |
| GDELT DOC 2.0 | Date evidence | Free with citation | 2026-11-20 | Titles and URLs only (`output/gdelt_articles.csv`) |
| Local news, press and trade stories; city, county and state permit and inspection portals | Date evidence, one venue | Public facts; only dates, URLs and venue facts kept | 2026-11-20 to 2026-11-21 (hand checks to 2026-11-23) | Dates and URLs only (`data/manual/`) |

Exact retrieval dates per file are in `data/raw/MANIFEST.csv`. No Google content is stored.

### What is shipped

- `data/clean/`: the venue dataset, the locator tables, the opening dates (`store_dates.csv`) and the metro-year predictors. The venue dataset is under the ODbL 1.0 (see License below).
- `data/manual/`: hand-entered tables (coordinates, status overrides, news and permit dates, closed stores, ownership evidence, ZIP-to-county). Five hand-read Wayback captures of Moka & Co (`data/manual/wayback_browser/*.html`) are not shipped; their transcription is in `captures.csv`.
- `output/`: every table and figure the page uses, the sensitivity run without closed stores, and `session_info.txt`.
- Code (MIT): `R/`, `_targets.R`, `run_all.R`, `scripts/`, `site/`, `tests/`.

### Computational requirements

- R 4.5.2 and the package versions pinned in `renv.lock` (restored by `renv::restore()`). Windows 11 was used; no other system was tested.
- A Census API key in `.Renviron` as `CENSUS_API_KEY`, needed only for collection (`YC_ONLINE=1`). It is never needed to rerun the analysis from the frozen cache.
- Runtime: about 5 minutes for `run_all.R` on a 12-core, 16 GB machine when every target is rebuilt (`tar_make()` about 4 minutes, tests under 1 minute). Peak memory was not measured; 16 GB was enough.
- The random seeds are set in the code (`set.seed()` inside each date draw and bootstrap), and the session's `RNGkind()` and `sessionInfo()` are written to `output/session_info.txt`.

### Run order

1. Collection (optional, documented, not needed to reproduce). `scripts/scrape_locators.R` rebuilds the chain locator tables, and `scripts/gdelt_fetch.R` refetches GDELT. Any fetch needs `YC_ONLINE=1`; without it every fetcher reads the frozen cache and stops with an error for a URL that is not cached. Each fetch appends to `data/raw/MANIFEST.csv`.
2. Analysis. From the project root, with the frozen `data/raw/` in place:

```
Rscript run_all.R
```

   `run_all.R` runs `renv::restore()`, `targets::tar_make()` (unzips the county outlines, rebuilds `data/clean/` and `output/`), the `testthat` tests, and `site/make_site_page.R`, then writes `output/session_info.txt`. A rerun on the same inputs reproduced every `output/idea1_*` file byte for byte, and left `data/clean/` unchanged.
3. Models only, without the frozen cache. The `idea1_*` targets read `data/clean/yemeni_cafes.csv`, `data/clean/acs_cbsa_year.csv` and `data/manual/zip_county.csv`, plus the Census delineation workbook and county outlines. With `YC_ONLINE=1` those two public files are downloaded to `data/raw/`, and `targets::tar_make(names = tidyselect::starts_with("idea1_"))` rebuilds the model outputs. This route has not been tested from an empty `data/raw/`.

### Where each figure and number comes from

| On the page | Target | Output file |
|---|---|---|
| Venue counts, map, by-chain and by-state tables, growth band, downloadable list | `cafes_csv` | `data/clean/yemeni_cafes.csv` |
| Opening-date windows and confidence | `store_dates_csv` | `data/clean/store_dates.csv`, `output/date_evidence.csv` |
| Metro-area predictors | `acs_cbsa_year_csv` | `data/clean/acs_cbsa_year.csv` |
| Backtest scores and the 12 headline comparisons | `idea1_report` | `output/idea1_metrics.csv`, `output/idea1_gaps.csv`, `output/idea1_results.md` |
| Events per window and year | `idea1_report` | `output/idea1_events.csv` |
| "What the models lean on" chart | `idea1_report` | `output/idea1_coefficients.csv`, `output/idea1_shap.png` |
| Calibration charts | `idea1_report` | `output/idea1_calibration.csv`, `output/idea1_calibration_overall.csv`, `output/idea1_calibration.png` |
| Linear-year trend check, any-venue, no-Connecticut and date-scenario variants | `idea1_report` | `output/idea1_sensitivity.csv` |
| Dropping closed stores | `idea1_sensitivity_no_closed_csv` | `output/idea1_sensitivity_no_closed.csv` |
| Draft top 20 | `idea1_report` | `output/idea1_forecast_draft.csv` |
| Page text, numbers and data files | `site/make_site_page.R` | `site/dist/` (not committed), `site/dist/numbers.json` |

The map image in `docs/img/map.png` is a screenshot of the page and is not produced by the pipeline.

### Known limits

- **Dates.** Over half the opening windows are low confidence and none is an exact date. The venue list is a floor, not a census.
- **Intervals.** The bootstrap resamples test rows by metro area without refitting and ignores spatial dependence from the 100 km exposure kernel. Coefficient and metric ranges across date draws are 2.5th to 97.5th percentile ranges, not standard errors.
- **Few events.** The test windows hold about 44 first-store events (31 in 2024 to 2026).
- **Multiple comparisons.** About 55 comparisons are unadjusted, so every better or worse verdict is exploratory. Dropping the 9 closed stores changes 2 of the 48 comparable verdicts (see `data/METHODOLOGY.md`, Section 14).
- **Closed stores** count as exposure permanently, and closures before a chain's first Wayback capture are invisible.
- **Partial and carried data.** 2026 is partial (data to 2026-11-19), and the ACS predictors for 2025 and 2026 carry the 2024 values.
- **Locations.** 8 venues have no map point and use the centroid of the county their ZIP code falls in.

The full list is in `data/METHODOLOGY.md`, Sections 12 and 14.

## License

- **Data** (`data/`): [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/). The dataset includes data from OpenStreetMap, © OpenStreetMap contributors, which is also under the ODbL. Anyone may reuse, share and build on the data, on two conditions. Any public use (a chart, map, article, paper or app) must credit the dataset with the notice below, and a database built from it must keep that notice and stay open under the same license.

  > Contains data from U.S. Yemeni Coffee Venues, © 2026 Mohamed Aljahmi, available under the ODbL.
- **Code**: MIT License; see [`LICENSE`](LICENSE).

In academic work, cite the dataset as: Aljahmi, Mohamed. 2026. *U.S. Yemeni Coffee Venues* (version 2026-12-04). https://github.com/Maljahmi/yemeni-coffee-map. GitHub's "Cite this repository" button gives the same citation in APA and BibTeX.

## Photo credits

- Qahwah House, Oak Creek, Wisconsin: Michael Barera, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), via [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Drexel_Town_Square_May_2026_21_(Qahwah_House).jpg). Resized.
- Yemen Cafe, Hamtramck, Michigan: Cutlass, [CC0](https://creativecommons.org/publicdomain/zero/1.0/), via [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Yemen_Cafe,_Hamtramck,_Michigan,_04-25-2025.jpg). Resized.
- Mocha, 1680: Olfert Dapper, public domain, via [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Mocha_Dapper_1680.jpg).
- Map: from the project page; state outlines from the U.S. Census Bureau.
