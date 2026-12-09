# Yemeni Coffee in America: design brief

Author: Mohamed Aljahmi (Queens College, CUNY). Work is in R. Output goes on his personal website.

## What we are building

One open dataset and one website page.

- **Spine: U.S. Yemeni cafe dataset.** Every Yemeni cafe we can find: name, chain, address, lat/lon, hours, opening date, `date_source`, `date_lower`, `date_upper`, `date_confidence`. Released as CSV + data card + `menadata::yemeni_cafes()`.
- **Page 1 "The Yemeni Coffee Map":**
  - Idea 1, next Yemeni coffee city: CBSA-year discrete-time hazard forecast.

## Design decisions

I wrote these decisions down before fitting the models. Where the analysis departs from them, `data/METHODOLOGY.md` records the change and the reason.

### Spine
- Locations: chain store-locator pages (Haraz, Qahwah House, Arwa, MOKAFÉ, Qamaria, then others), All the Places GeoJSON, and OpenStreetMap.
- All the Places probably has no spiders for the Yemeni chains. Write a custom scraper per chain, and use All the Places for Starbucks/Dunkin' and coverage checks.
- Dates: the first Wayback Machine snapshot listing a store gives `date_upper`, and the last earlier snapshot of the same locator page that does not list the store gives `date_lower`. When no earlier snapshot exists, `date_lower` falls back to the chain's founding date, and `date_confidence` is set to low.
- Local "now open" stories found through the GDELT DOC 2.0 API give point estimates, stored as a window from 60 days before the story's publication date to the publication date, because these stories often run a few weeks after the opening.
- Every store needs both `date_lower` and `date_upper`, so the 100-draw refit in Idea 1 has bounds to sample from. When sources disagree, keep the tightest window that all of them allow and record each source in `date_source`.
- Every date needs a source and a confidence level.
- Deduplicate on geocode plus fuzzy name (`fuzzyjoin`).
- Save raw HTML/JSON with fetch timestamps.
- Google Places may be used only to find place IDs for a coverage check. Never store or publish Places names, addresses, reviews or hours.

### Idea 1
- Unit: CBSA-year, metropolitan CBSAs only (2023 delineation, held fixed). The risk set starts in 2017.
- Outcome: the first store of a tracked chain in the CBSA, with Delah counted as a chain. The first Yemeni venue of any kind, independents included, is a sensitivity check. CBSAs whose only stores are coming soon are censored, not counted as events. (Changed 2026-11-21; see `data/METHODOLOGY.md`.)
- Every predictor is lagged to t−1, with no exceptions:
  - Arab ancestry: ACS B04006 "Other Arab" as a proxy, plus Yemeni ancestry from PUMS ANC1P/ANC2P crosswalked to CBSAs.
  - College enrollment.
  - A spatial-lag exposure term (distance-weighted count of existing cafes).
  - A franchise-network term.
- Models: a hazard logit (`glm` on person-period data) as the main model, with xgboost via `tidymodels` as the challenger, explained with `shapviz`.
- Backtest: rolling-origin, with the final test window trained on data through 2023 and tested on 2024–26.
- Metrics: precision@20, Brier score, AUC and a calibration plot, all compared against a naive baseline that ranks by ancestry alone. If the models don't beat the baseline, the page says so.
- Small-N: report the number of first-cafe events in each test window next to every metric. The headline precision@20, Brier score and AUC pool predictions across all rolling origins, with 95% bootstrap intervals (resampling CBSAs, 1,000 replicates) for each model and for the baseline, so that any gap between a model and the baseline is judged against its uncertainty. The 2024–26 window is reported separately as the out-of-time check, with its event count stated even when the count is too small to support a firm conclusion.
- Date uncertainty: refit across 100 draws of dates within each date's bounds, and also fit an interval-censored discrete-time hazard that sums the likelihood over the years each event could fall in. Bracket the results with all-earliest and all-latest dates. Rebuild the exposure and franchise terms inside each draw from stores dated before t only, and never use coming-soon stores as features.
- Thin early windows: report event counts per test window as a distribution across draws, and pool or drop rolling origins before 2020.
- Publish a dated forecast of the next 20 cities as a GitHub release tag.

### Engineering
- `targets` pipeline, `renv` lockfile and `testthat` tests for data invariants.
- Windows: use `here::here()` and forward slashes, with no hardcoded `C:\` paths. Manage Python with `reticulate::virtualenv_create("yemeni-coffee")` and pin trafilatura and sentence-transformers in `requirements.txt`. Install Rtools only if a package fails to install from a binary.
- A monthly GitHub Actions job that refreshes GDELT and the cafe list, rebuilds the site and commits a dated snapshot. It needs backoff and caching.
