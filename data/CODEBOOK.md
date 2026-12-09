# Codebook: `data/clean/yemeni_cafes.csv`

The file holds 271 rows and 27 columns, written by `write_cafes_csv()` in `R/cafes.R` (column order from `data/cafe_schema.csv`) and read with typed columns by `yemeni_cafes()` in `R/yemeni_cafes.R`. Missing values are empty cells in the CSV. Counts and shares below were computed from the file itself; the method behind each rule is in `data/METHODOLOGY.md`.

## In plain language

Each row is one venue (a single storefront), and the dataset lists U.S. venues that present themselves as Yemeni coffee chains or Yemeni coffeehouses. No row has an exact opening date, because no source gives one. Each row instead carries a window, `date_lower` to `date_upper`, in which the venue opened, plus a source label and a confidence level for that window.

### Row unit

One row is one physical venue, whether open, coming soon or closed. A chain with 30 stores has 30 rows, and a venue that moved would be two rows only if both addresses appear in a source. Rows are not place IDs from any commercial map service.

### ID scheme (`cafe_id`)

The ID is unique across all 271 rows (a test checks this) and is built from the source that created the row:

| Pattern | Rows | Built from |
|---|---|---|
| `arwa_<store id on the locator page>` | 21 | Arwa locator HTML id (for example `arwa_sunnyvale-ca`) |
| `haraz_<state>_<slug of the listed name>` | 71 | Haraz state page and listed store name |
| `moka_co_<slug from the store URL>` | 41 | Moka & Co locator link |
| `mokafe_<street number, street, state slug>` | 10 | MOKAFÉ address |
| `qahwah_house_<slug from the locator URL>` | 27 | Qahwah House locator (a numeric suffix can follow) |
| `qamaria_<city-state slug>` | 57 | Qamaria hand-copied list |
| `delah_<city>-<street slug>` | 7 | Delah Coffee website |
| `audit_<slug>` | 1 | Recall-audit news story (Bilqis Coffee) |
| `osm_node_<id>` or `osm_way_<id>` | 33 and 3 | OpenStreetMap feature type and ID (includes 5 chain stores that the locators lacked) |

Some Haraz, Qamaria and Arwa IDs belong to closed stores read from Wayback captures (for example `haraz_mi_detroit-garfield-st`). An ID stays the same across rebuilds as long as the source keeps the same slug, but an OpenStreetMap ID can change if a volunteer re-creates a feature.

### How to use `date_lower` and `date_upper`

Treat the two dates as bounds on an unobserved event: the venue opened on or after `date_lower` and on or before `date_upper`. Three practical rules follow.

- To count openings by year, assign a venue to a year only when both bounds fall in that year. Otherwise either spread the venue across the years its window covers or, as the Idea 1 model does, draw a date from inside the window many times and report the spread of results.
- Do not use the midpoint as an opening date. A low-confidence window can be many years wide (median 2,514 days), and the lower bound is often a chain founding date or the 2010-01-01 floor rather than evidence about the venue.
- For `coming_soon` rows the window (fetch date to 2027-12-31) is an assumption, not evidence, and for `closed` rows the window dates the opening, not the closure (no closure date exists).

### Internal columns

`needs_verification` and `verification_reason` are internal review flags. The public site copy (`yemeni-coffee-venues.csv`, built by `site/make_site_page.R`) leaves both out (25 columns). In this file `needs_verification` is FALSE for every row and `verification_reason` is empty for every row, because the 19 flagged rows were cleared by hand checks on 2026-11-23.

## Columns, in file order

Types follow `yemeni_cafes()`. "Missing" is the count and share of the 271 rows.

### 1. `cafe_id`
Character, unique, never missing (0). Format in the ID table above. Filled by each locator parser (`R/locators_*.R`), by `scrape_own_site()` and `scrape_audit_added()` for hand-copied rows, by `closed_locator_rows()` for closed stores, and by `shape_osm()` as `osm_<type>_<id>`.

### 2. `name`
Character, missing 0. Name as the source lists it: chain locators often give only a city string (253 distinct values in 271 rows; two rows are named "Richmond, TX"), so use `address`, `city` and `cafe_id` rather than `name` to tell chain stores apart. A hand check replaced one name (`store_overrides.csv`: osm_node_11708133599 became Milyar Coffee).

### 3. `chain`
Character, missing 39 (14.4%; every missing value is a non-chain venue). Values: Haraz 72, Qamaria 57, Moka & Co 42, Qahwah House 30, Arwa 21, MOKAFÉ 10. The value comes from the locator file, or from the name pattern in `osm_chain_of()` for the 5 OpenStreetMap chain rows (Qahwah House 3, Haraz 1, Moka & Co 1). Delah Coffee, Sana'a Cafe and Heyma have no `chain` value.

### 4. `group_type`
Character, missing 0. Rule: `label_group_type()` in `R/cafe_labels.R`. A row with a `chain` is `chain`; otherwise a name matching `^delah|sana.?a|^heyma` is `small_multi_site_group`; every other row is `independent`. Counts: chain 232, small_multi_site_group 21 (Sana'a 12, Delah Coffee 7, Heyma 2), independent 18.

### 5. `venue_type`
Character, missing 0. Values: `cafe` 270, `unclear` 1 (`arwa_austin-tx`, a food truck, by the override in `data/manual/venue_overrides.csv`). `restaurant` never appears, because `label_venue_type()` routes restaurant-tagged OpenStreetMap venues to `data/clean/osm_yemeni_restaurants.csv`, and a test checks that none is in this file.

### 6. `ownership_basis`
Character, missing 0. Values: `self_identified` 168, `not_documented` 72, `osm_cuisine_tag` 19, `name_signal` 12. Rule: `label_ownership()` looks up the chain (or Delah Coffee, or a single venue ID) in `data/manual/ownership_evidence.csv`; otherwise OpenStreetMap tags give `osm_cuisine_tag` (a Yemeni cuisine tag), then `name_signal` (a Yemeni term in the name). All 72 `not_documented` rows are Haraz. The column records how a venue presents itself, and no row documents who owns it.

### 7. `address`
Character, missing 5 (1.8%, all OpenStreetMap rows without an address tag). Street address as listed, in the source's own format (some include city, state and ZIP). Hand checks replaced four values (`store_overrides.csv`).

### 8. `city`
Character, missing 1 (0.4%: `osm_node_14030223449`, Pennsylvania). Listed city; for OpenStreetMap rows without a city tag, the name of the Census place polygon containing the point (`osm_place_of()`), which can differ from the mailing city.

### 9. `state`
Character, two-letter code, missing 0. 27 states: CA 46, NY 41, TX 38, MI 31, IL 23, NC 12, NJ 12, FL 9, PA 8, OH 7, MN 6, VA 6, AZ 5, WI 5, MD 4, GA 3, CT 2, KS 2, KY 2, WA 2, and one each in CO, DE, IN, MA, RI, SC and TN.

### 10. `zip`
Character, five digits with leading zeros kept (read it as text), missing 14 (5.2%: 12 OpenStreetMap rows without a postcode tag and 2 Qahwah House rows). Hand checks supplied some ZIPs for OpenStreetMap rows.

### 11. `lat` and 12. `lon`
Double, WGS84, missing 9 each (3.3%, always together). Range: latitude 25.76 to 47.67, longitude -122.42 to -71.12. Source: the locator's own coordinates, else the Census geocoder, else Nominatim (house-number matches only), else `data/manual/coordinates.csv` (hand-entered, fills gaps only), else the OpenStreetMap point. The 9 rows without a point are 5 open stores (Arwa Naperville, McKinney and Spring, Haraz Cypress, Moka & Co Prosper) and 4 closed stores; each keeps state and ZIP, so a ZIP-to-county table can place it. A test checks that every point lies inside its listed state.

### 13. `hours`
Character, OpenStreetMap `opening_hours` syntax, missing 247 (91.1%). Present for 24 rows: 17 OpenStreetMap rows (the tag, copied unchanged) and 7 Delah Coffee rows (hand-converted from the cafe's own page).

### 14. `hours_raw`
Character, the source's own text, missing 229 (84.5%). Present for 42 rows: 17 OpenStreetMap, 7 Delah, 16 Qahwah House card text and 2 Qamaria "24/7" tags. Eighteen rows have `hours_raw` but no parsed `hours`.

### 15. `status`
Character, missing 0. Values: `open` 246, `coming_soon` 16, `closed` 9. Source: the locator's listing, replaced by `store_overrides.csv` for 4 hand-checked stores (the field accepts only open, closed or coming_soon). `closed` means older Wayback captures list the store and the current locator does not (5 rows), or a hand check found it closed (4 rows: Haraz Astoria, Haraz Syracuse, Qamaria New York, Milyar Coffee). Coming-soon rows are Moka & Co 13 and Qamaria 3.

### 16. `location_source`
Character, missing 0. Values: `store_locator` 166, `store_locator_manual` 56 (Qamaria, hand-copied), `osm` 36, `own_website` 7, `wayback_capture` 5, `news_story` 1.

### 17. `source_url`
Character, missing 0, 63 distinct values. Page the row came from; for closed stores, the last Wayback capture that lists the store; for OpenStreetMap rows, the feature page on openstreetmap.org.

### 18. `fetched_at`
UTC timestamp written as `YYYY-MM-DDTHH:MM:SSZ`, missing 0. Range 2022-10-10T20:38:33Z to 2026-11-21T07:10:00Z. For 222 rows the fetch date is 2026-11-19 (all 166 locator rows and 56 Qamaria rows), 36 rows on 2026-11-20 (OpenStreetMap), 8 on 2026-11-21 (Delah and Bilqis geocode times), and 5 rows (closed stores) carry the time of the last capture that lists them.

### 19. `last_confirmed`
Date, missing 0. Equals the date part of `fetched_at` (`as.Date(fetched_at)` in `build_cafes()`; a test checks this). Seven distinct values.

### 20. `opening_date`
Date, missing 271 (100%). Reserved for a future point estimate; no source supports one, so every row is empty by design.

### 21. `date_lower` and 22. `date_upper`
Date (ISO), missing 0. The earliest and latest plausible opening dates, with `date_lower <= date_upper` for every row (a test checks this). `date_lower` runs from 2010-01-01 (29 rows) to 2026-11-19; `date_upper` runs from 2020-02-28 to 2027-12-31 (16 coming-soon rows). Rule: `combine_store_window()` in `R/dates_combine.R`, then `dedup_stores()` for the one merged row. Window width in days: median 354, mean 1,329, range 3 to 6,168.

### 23. `date_source`
Character, semicolon-separated tokens, missing 0, 20 distinct combinations. Rows containing each token: `wayback` 109, `news_search` 103, `locator_fetch` 89, `chain_founding` 67, `floor_2010` 29, `permit_record` 14, `coming_soon_assumption` 16, `gdelt` 2. The tokens `chain_founding`, `floor_2010`, `locator_fetch` and `coming_soon_assumption` mark fallback bounds, and the other four mark evidence. A fallback token appears only when no evidence window supplies the same date.

### 24. `date_confidence`
Character, missing 0. Values: `low` 139 (51.3%), `medium` 76 (28.0%), `high` 56 (20.7%). Rule in `combine_store_window()`: low for any fallback bound, any window over 365 days, or conflicting sources; high for a window of 90 days or less backed by a Wayback pair, a story with a stated opening day, a permit pair, or a permit bound plus another source; medium otherwise. Median window: high 28 days, medium 60 days, low 2,514 days.

### 25. `date_notes`
Character, missing 246 (90.8%). Twenty-five rows carry one of six notes: coming soon, not yet observed (16); lower bound is the chain founding date, flagged (6: 5 Moka & Co, 1 MOKAFÉ); news window conflicts with other bounds and was dropped (1); news exact date overrides an earlier Wayback listing (1); permit record conflicts with other bounds and was dropped (1).

### 26. `needs_verification` and 27. `verification_reason`
Internal, left out of the public copy. `needs_verification` is logical, FALSE for all 271 rows; `verification_reason` is character, empty for all 271. The source list is `data/manual/verification_flags.csv`, which has no rows.
