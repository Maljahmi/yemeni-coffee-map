# Forecast for 2027: which metro areas get their first Yemeni chain cafe

This folder is a frozen forecast, written down before the outcome is known so that it can be scored fairly later. It lists 333 U.S. metropolitan areas that had no cafe of a tracked Yemeni chain at the data cutoff, ranked three ways for the chance that the first one opens during calendar year 2027.

Built on 2026-12-21. The tag that publishes this folder must be created before 2027-01-01, and the date of the tag is the date of the forecast.

## The result in plain language

Neither of the two models is shown to beat a plain ranking by Other Arab ancestry. In the backtest (trained on earlier years, tested on 2021 to 2026), the ancestry ranking put 20.8% of its top-20 slots on areas that did get a first chain cafe that year, the hazard logit 20.0% and the boosted trees 18.3%, and every pooled gap to the ancestry ranking (on top-20 precision, Brier score and AUC) has a 95% interval that includes zero. In the out-of-time window (trained through 2023, tested on 2024 to 2026) the three were at 31.7%, 31.7% and 30.0% with about 31 first-cafe events, and no gap meets the project's verdict rule for better or worse than the baseline (the hazard logit's Brier gap is borderline). A linear-year version of the logit, which is not one of the locked models, did beat the baseline on 2024 to 2026 Brier score, which points to the missing time trend and not to better predictors. The page and the replication package report this null in full. The forecast below is therefore a list of candidates, not a list the models have been shown to get right.

## Data cutoff

The cafe list is the November 2026 snapshot: store pages were fetched from 2026-11-19 to 2026-11-21 (most on 2026-11-19), and the latest record is dated 2026-11-21. It holds 271 venues, 246 open, 9 closed and 16 coming soon. Five closed rows were found from older archive captures, and six statuses were changed by hand checks on 2026-11-23 (data/METHODOLOGY.md, Section 8), so a few rows carry older dates than the snapshot. A first chain cafe that opened between 2026-11-22 and 2026-12-31 is not in the data, and the scoring rule below handles that case. No new scraping was done for this release.

Frozen inputs (SHA-256):

| File | SHA-256 |
|---|---|
| `data/clean/yemeni_cafes.csv` | `eb840bcad4dffbef389e9278096604b7fd93e16f1358b13dd537ea4d0042488a` |
| `data/clean/acs_cbsa_year.csv` | `70c75712fe9c6662ce470f834e65f3fb15033efa2d5e32778cca216ff29e5575` |
| `data/manual/zip_county.csv` | `e9c9f7898522dbb86afcadf6eee288f03a46b1f33c6a370f6233bd20fcef0945` |

The venue file was last changed in commit `6761ab9` (first public release). The model code is `R/model_run.R`, `R/model_fit.R`, `R/model_panel.R`, `R/model_geo.R` and `R/model_report.R` at the tagged commit, which also adds this folder and the two scripts named below.

## Files

| File | Contents |
|---|---|
| `forecast_2027_all_areas.csv` | All 333 areas: CBSA code and name, hazard-logit score and rank, boosted-trees score and rank, the Other Arab ancestry count and its rank (the baseline), the share of the 100 date draws in which the area is in each model's top 20, a Connecticut flag, a coming-soon flag and the number of open independent venues already in the area |
| `forecast_2027_top20_by_method.csv` | The top 20 for the hazard logit, the boosted trees and the ancestry baseline |
| `tracked_chains.csv` | The seven chains whose first store counts as the outcome |
| `SHA256SUMS.txt` | Checksums of every file in this folder |

The scripts are `scripts/idea1_forecast_2027.R` (rebuilds these files) and `scripts/score_forecast_2027.R` (scores them in 2028); their checksums are in `SHA256SUMS.txt`, with the two Census geography files the scoring needs.

## What the scores mean

Each area with no tracked-chain cafe is scored once a year for how likely its first one is to open that year, using only what was known the year before: Other Arab and Yemeni ancestry, college enrollment, how many Yemeni cafes already exist nearby and how many different chains operate within 300 km. The score is the mean across 100 draws of the uncertain store opening dates, from models fitted on 2017 to 2026. The ranks use the unrounded mean scores, with ties broken by order, and the share column says how stable an area's place in the top 20 is across date draws.

- Read the scores as a ranking. The models under-predict the yearly first-cafe rate (in 2024 to 2026 the mean predicted hazard was well below the observed rate), so a score of 0.29 is not a 29% chance.
- The outcome is a first store of a tracked chain (Arwa, Delah, Haraz, Moka & Co, MOKAFÉ, Qahwah House, Qamaria). It says little about independent cafes, and it depends on franchise strategy and real estate as much as on who lives in the area.
- Other Arab ancestry (census table B04006) counts all smaller Arab groups, so an area can rank high for a reason other than Yemeni residents.
- Coming-soon stores are never used as a predictor.
- The 2027 predictors use the 2024 ACS window carried forward, because later windows were not in the frozen inputs. Every predictor is lagged to the year before, and the exposure and franchise terms use only stores dated before January 1, 2027.

## Things to know about specific areas

- No listed area has an open or closed store of a tracked chain in `data/clean/yemeni_cafes.csv`. This was checked on all 333 areas by the geography code and, for the top-20 areas of each method, by city name.
- Two areas in the top 20 of both models have a coming-soon chain store in the November 2026 data: Bridgeport-Stamford-Danbury, CT (Moka & Co Stamford) and Dayton-Kettering-Beavercreek, OH (Moka & Co Dayton). The models do not use that fact, so if those stores open in 2027 they will count as hits. Dayton is also in the baseline top 20 but Bridgeport (baseline rank 26) is not, so Bridgeport can add a hit for the models only. The scoring reports hits, and the model-against-baseline comparison, with and without such areas.
- Two areas in the hazard-logit top 20 (and in the baseline top 20) already have an open independent Yemeni venue, which the outcome does not count: Kiryas Joel-Poughkeepsie-Newburgh, NY and Harrisburg-Carlisle, PA.
- Three hazard-logit top-20 areas are in Connecticut (Hartford, Bridgeport and Waterbury-Shelton), where years before 2022 in the training data rest on allocated county data. The flag marks them.
- Closed stores count as existing, because no closing dates exist.

## Scoring rule, fixed before any 2027 outcome

**What counts as a first chain cafe.** A store counts when it is a cafe (venue type `cafe`) of one of the chains in `tracked_chains.csv`, its status is open or closed (it opened), and it sits in the area under the 2023 metropolitan delineation, using the same geography code as the models. An area scores a hit when its earliest counted store opens between 2027-01-01 and 2027-12-31. An area whose earliest store opened on or before 2026-12-31 is "opened before 2027", which covers stores that opened between the cutoff and New Year's Day and stores the first snapshot missed. Such an area is not a hit, it stays in each top 20 as a non-hit, and it is listed in the output. A coming-soon store counts only after the later file lists it as open.

**When it is scored.** The primary scoring uses a cafe file in the same schema as `data/clean/yemeni_cafes.csv`, built from current locator pages fetched from 2028-03-31 to 2028-06-30, so that locator pages and news have caught up with 2027. The file is committed and its SHA-256 recorded before the script is run, and the script stops unless at least 80% of the open and coming-soon chain rows carry a fetch date in that window and all seven chains are present under the same labels (a renamed chain needs a published alias rule first). Every store in a scored area that is new since the snapshot is dated by the same source search (Wayback first listing, local news, permits), done without looking at the forecast ranks. The script runs once, and its output is published as the result. Later rescoring is allowed but is reported as an update, and it does not replace the primary score. Tracked stores without a map point or a ZIP-county match stop the script and must be geocoded first.

**Metrics.** The primary metric is the number of hits among the top 20 of each of three lists: the hazard logit, the boosted trees and the ancestry baseline (rank 1 to 20 in `forecast_2027_all_areas.csv`; no ties cross the cutoff). The headline number is the median across the 100 date draws, shown with its range and with the certain and possible bounds. The script also reports, as context, the number of first-cafe events in the whole risk set, the number expected from a random top 20 (20 times the events divided by 333), the area-level AUC of each score, and the hits with announced (coming-soon) areas set aside.

Each model is compared with the baseline by the areas that are in one top 20 only: the script counts hits found only by the model and hits found only by the baseline and reports a two-sided exact sign test, with a Holm adjustment for the two comparisons (logit against baseline, trees against baseline). For this test an area is a hit when its first counted store falls in 2027 in at least half of the date draws. The lists overlap heavily (12 areas shared by the logit and the baseline, 10 by the trees and the baseline), so only 8 and 10 areas are exclusive to each model, and the test cannot reach p below 0.05 unless the model finds at least 6 hits to the baseline's 0 among those areas (7 to 1 gives p = 0.07). The test therefore has very little power at this event count, and failing it is not evidence that a model equals the baseline. The page will call a model better than the baseline only if p is below 0.05 and the model finds more hits, worse only if p is below 0.05 and the baseline finds more, and otherwise "not distinguishable". With about 7 to 14 first-cafe events a year (medians across date draws; yearly ranges run from 4 to 17.5, and the 7 is the partial year 2026), a gap of a few hits in the headline counts is not evidence either way.

**Uncertain opening dates.** Every store in the later file has a window (`date_lower`, `date_upper`), or an exact `opening_date` that replaces the window. None of the 333 areas had a counted store at the snapshot, so a window that reaches back before 2026-11-19 is cut at that date when its upper bound is on or after it; a store whose whole window is earlier is kept as an opening before 2027, which covers stores the snapshot missed. Without this cut, a founding-date window would make a real 2027 opening count as a miss. The script then draws one date uniformly inside each window, the same way the models do, repeats this 100 times with seeds 2028 to 2127, and reports the median number of hits with the 2.5th and 97.5th percentiles across draws. It also reports two bounds: hits that are certain (the earliest possible and the latest possible first-store date both fall inside 2027) and hits that are possible (the window of the first store overlaps 2027). All three are shown.

**New chains.** The chain list is fixed at the seven chains above. A store of a chain not on that list does not count in the primary score. A second run counts any chain label that the later file gives, and it is labeled a sensitivity result. A new brand therefore changes the sensitivity run only.

**What is not scored.** Brier score and calibration are not scored, because the hazards are not probabilities (see above), and nothing is refit.

## Reproduce

From the repository root, with the raw Census geography files in `data/raw` (or `RAW_DIR` set):

```
Rscript scripts/idea1_forecast_2027.R
Rscript scripts/score_forecast_2027.R LATER_CAFES.csv
```

The first command rebuilds the three CSV files in this folder from the frozen inputs and the seeds `1000 + d` for date draw d (1 to 100) and `d` for the boosted trees; on the build date (2026-12-21) it reproduced the draft top 20 and all 333 scores exactly. The second command scores a later file in the same schema as `data/clean/yemeni_cafes.csv`. Its tests use only made-up rows and are in `tests/testthat/test-forecast-score.R`.
