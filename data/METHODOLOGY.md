# Methodology: how `yemeni_cafes.csv` was made

This document describes the steps in the order the `targets` pipeline runs them (`_targets.R`). Every number comes from `data/clean/yemeni_cafes.csv` (271 rows) or from the R code and manual files cited. Column definitions are in `data/CODEBOOK.md`.

## In plain language

The pipeline gathers every U.S. venue that presents itself as Yemeni coffee from six chains' own store-locator pages, from one small group's website, from one local news story and from OpenStreetMap. It then gives each venue a map point, removes duplicates, labels each venue, and estimates a window of dates in which the venue opened. The opening windows come mostly from old copies of the chains' own pages on the Internet Archive's Wayback Machine and from local "now open" news stories. The result is a floor of branded and online-listed venues, and it is not a census of Yemeni community life.

## 1. Inclusion rule

A venue counts when a source presents it as Yemeni and it is a coffee, tea or pastry venue. The three kinds of evidence are recorded in `ownership_basis`:

- `self_identified`: the venue's own page presents it as Yemeni (168 rows).
- `osm_cuisine_tag`: an OpenStreetMap volunteer tagged `cuisine=yemeni` (19 rows).
- `name_signal`: only the name carries a Yemeni term such as Sana'a, Mokha, qishr, Adeni or Yemen (12 rows).

A fourth value, `not_documented`, applies to the 72 Haraz rows: the cached Haraz pages do not mention Yemen, and the brand's Yemeni identity rests on press descriptions. The dataset does not establish who owns any venue. For OpenStreetMap features without a chain name, `classify_osm()` in `R/osm.R` requires a Yemeni cuisine tag or name term, and requires `amenity=cafe` or a coffee, tea, cafe, bakery, pastry or dessert cuisine tag. Yemeni restaurants (27) are set aside in `data/clean/osm_yemeni_restaurants.csv` and are not counted here.

## 2. Sources

| Source | Rows | How it was read |
|---|---|---|
| Haraz, Arwa, Moka & Co, Qahwah House and MOKAFÉ locator pages (`location_source = store_locator`) | 166 | One parser per chain in `R/locators_*.R`, run on the cached HTML |
| Qamaria locator widget (`store_locator_manual`) | 56 | Copied by hand in a browser from qamariacoffee.com/cafes, because the widget's data host disallows crawlers in its robots.txt |
| OpenStreetMap (`osm`) | 36 | Overpass API, three U.S.-wide queries (Yemeni cuisine tag, chain names, generic Yemeni coffee words) |
| Delah Coffee's own website (`own_website`) | 7 | Hand-copied from delahcoffee.com/locations into `data/manual/own_site_stores.csv` |
| Closed stores read from Wayback captures (`wayback_capture`) | 5 | `data/manual/closed_stores.csv`, hand-reviewed |
| Local news story (`news_story`) | 1 | Bilqis Coffee, from the recall audit (`data/manual/audit_added_stores.csv`) |

The chains are Haraz (72 rows), Qamaria (57), Moka & Co (42), Qahwah House (30), Arwa (21) and MOKAFÉ (10). All the Places lists no spider for any of these chains, so no All the Places row is in this dataset. Of the 36 OpenStreetMap rows, 5 are chain stores that the locators lacked (Qahwah House 3, Haraz 1, Moka & Co 1) and 31 are non-chain venues.

## 3. Fetching rules

`fetch_cached()` in `R/fetch.R` is the only network entry point for scrapers.

- **Robots.txt.** Before every new fetch the function checks the site's robots.txt for the project's user agent (`yemeni-coffee-research/0.1 (academic dataset)`) and stops if the path is disallowed. Two documented exceptions exist, Nominatim and the Overpass API, whose robots.txt files disallow all crawlers while their published usage policies allow light programmatic use. Nominatim is limited to about one request per second and Overpass to one request per 10 seconds, with every response cached. Qamaria's data host (`api.storepoint.co`) was never fetched.
- **Rate limit and backoff.** One request per 5 seconds per host by default, and up to three tries with a wait of 5 times 2 to the power of the try number, in seconds.
- **Raw files with timestamps.** Each response is saved under `data/raw/<source>/` as `<url slug>_<UTC timestamp>.<ext>` before any parsing, and the files are not in git. Each fetch also appends one row (source host, file, retrieval date and SHA-256 hash) to `data/raw/MANIFEST.csv`, which is in git.
- **Offline by default.** The function reads the newest cached file of any age and stops with an error when a URL is not cached. It goes to the network only when the environment variable `YC_ONLINE=1` is set, and then it reuses a cached file while it is younger than a limit set per source: 1 day for locator pages, 30 days for GDELT, permit and Wayback listings, 365 days for geocoder answers, and never expiring for Wayback captures, OpenStreetMap and Census responses. Collection (the scrapers in `scripts/scrape_locators.R` and `scripts/gdelt_fetch.R`, and any fetch with `YC_ONLINE=1`) is separate from analysis, and `tar_make()` reproduces every output from the frozen files.
- **Hand reading.** Pages that a program may not fetch, or that need JavaScript, were read in a browser as an ordinary visit and copied by hand. Every such check is logged in `data/manual/location_checks.csv` (48 rows).
- **Google.** No Google Places or Google Maps content is stored or published. A test scans every text column for Google markers (Section 11).

## 4. Cleaning and geocoding

`combine_locators()` (`R/combine_locators.R`) stacks the locator files, keeps 15 shared columns, and applies two hand-maintained tables: `data/manual/coordinates.csv` (8 rows, fills missing coordinates only) and `data/manual/store_overrides.csv` (17 rows, may replace only `status`, `name`, `address`, `city` and `zip` after a hand check). Addresses without coordinates are geocoded by the Census geocoder (`Public_AR_Current` benchmark), and Nominatim is the fallback, accepting only matches that include a house number (`R/geocode.R`). OpenStreetMap rows take their state from the Census state polygon and a missing city from the Census place polygon (`osm_place_of()`). After these steps 9 rows still have no point: 5 open stores and 4 closed stores.

## 5. OpenStreetMap

The three queries returned 141 features, and `build_osm()` removed 27 restaurants, 7 names with no Yemeni signal, 1 unnamed feature, 2 features hand-excluded on 2026-11-23 (an Arwa node in Minneapolis and a Haraz node in Louisville, neither listed on the chain's own pages), and 67 features that duplicate a locator store or another OpenStreetMap feature, which left 37 rows. A feature matches a locator store when it lies within 300 m of a same-chain store, or within 150 m of any other row with a name similarity of at least 0.8 (Jaro-Winkler) or within 30 m. Three more duplicates were confirmed by hand. The final pass in Section 7 merged one more, giving 36.

## 6. Labeling

`R/cafe_labels.R` assigns three labels with one rule each.

- **`group_type`.** A row with a chain is `chain` (232). Other rows whose name matches `^delah|sana.?a|^heyma` are `small_multi_site_group` (21), and the rest are `independent` (18).
- **`venue_type`.** The source category decides: chain, own-website, news and Wayback rows are `cafe`, and OpenStreetMap rows follow `amenity` and then cuisine tags. A name that contradicts the source category makes the row `unclear`. One manual override exists (`arwa_austin-tx`, a food truck). The file holds 270 `cafe` rows and 1 `unclear` row.
- **`ownership_basis`.** Looked up by chain in `data/manual/ownership_evidence.csv` (checked on the chains' cached pages), then from OpenStreetMap tags (Section 1).

## 7. Deduplication

`dedup_stores()` (`R/dedup.R`) runs once over all rows from every source and writes each merge to `output/dedup_merges.csv`. Three rules apply, with the thresholds `dedup_max_m = 150` and `dedup_min_sim = 0.85`:

1. Two rows of the same chain within 150 m merge, whatever their names.
2. Two rows with no chain within 150 m merge when their normalized names have a Jaro-Winkler similarity of at least 0.85 (distance by `fuzzyjoin::geo_inner_join`; the name normalization removes accents and apostrophes and drops generic words such as coffee, cafe, house and yemeni).
3. A row without coordinates merges with a same-chain row in the same state that has the same city and ZIP or the same street, unless the house numbers differ.

Rows of different chains never merge, even when close together. In a merge the row from the more authoritative source is kept (locator, then hand-copied list, own website, news story, OpenStreetMap), missing address, city, ZIP and coordinates are filled from the dropped row, and the two date windows are intersected. The pass merged one pair, the Haraz Sterling, VA store. The input had 272 rows and the output has 271.

## 8. Closed and coming-soon status

`status` is `open`, `coming_soon` or `closed` (246, 16 and 9 rows). Coming-soon rows are Moka & Co 13 and Qamaria 3, as the locators list them. Five closed rows were found by scanning every cached Wayback capture of a chain's locator page for street addresses that no current row matches (`wb_closed_candidates()`, output in `output/closed_store_candidates.csv`) and reading each candidate by hand. A store qualifies when several earlier captures list it as open and every later usable capture and the current page omit it, so a closure is inferred from absence and a store that moved or changed its name would look closed. Four more rows were set to closed after hand checks on 2026-11-23 (Haraz Astoria, Haraz Syracuse, Qamaria New York, Milyar Coffee), and two Qamaria rows were set to open. No closure date is recorded.

## 9. Opening-date windows

Every row has `date_lower`, `date_upper`, `date_source` and `date_confidence`. The window starts from a baseline of the chain's founding date (or 2010-01-01 for non-chain venues) to the fetch date, and evidence narrows it.

**Wayback first-listing rule** (`R/dates_wayback.R`). The CDX index lists captures of each chain's locator page (status 200, collapsed by content digest), and each capture is fetched in its raw form. A store is matched to a capture by its street number plus the first street word of four letters or more. The first capture that lists the store gives `date_upper`, and the last earlier complete capture that does not list it gives `date_lower`. A capture counts only if it lists at least one store and at least 80% as many stores as the fullest earlier capture, and Haraz's single-state pages never count as proof of absence. The five Moka & Co captures that a plain fetch could not read were transcribed from a browser into `data/manual/wayback_browser/`.

**GDELT** (`R/dates_gdelt.R`). Queries to the DOC 2.0 API (English, U.S. sources, 250-article cap per call, yearly windows split by quarter when the cap is reached) look for "now open" headlines. A headline with an opening word that names a chain and a city unique to one store, or an independent's name, gives a window from 60 days before to the day GDELT first saw the story, because stories often run a few weeks after an opening. Matching uses headlines only. GDELT dated 2 rows (both with Wayback), and it never dated a row alone. The 34 jobs listed in `output/gdelt_failed_jobs.csv` were blocked by the server (HTTP 429) and have not been retried.

**News stories** (`R/dates_news.R`). Local news, press and trade stories were searched for 194 store IDs (`news_searched.csv`, of which 192 are still in the dataset) and 127 accepted story rows were recorded without article text (`news_dates.csv`). The window depends on the evidence type:

| Evidence type | Story rows | Window |
|---|---|---|
| `exact_date` | 28 | stated opening day, plus or minus 14 days |
| `month_only` | 19 | the stated month |
| `published_only` | 22 | 60 days before the publication date to that date |
| `range` | 6 | the stated range |
| `coming_soon` | 45 | lower bound only: the publication date |
| `open_by` | 7 | upper bound only: the publication date |

A store with several stories takes the tightest range they allow, and an exact story wins when stories disagree.

**Permits** (`R/dates_permits.R`). Official open-data portals (New York City, New York State, San Francisco, Chicago, King County, Alameda County and one Florida file) were searched for 15 stores; 14 got a bound from a record that matches both name and house number (`permit_dates.csv`, 18 rows; 8 lower and 10 upper bounds). A pre-permit or license record gives a lower bound and a first routine inspection gives an upper bound.

**Fallbacks.** With no earlier capture, `date_lower` is the chain's founding date from `data/manual/chain_founding.csv`: Haraz 2020-01-01, Qamaria 2020-01-01, Arwa 2022-01-01, Qahwah House 2017-01-01, MOKAFÉ 2017-01-01 (a placeholder) and Moka & Co 2023-12-01 (a lower-bound proxy, because a store opened in December 2023, earlier than press reports of the brand). With no capture that lists the store, `date_upper` is the fetch date (`locator_fetch`). Non-chain venues with no evidence get 2010-01-01 as a floor (`floor_2010`), and coming-soon stores get the fetch date to 2027-12-31.

**Combining** (`combine_store_window()` in `R/dates_combine.R`). The window is the intersection of all bounds, and every contributing source is named in `date_source`. A conflict is resolved in this order: a story dated before the founding date replaces that date; a conflicting permit window is dropped; a conflicting news window is dropped, except that a story with an exact day overrides an earlier Wayback listing (a locator can list a store before it opens); then a conflicting GDELT window is dropped. Each drop is written to `date_notes`.

**Confidence.** `high`: a window of 90 days or less backed by a Wayback pair, by a GDELT story that agrees with Wayback, by a news story with an exact day, by a pair of permit records, or by a permit bound together with another source. `medium`: a window of 365 days or less. `low`: any fallback bound, any window over 365 days, or conflicting sources.

| Confidence | Rows | Open | Closed | Coming soon |
|---|---|---|---|---|
| high | 56 | 56 | 0 | 0 |
| medium | 76 | 74 | 2 | 0 |
| low | 139 | 116 | 7 | 16 |

Rows crediting each evidence source in `date_source`: Wayback 109, news 103, permit records 14 and GDELT 2.

## 10. Manual overrides and hand checks

The 19 rows that a reviewer flagged were checked by hand on 2026-11-23 against non-Google evidence only (the chains' and cafes' own sites, news stories, and manual views of delivery apps, cited by site). The checks changed 4 statuses to closed, 2 to open, several names, addresses and ZIPs (`store_overrides.csv`), and removed 2 OpenStreetMap rows (`osm_excluded.csv`). Afterward `data/manual/verification_flags.csv` has no rows, so `needs_verification` is FALSE everywhere. A recall audit on 2026-11-21 made 51 requests (cap 150) to approved news hosts after robots.txt checks and added one venue.

## 11. Tests that guard the data

| Test file | What it checks |
|---|---|
| `test-cafes.R` | Columns match the schema; `cafe_id` unique and never missing; coordinates inside the U.S. bounding box and inside the listed state; both dates present with `date_lower <= date_upper`; allowed values for status, source and the three labels; no restaurants; `last_confirmed` equals the fetch date; no Google content in any text column; merge file agrees with the table; `yemeni_cafes()` returns typed columns |
| `test-locators-<chain>.R` (6 files) | Each parser's columns, ID uniqueness and prefix, required fields, valid coordinates, and row count (equal to the count shown on the page for five chains, and 56 for Qamaria) |
| `test-osm.R` | OpenStreetMap IDs unique, coordinates and states valid, no row within 300 m of a same-chain locator store, no Google-derived fields, restaurants kept out |
| `test-labels.R` | Venue-type, group-type, ownership and verification rules |
| `test-dedup.R` | The three merge rules, the veto on different house numbers, no merge across chains, intersected windows and source credit |
| `test-dates.R` | Wayback pair, founding-date fallback, GDELT 60-day window, conflict dropping, coming-soon window, every store has a window, every bound traces to evidence |
| `test-news.R` | Window rule per evidence type, allowed types, HTTPS sources, publication dates not after the search date, no Google content, news file agrees with the table |
| `test-permits.R` | Records hold only IDs, dates, URLs and notes; window and confidence rules; conflict dropping |
| `test-closed.R` | Closed-store keys, the five closed rows, the ZIP-to-county table, and coming-soon stores never counted as events |
| `test-hand-checks.R`, `test-location-fixes.R`, `test-coord-fixes.R`, `test-audit.R` | Every override and manual coordinate is applied, check logs use allowed sources, and the audit stayed within its request cap |

## 12. Known limits and coverage gaps

- **Dates are the weakest part.** 139 of 271 windows (51%) are low confidence, with a median width of 2,514 days, and only 56 (21%) are high confidence. Of the 139, 64 rest on no evidence at all (40 on the founding date and 24 independents on the 2010 floor) and 16 are coming-soon assumptions. The founding dates come from press reports, and a Wayback listing can precede an opening (documented for Haraz Plano and Arwa Bolingbrook).
- **No exact opening dates, and no closure dates.** `opening_date` is empty for all rows.
- **Coverage is a floor.** The 39 non-chain venues come from OpenStreetMap (31), Delah's own site (7) and one news story (1). California holds 26 of the 39 and Michigan holds none, although Michigan has 31 rows, all chain stores. The recall audit found few venues in approved sources, and Buffalo, Visalia and Paterson had no readable source, so those places have no evidence rather than complete coverage.
- **Survivorship.** The list is a point-in-time snapshot (fetched mostly on 2026-11-19), so closures are undercounted, and a store that opened and closed between two captures is invisible.
- **Qamaria completeness.** The hand-copied list used 64 searches, and a store far from every search center could be missing.
- **Hours and ownership.** Hours exist for 24 rows (8.9%), and no row documents an owner.
- **Missing fields.** 9 rows have no map point, 14 no ZIP, 5 no address and 1 no city.
- **Arab ancestry is measured indirectly (a limit of the models, not of the venue list).** The census race question has no Arab or Middle Eastern category, so most Arab Americans are counted as White, and race data cannot identify them. The models instead use the American Community Survey's open-ended ancestry question (“What is this person’s ancestry or ethnic origin?”), where people write in an origin that the Census Bureau then codes. The baseline and the main ancestry input come from table B04006, line 015, “Other Arab”. The published tables have no separate Yemeni line, so Yemeni ancestry is folded into “Other Arab” together with other smaller Arab groups, and a metro area can rank high because of a group other than Yemenis. The separate Yemeni input comes from the sample microdata (ancestry code 435 in `ANC1P` or `ANC2P`). This measure has four weaknesses:
  - **Self-identification undercounts.** Many people of Arab origin write “American”, leave the question blank or list only one ancestry, so the counts are a floor, not a total.
  - **Sampling error is large in small metro areas.** The margins of error are stored (`arab_other_moe`), but the models use only the point estimates.
  - **“Other Arab” mixes groups.** The baseline therefore measures a broad Arab presence rather than a Yemeni community specifically.
  - **The federal category is changing.** In 2024 the Office of Management and Budget revised the federal race and ethnicity standards to add a Middle Eastern or North African category, which federal surveys are still phasing in. Later data may measure this population directly and change the baseline.

## 13. Models and design decisions

These choices were fixed in `docs/DESIGN.md` before the models were fitted, except where noted.

**Outcome and risk set.** The outcome is the first store of a tracked chain (Delah counted as a chain) in a metropolitan CBSA; the first Yemeni venue of any kind is a sensitivity check. The first design used the first venue of any kind, but the 2010 floor for independents and the minimum of uniform date draws pushed first-venue dates in large metros toward 2010, and the number of possible first venues correlated with Other Arab ancestry (Spearman 0.59), so the dating error tracked the main predictor. The risk set is the metropolitan CBSAs of the 2023 delineation, held fixed, from 2017; all events fall in metro CBSAs and the ACS predictors start at end year 2012. A CBSA whose only stores are coming soon stays in the panel through 2025 as a non-event and loses its 2026 row, because the announcement date is unknown.

**Predictors.** Every predictor is lagged to year t-1. They are Other Arab ancestry (table B04006), Yemeni ancestry from PUMS (`ANC1P` or `ANC2P` equal to 435), college enrollment, a distance-weighted exposure term (exponential decay with a 100 km scale, `log1p` of the sum over stores dated before January 1 of the year) and a franchise term (the number of distinct tracked chains with a store within 300 km). Exposure and franchise terms are rebuilt inside each date draw from stores dated before t, and never from coming-soon stores, so they cannot leak. No population control is added; a population-only ranking is reported instead.

**Census inputs.** ACS 5-year estimates use the window end year as t, with county tables for end years 2012 to 2024 and Yemeni PUMS for 2016 to 2024; the 2024 window is carried forward for 2025 and 2026 and flagged (`carried_forward`). County tables are summed to the 2023 CBSA delineation. Connecticut's counties changed in 2022, so its pre-2022 data are allocated to the new planning regions by population and flagged `ct_approx`; a sensitivity run drops them. PUMS records are weighted with person and replicate weights and split across CBSAs by the tract-population shares of each PUMA, using each record's own PUMA vintage. A zero-sample Yemeni cell has a replicate-weight margin of error of zero, which would claim certainty, so those cells use 3 times the mean person weight of that year's Yemeni sample (`yemeni_moe_imputed`); the factor of 3 is my choice and not a Census convention. The models use point estimates only.

**Models and tuning.** The main model is a hazard logit (`glm` on the person-period panel). The challenger is boosted trees through `parsnip` and xgboost with 150 trees, depth 2 and a learning rate of 0.05. The design asked for a minimum node size of 5, but xgboost applies the minimum to summed hessian, which is about 0.005 per row at this event rate, so the code uses 1. Nothing was tuned. Four baselines and sensitivities are scored beside the two models: a ranking by Other Arab ancestry (the baseline), a ranking by population, a constant hazard (for the Brier skill score) and a hazard logit with a linear year term (not a locked model; it improves out-of-time Brier because every model without a trend under-predicts in 2024 to 2026). An interval-censored discrete-time hazard sums its likelihood over the years each opening could fall in, so it needs no imputed dates. It is leak-free at each origin, which discards most no-event information, so its 2020 and 2021 origins (1 and 2 complete intervals) fall back to a ridge fit, and it is scored only out of time on its own all-latest feature grid. Its lower bounds come from stores found later, a mild look-ahead.

**Dates, origins and windows.** Dates are drawn uniformly inside each store's window, 100 times, and the whole fit is repeated per draw; all-earliest, all-latest and window-midpoint assignments are run beside them. These three scenarios are not bounds on the result. The rolling origins are 2020 to 2023, with test years 2021, 2022, 2023 and then 2024 to 2026 for the model frozen at 2023; origins before 2020 are dropped because the draws give about 1 to 5 events a year then, against about 30 a year in 2024 to 2026. The headline pools all origins, and 2024 to 2026 is the out-of-time check. 2024 to 2025 is repeated because 2026 is a partial year.

**Verdicts.** Metrics are precision at 20, Brier score, AUC and a Brier skill score, each compared with the baseline on the same bootstrap replicate. A gap counts as better or worse only when the interval end nearest zero clears zero by 2 Monte Carlo standard errors (found by resampling the date draws, or the replicates for the single-assignment scenarios); otherwise it is "not distinguishable" and is marked `borderline`. The rule was added after two verdicts flipped when the 1,000 replicates were split in half.

**Dating and sourcing rules.** The rules for chain founding dates, fallback windows, news evidence, permit records, precedence among sources and confidence levels are in Section 9. Founding dates come from press reports, one conservative date per chain. A story whose date precedes a founding date replaces it. Grand-opening dates are not used when a soft-opening day or month is stated. A news story counts only when it names the same cafe and the same city or street, and summary-only matches are excluded. News sources are local news, press releases, trade outlets, one professional journalist's newsletter and two local food blogs; reposts, personal blogs, listing pages and pages that could not be read do not count. Permit and inspection dates are read as follows: a pre-permit, license or pre-opening inspection, a permit issue date and a business start registration are lower bounds, and a first routine inspection or a complaint inspection of an operating cafe is an upper bound; a record counts only when business name and house number both match. NYC issues a new permit ID after an owner change, so a permit window that contradicts another bound is dropped.

**Locations.** Chain map pins count as a coordinate source for three stores (Arwa Naperville, Haraz Cypress, Moka & Co Prosper) where OpenStreetMap has no address-level match; only the numeric coordinates were copied and each point was viewed on openstreetmap.org. Stores whose coordinates cannot be found stay unplaced (Arwa McKinney and Arwa Spring keep city and ZIP only). Where a chain's own page and a news story disagree on an address, the chain's page decides. Coming-soon status follows the chain's own widget on the check date, and disagreements with news stories are reported, not resolved. Delah Coffee's own website lists seven cafes, and all seven were added so that the list has no known gap. Qamaria's widget was read in a browser with 64 searches centered on U.S. metros; the last 10 searches added 2 isolated stores, so a store far from every search center could be missing.

**Source decisions.** Google Maps, Google Places, Yelp, Instagram and Facebook are not sources. Nominatim and the Overpass API are used under their usage policies although their robots.txt files disallow crawlers, at one request per second and one per 10 seconds with every response cached. Qamaria's data host disallows all crawlers and was never fetched. The Census Bureau geocoder is the first geocoder because it is free, public and built for U.S. addresses. The venue type rule, the "presented as Yemeni" inclusion rule and the group labels are in Sections 1 and 6.

## 14. Statistical limits

- **Bootstrap.** The bootstrap resamples CBSAs and rescores fixed predictions on the test rows without refitting, so estimation variance is not in the intervals. It also ignores spatial dependence between neighboring CBSAs created by the 100 km exposure kernel, so the intervals are too narrow to that extent.
- **Few events.** The test windows hold about 44 first-store events (41 to 47 across date draws) for 2021 to 2026 and 31 (27 to 35) for 2024 to 2026. Training windows hold a median of 8 to 21 events against 6 parameters in the hazard logit, so its coefficients are unstable, and no ridge or Firth sensitivity run was done.
- **Ranges are not standard errors.** Coefficient and metric ranges across date draws are the 2.5th to 97.5th percentile of 100 draws. They describe the effect of date uncertainty and are not standard errors or confidence intervals.
- **Multiple comparisons.** About 55 model, metric, window and variant comparisons against the baseline are reported without adjustment, so a few "better" verdicts are expected by chance. Every better or worse verdict is exploratory.
- **Closed stores.** Closed stores count as existing for the exposure and franchise terms in every year after they opened, because no closing dates exist, and a closure before the first Wayback capture of a chain's page is invisible. The data hold 9 closed rows (8 of them are cafes that enter the models). `output/idea1_sensitivity_no_closed.csv` reruns the main comparison with all 9 dropped, which also removes the one first-store event that a closed store supplied (43 events in 2021 to 2026 instead of 44). Of the 48 model, metric and window comparisons that both runs report, 46 keep their verdict. In the 2024 to 2025 window the population-only ranking's AUC gap moves from "worse than baseline" to borderline, and the hazard logit's Brier gap moves from borderline to "better than baseline". The verdict for that Brier gap therefore depends on whether closed stores are counted as exposure.
- **Partial years and carried values.** 2026 is a partial year (data to 2026-11-19) and its hazard is not rescaled. ACS predictors for 2025 and 2026 carry the 2024 window forward.
- **Venues without a map point.** 8 venues used in the models have no coordinates and are placed at the centroid of the county their ZIP code falls in (`data/manual/zip_county.csv`), which assigns them to a CBSA but misstates their distance to every other store.
