# Site page generator

Builds the data files and the page for "The Yemeni Coffee Map" (Idea 1) on Mohamed Aljahmi's static site. Every number and chart on the page comes from the project outputs in `output/` and `data/clean/`; nothing is typed into the page by hand.

## Rebuild

From the project root, in R 4.3 or later:

```
Rscript site/make_site_page.R
```

Packages: readr, dplyr, jsonlite, sf, readxl.

The script stops if an input is missing, if a metro-area title ends in a literal NA, or if a verdict changes from the null result that the page text describes (it then needs the text rewritten, not just a rerun).

| Input | Used for |
|:--|:--|
| `output/idea1_forecast_draft.csv` | the draft top 20 and its baseline rank |
| `output/idea1_metrics.csv`, `idea1_gaps.csv`, `idea1_calibration.csv`, `idea1_calibration_overall.csv` and the other `output/idea1_*.csv` files | the backtest, the gaps, the calibration and the sensitivity |
| `output/idea1_results.md` | the figures quoted in the limits section |
| `data/clean/yemeni_cafes.csv` | the venue map and its counts, the growth band, and the downloadable venue list |
| `data/DATACARD.md` | the data-card version, a few quoted shares, the column dictionary (its Contents table) and a copy shipped with the page |
| `output/idea1_coefficients.csv` | the "what the models lean on" chart (hazard-logit weights and boosted-trees mean absolute SHAP, with ranges across date draws) |
| `data/raw/geo/cb_2023_county/` and `data/raw/census/geo/*.xlsx` | state outlines and the map point of each forecast metro area |

## What it writes

`site/dist/` (not committed; rerun the script to recreate it):

| File | What it is |
|:--|:--|
| `index.html` | the page |
| `yemeni-coffee.js` | the chart and map code (d3, no outside requests) |
| `cafes.json`, `forecast.json`, `results.json`, `us-states.json` | the data the charts read (`results.json` also carries the venues-by-year band, the by-state counts and the input importances) |
| `yemeni-coffee-venues.csv` | the downloadable venue list: every column of the data card's Contents table except the two internal review columns `needs_verification` and `verification_reason` (the script stops if the table and the file disagree) |
| `DATACARD.md` | a verbatim copy of `data/DATACARD.md`, shipped as the page's data card |
| `numbers.json` | every figure quoted in the text, with the commit the outputs came from |
| `political-data-card.html` | a fragment for the retired Political data page; not used now, because the Projects page card is edited by hand |
| `make_site_page.R` | a copy of this script, shipped with the page |

`site/template/` holds the page, the card and the chart script. Change the text or the charts there and rerun; don't edit `dist/`.

## Put it on the website

In the website repository, copy everything in `site/dist/` except `political-data-card.html` into `projects/yemeni-coffee/`, then run `python tools/build_site.py`, which publishes the page at `political-data/yemeni-coffee/`. The card on `src/pages/projects.html` is edited by hand when the page's wording or numbers change.

## Notes

- The page lists a dated top-20 forecast as "draft, not released". Publishing that release is a separate decision.
- The map shows branded and online-listed venues. It carries no Google Maps or Places content and loads no map tiles.
