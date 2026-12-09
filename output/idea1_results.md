# Idea 1: next Yemeni coffee city, results

Status: draft produced by `tar_make(names = starts_with("idea1_"))`; nothing here is published, and the dated forecast release needs Mohamed's approval. Numbers come from `output/idea1_*.csv`.

## In plain language

Each metro area with no chain Yemeni cafe is scored once a year for how likely its first chain cafe is to open that year, using only what was known the year before: Arab and Yemeni ancestry counts, college enrollment, how many Yemeni cafes already exist nearby and how many different chains operate within 300 km. A year of scores is judged by the 20 areas ranked highest, by the average squared error of the predicted probabilities (the Brier score, lower is better) and by AUC (the chance that an area that gets a first cafe outranks one that does not). The yardstick is a naive ranking by Other Arab ancestry alone.

In the pooled 2021 to 2026 backtest, neither the hazard logit nor the boosted trees beats the naive ranking by Other Arab ancestry on precision@20, Brier score or AUC once the 95% intervals are taken into account: every gap interval includes zero (or favors the baseline).

In the 2024 to 2026 out-of-time window neither the hazard logit nor the boosted trees beats the baseline with an interval that excludes zero. The linear-year sensitivity model, which is not one of the locked models, does beat the baseline on brier in this window, which points to the missing time trend and not to better predictors.

The results are weak evidence either way. Only a few dozen first cafes exist (the median number in each test window is in the tables below), so any one metric moves a lot when a single metro is added or dropped, and most opening dates are windows, so the model is rerun over 100 draws of the dates and the intervals below include that date uncertainty.

A ranking by metro population alone reaches a pooled AUC of 0.907 and precision@20 of 0.208, against 0.933 and 0.208 for Other Arab ancestry, so a large share of the ranking signal is metro size, which Other Arab ancestry also carries; the models are not shown to add to that ordering.

The models without a time trend under-predict the recorded first-store rate in later years (the recorded rate rises, and it also reflects missed closures and wide date windows): in the 2024 to 2026 window the hazard logit's mean predicted hazard is 0.0086 and the boosted trees' is 0.0069 against an observed rate of 0.0293. The linear-year model has a trend and over-predicts in 2021 to 2023 (0.0174 against 0.0116), and the interval-censored model over-predicts out of time (0.0337). The Brier scores therefore compare poorly calibrated levels, and the hazards in the forecast table are best read as a ranking, not as probabilities.

No run shows the extra predictors improving AUC over the baseline's. Under the three single date assignments (all earliest, all latest, midpoint) the hazard logit's pooled AUC is below the baseline's with a clear gap in 3 of 3 runs, while the 100-draw run's verdict for the same gap is "not distinguishable from baseline". The single assignments are scenarios and not bounds on the main result.

The hazard logit has 6 parameters and a median of 8 to 21 training events across the origins (see the event table), so its coefficients are unstable and the boosted trees have even less to learn from; a ridge or Firth sensitivity run was not done.

## Headline: all rolling origins pooled (test years 2021 to 2026)

Intervals are 95% bootstrap intervals from 1,000 replicates (10 CBSA resamples inside each of 100 date draws).

Events in this window (median across 100 date draws, with 2.5 to 97.5 percent range): 44 [41, 47]; ceiling of precision@20 given those events: 0.367.

| Model | Precision@20 | Brier | Brier skill vs constant | AUC |
|---|---|---|---|---|
| Baseline (Other Arab alone) | 0.208 [0.158, 0.275] | 0.0189 [0.0135, 0.0248] | 0.055 [0.034, 0.079] | 0.933 [0.892, 0.958] |
| Extra baseline (population alone) | 0.208 [0.150, 0.267] | 0.0190 [0.0134, 0.0250] | 0.052 [0.031, 0.077] | 0.907 [0.856, 0.944] |
| Hazard logit | 0.200 [0.142, 0.267] | 0.0184 [0.0131, 0.0240] | 0.080 [0.032, 0.159] | 0.917 [0.830, 0.955] |
| Hazard logit plus linear year (sensitivity) | 0.200 [0.133, 0.267] | 0.0179 [0.0132, 0.0244] | 0.107 [-0.061, 0.189] | 0.908 [0.808, 0.948] |
| Boosted trees | 0.183 [0.116, 0.258] | 0.0190 [0.0136, 0.0248] | 0.055 [0.028, 0.103] | 0.903 [0.826, 0.950] |
| Constant hazard |  | 0.0200 [0.0144, 0.0263] |  |  |

Gap to the baseline (model minus baseline; a negative Brier gap is better):

| Model | Metric | Gap to baseline | Share of replicates better | Verdict |
|---|---|---|---|---|
| Boosted trees | AUC | -0.0292 [-0.0840, 0.0022] | 0.04 | not distinguishable from baseline |
| Extra baseline (population alone) | AUC | -0.0250 [-0.0482, -0.0051] | 0.01 | worse than baseline |
| Hazard logit | AUC | -0.0134 [-0.0896, 0.0094] | 0.18 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | AUC | -0.0264 [-0.1091, 0.0036] | 0.05 | not distinguishable from baseline |
| Boosted trees | Brier | 0.0000 [-0.0009, 0.0006] | 0.52 | not distinguishable from baseline |
| Extra baseline (population alone) | Brier | 0.0001 [-0.0001, 0.0003] | 0.24 | not distinguishable from baseline |
| Hazard logit | Brier | -0.0005 [-0.0021, 0.0004] | 0.88 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Brier | -0.0010 [-0.0029, 0.0021] | 0.83 | not distinguishable from baseline |
| Boosted trees | Precision@20 | -0.0250 [-0.1083, 0.0333] | 0.17 | not distinguishable from baseline |
| Extra baseline (population alone) | Precision@20 | -0.0083 [-0.0500, 0.0417] | 0.30 | not distinguishable from baseline |
| Hazard logit | Precision@20 | -0.0083 [-0.0667, 0.0417] | 0.27 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Precision@20 | -0.0083 [-0.0667, 0.0333] | 0.22 | not distinguishable from baseline |

## Out-of-time check: trained through 2023, tested on 2024 to 2026

2026 is a partial year (data through 2026-11-19), so its Brier contribution is slightly pessimistic; the 2024 to 2025 window below uses full years only.

Events in this window (median across 100 date draws, with 2.5 to 97.5 percent range): 31 [27, 35]; ceiling of precision@20 given those events: 0.517.

| Model | Precision@20 | Brier | Brier skill vs constant | AUC |
|---|---|---|---|---|
| Baseline (Other Arab alone) | 0.317 [0.233, 0.450] | 0.0271 [0.0183, 0.0381] | 0.063 [0.037, 0.096] | 0.953 [0.920, 0.977] |
| Extra baseline (population alone) | 0.317 [0.217, 0.417] | 0.0273 [0.0184, 0.0382] | 0.056 [0.032, 0.085] | 0.922 [0.875, 0.964] |
| Hazard logit | 0.317 [0.216, 0.433] | 0.0255 [0.0167, 0.0357] | 0.122 [0.060, 0.228] | 0.951 [0.910, 0.978] |
| Hazard logit plus linear year (sensitivity) | 0.317 [0.200, 0.450] | 0.0228 [0.0153, 0.0323] | 0.214 [0.111, 0.307] | 0.949 [0.906, 0.977] |
| Boosted trees | 0.300 [0.167, 0.400] | 0.0267 [0.0182, 0.0373] | 0.075 [0.038, 0.136] | 0.934 [0.878, 0.972] |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | 0.233 [0.150, 0.350] | 0.0293 [0.0209, 0.0393] | -0.018 [-0.276, 0.169] | 0.908 [0.866, 0.942] |
| Constant hazard |  | 0.0289 [0.0194, 0.0403] |  |  |

Gap to the baseline (model minus baseline; a negative Brier gap is better):

| Model | Metric | Gap to baseline | Share of replicates better | Verdict |
|---|---|---|---|---|
| Boosted trees | AUC | -0.0180 [-0.0589, 0.0101] | 0.12 | not distinguishable from baseline |
| Extra baseline (population alone) | AUC | -0.0316 [-0.0601, -0.0062] | 0.01 | worse than baseline |
| Hazard logit | AUC | -0.0003 [-0.0260, 0.0123] | 0.50 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | AUC | -0.0046 [-0.0334, 0.0092] | 0.30 | not distinguishable from baseline |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | AUC | -0.0450 [-0.0735, -0.0149] | 0.00 | worse than baseline |
| Boosted trees | Brier | -0.0003 [-0.0021, 0.0007] | 0.72 | not distinguishable from baseline |
| Extra baseline (population alone) | Brier | 0.0002 [-0.0002, 0.0007] | 0.18 | not distinguishable from baseline |
| Hazard logit | Brier | -0.0017 [-0.0046, -0.0001] | 0.99 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Brier | -0.0044 [-0.0075, -0.0016] | 1.00 | better than baseline |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | Brier | 0.0023 [-0.0036, 0.0081] | 0.21 | not distinguishable from baseline |
| Boosted trees | Precision@20 | -0.0167 [-0.1667, 0.0671] | 0.23 | not distinguishable from baseline |
| Extra baseline (population alone) | Precision@20 | -0.0083 [-0.0833, 0.0500] | 0.23 | not distinguishable from baseline |
| Hazard logit | Precision@20 | 0.0000 [-0.1000, 0.0833] | 0.39 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Precision@20 | 0.0000 [-0.0833, 0.0667] | 0.34 | not distinguishable from baseline |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | Precision@20 | -0.0833 [-0.2000, 0.0167] | 0.04 | not distinguishable from baseline |

### Out-of-time, full years only (2024 to 2025)

Events in this window (median across 100 date draws, with 2.5 to 97.5 percent range): 24 [20, 29]; ceiling of precision@20 given those events: 0.600.

| Model | Precision@20 | Brier | Brier skill vs constant | AUC |
|---|---|---|---|---|
| Baseline (Other Arab alone) | 0.350 [0.200, 0.525] | 0.0310 [0.0191, 0.0456] | 0.063 [0.033, 0.105] | 0.945 [0.903, 0.977] |
| Extra baseline (population alone) | 0.325 [0.175, 0.500] | 0.0315 [0.0191, 0.0460] | 0.051 [0.023, 0.084] | 0.913 [0.853, 0.962] |
| Hazard logit | 0.375 [0.200, 0.550] | 0.0293 [0.0169, 0.0424] | 0.120 [0.051, 0.240] | 0.949 [0.903, 0.983] |
| Hazard logit plus linear year (sensitivity) | 0.350 [0.175, 0.525] | 0.0268 [0.0164, 0.0393] | 0.192 [0.083, 0.304] | 0.945 [0.893, 0.978] |
| Boosted trees | 0.325 [0.175, 0.500] | 0.0308 [0.0185, 0.0446] | 0.078 [0.037, 0.143] | 0.928 [0.859, 0.971] |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | 0.300 [0.175, 0.475] | 0.0266 [0.0158, 0.0388] | 0.197 [0.013, 0.355] | 0.929 [0.882, 0.968] |
| Constant hazard |  | 0.0331 [0.0204, 0.0486] |  |  |

Gap to the baseline (model minus baseline; a negative Brier gap is better):

| Model | Metric | Gap to baseline | Share of replicates better | Verdict |
|---|---|---|---|---|
| Boosted trees | AUC | -0.0186 [-0.0587, 0.0149] | 0.16 | not distinguishable from baseline |
| Extra baseline (population alone) | AUC | -0.0315 [-0.0680, -0.0047] | 0.01 | worse than baseline |
| Hazard logit | AUC | 0.0046 [-0.0171, 0.0223] | 0.73 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | AUC | 0.0009 [-0.0329, 0.0161] | 0.53 | not distinguishable from baseline |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | AUC | -0.0155 [-0.0488, 0.0164] | 0.18 | not distinguishable from baseline |
| Boosted trees | Brier | -0.0004 [-0.0025, 0.0008] | 0.73 | not distinguishable from baseline |
| Extra baseline (population alone) | Brier | 0.0004 [-0.0002, 0.0012] | 0.10 | not distinguishable from baseline |
| Hazard logit | Brier | -0.0019 [-0.0057, -0.0001] | 0.98 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Brier | -0.0043 [-0.0089, -0.0010] | 0.99 | better than baseline |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | Brier | -0.0045 [-0.0106, 0.0010] | 0.95 | not distinguishable from baseline |
| Boosted trees | Precision@20 | 0.0000 [-0.2000, 0.1250] | 0.29 | not distinguishable from baseline |
| Extra baseline (population alone) | Precision@20 | 0.0000 [-0.1250, 0.0750] | 0.22 | not distinguishable from baseline |
| Hazard logit | Precision@20 | 0.0500 [-0.1000, 0.1500] | 0.56 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Precision@20 | 0.0250 [-0.1006, 0.1000] | 0.36 | not distinguishable from baseline |
| Interval-censored logit (out of time only; 11 complete intervals at the 2023 origin) | Precision@20 | -0.0500 [-0.2000, 0.1000] | 0.21 | not distinguishable from baseline |

## Earlier origins only (test years 2021 to 2023)

Events in this window (median across 100 date draws, with 2.5 to 97.5 percent range): 13 [9, 17]; ceiling of precision@20 given those events: 0.217.

| Model | Precision@20 | Brier | Brier skill vs constant | AUC |
|---|---|---|---|---|
| Baseline (Other Arab alone) | 0.100 [0.033, 0.200] | 0.0111 [0.0051, 0.0188] | 0.037 [-0.027, 0.094] | 0.901 [0.800, 0.957] |
| Extra baseline (population alone) | 0.100 [0.017, 0.200] | 0.0111 [0.0051, 0.0187] | 0.044 [-0.012, 0.108] | 0.881 [0.752, 0.958] |
| Hazard logit | 0.083 [0.017, 0.167] | 0.0115 [0.0053, 0.0196] | 0.012 [-0.286, 0.083] | 0.860 [0.598, 0.947] |
| Hazard logit plus linear year (sensitivity) | 0.083 [0.017, 0.167] | 0.0131 [0.0067, 0.0225] | -0.096 [-1.000, 0.113] | 0.835 [0.576, 0.941] |
| Boosted trees | 0.075 [0.000, 0.167] | 0.0115 [0.0053, 0.0190] | 0.008 [-0.061, 0.073] | 0.837 [0.618, 0.947] |
| Constant hazard |  | 0.0115 [0.0053, 0.0195] |  |  |

Gap to the baseline (model minus baseline; a negative Brier gap is better):

| Model | Metric | Gap to baseline | Share of replicates better | Verdict |
|---|---|---|---|---|
| Boosted trees | AUC | -0.0632 [-0.2190, 0.0158] | 0.08 | not distinguishable from baseline |
| Extra baseline (population alone) | AUC | -0.0186 [-0.0673, 0.0204] | 0.17 | not distinguishable from baseline |
| Hazard logit | AUC | -0.0353 [-0.2832, 0.0205] | 0.13 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | AUC | -0.0601 [-0.3116, 0.0060] | 0.05 | not distinguishable from baseline |
| Boosted trees | Brier | 0.0003 [-0.0003, 0.0009] | 0.14 | not distinguishable from baseline |
| Extra baseline (population alone) | Brier | -0.0001 [-0.0004, 0.0002] | 0.73 | not distinguishable from baseline |
| Hazard logit | Brier | 0.0003 [-0.0002, 0.0026] | 0.13 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Brier | 0.0015 [-0.0006, 0.0089] | 0.11 | not distinguishable from baseline |
| Boosted trees | Precision@20 | -0.0333 [-0.1000, 0.0500] | 0.17 | not distinguishable from baseline |
| Extra baseline (population alone) | Precision@20 | 0.0000 [-0.0500, 0.0667] | 0.37 | not distinguishable from baseline |
| Hazard logit | Precision@20 | -0.0167 [-0.0833, 0.0333] | 0.12 | not distinguishable from baseline |
| Hazard logit plus linear year (sensitivity) | Precision@20 | -0.0167 [-0.0833, 0.0333] | 0.10 | not distinguishable from baseline |

## Overall calibration: mean predicted hazard against the observed rate

| Window | Model | Mean predicted | Observed |
|---|---|---|---|
| all_2021_26 | base | 0.0051 | 0.0203 |
| all_2021_26 | base_pop | 0.0050 | 0.0203 |
| all_2021_26 | base_rate | 0.0072 | 0.0203 |
| all_2021_26 | glm | 0.0074 | 0.0203 |
| all_2021_26 | glm_ic | NA | 0.0203 |
| all_2021_26 | glm_year | 0.0184 | 0.0203 |
| all_2021_26 | xgb | 0.0060 | 0.0203 |
| oot_2024_25 | base | 0.0055 | 0.0336 |
| oot_2024_25 | base_pop | 0.0058 | 0.0336 |
| oot_2024_25 | base_rate | 0.0079 | 0.0336 |
| oot_2024_25 | glm | 0.0093 | 0.0336 |
| oot_2024_25 | glm_ic | 0.0250 | 0.0336 |
| oot_2024_25 | glm_year | 0.0189 | 0.0336 |
| oot_2024_25 | xgb | 0.0075 | 0.0336 |
| oot_2024_26 | base | 0.0049 | 0.0293 |
| oot_2024_26 | base_pop | 0.0052 | 0.0293 |
| oot_2024_26 | base_rate | 0.0079 | 0.0293 |
| oot_2024_26 | glm | 0.0086 | 0.0293 |
| oot_2024_26 | glm_ic | 0.0337 | 0.0293 |
| oot_2024_26 | glm_year | 0.0197 | 0.0293 |
| oot_2024_26 | xgb | 0.0069 | 0.0293 |
| rolling_2021_23 | base | 0.0053 | 0.0116 |
| rolling_2021_23 | base_pop | 0.0049 | 0.0116 |
| rolling_2021_23 | base_rate | 0.0062 | 0.0116 |
| rolling_2021_23 | glm | 0.0057 | 0.0116 |
| rolling_2021_23 | glm_ic | NA | 0.0116 |
| rolling_2021_23 | glm_year | 0.0174 | 0.0116 |
| rolling_2021_23 | xgb | 0.0052 | 0.0116 |

## Event counts

By test year (median across 100 date draws, with 2.5 to 97.5 percent range):

| Year | Events (median) | 2.5 to 97.5% | CBSAs at risk (median) |
|---|---|---|---|
| 2017 | 1 | 0 to 4 | 385 |
| 2018 | 1 | 0 to 2 | 384 |
| 2019 | 1 | 0 to 3 | 383 |
| 2020 | 5 | 1 to 8 | 382 |
| 2021 | 4 | 1 to 7 | 377 |
| 2022 | 5 | 2 to 9 | 374 |
| 2023 | 4 | 1 to 8 | 368 |
| 2024 | 10 | 7 to 14 | 364 |
| 2025 | 14 | 11 to 18 | 354 |
| 2026 | 7 | 4 to 10 | 338 |

By origin (events in the training window and in the test window):

| Origin (trained through) | Training events | Test events |
|---|---|---|
| 2020 | 8 (5 to 11) | 4 (1 to 7) |
| 2021 | 11 (8 to 16) | 5 (2 to 9) |
| 2022 | 17 (13 to 21) | 4 (1 to 8) |
| 2023 | 21 (17 to 25) | 31 (27 to 35) |

CBSA status in the panel (prevalent means the first store falls before 2017 in that draw; censored means only coming-soon stores):

| Status | CBSAs (median across draws) | 2.5 to 97.5% |
|---|---|---|
| censored | 2 | 2 to 2 |
| event | 52 | 51 to 54 |
| no_event | 331 | 331 to 331 |
| prevalent | 2 | 1 to 3 |

## Date uncertainty

Pooled 2021 to 2026 metrics: the spread across the 100 draws alone, next to the full bootstrap interval.

| Model | Metric | Median across draws | Spread across draws (2.5 to 97.5%) | Bootstrap interval incl. date draws |
|---|---|---|---|---|
| base | auc | 0.9333 | 0.9160 to 0.9417 | 0.8919 to 0.9575 |
| glm | auc | 0.9174 | 0.8464 to 0.9377 | 0.8299 to 0.9551 |
| xgb | auc | 0.9030 | 0.8538 to 0.9302 | 0.8256 to 0.9496 |
| base | brier | 0.0189 | 0.0176 to 0.0204 | 0.0135 to 0.0248 |
| glm | brier | 0.0184 | 0.0165 to 0.0198 | 0.0131 to 0.0240 |
| xgb | brier | 0.0190 | 0.0173 to 0.0203 | 0.0136 to 0.0248 |
| base | bss | 0.0547 | 0.0447 to 0.0682 | 0.0344 to 0.0789 |
| glm | bss | 0.0805 | 0.0394 to 0.1430 | 0.0317 to 0.1591 |
| xgb | bss | 0.0550 | 0.0355 to 0.0910 | 0.0280 to 0.1030 |
| base | p20 | 0.2083 | 0.1917 to 0.2333 | 0.1583 to 0.2750 |
| glm | p20 | 0.2000 | 0.1750 to 0.2377 | 0.1417 to 0.2667 |
| xgb | p20 | 0.1833 | 0.1456 to 0.2294 | 0.1165 to 0.2583 |

Gaps to the baseline under each variant (the three scenarios use a single date assignment with 1,000 CBSA resamples, so their intervals leave out date uncertainty):

| Variant | Window | Model | Metric | Gap to baseline | Verdict |
|---|---|---|---|---|---|
| main: tracked chain, 100 date draws | all_2021_26 | glm | auc | -0.0134 [-0.0896, 0.0094] | not distinguishable from baseline |
| scenario: all dates at window midpoint | all_2021_26 | glm | auc | -0.0489 [-0.0999, -0.0164] | worse than baseline |
| scenario: all dates earliest | all_2021_26 | glm | auc | -0.0382 [-0.0715, -0.0094] | worse than baseline |
| scenario: all dates latest | all_2021_26 | glm | auc | -0.0308 [-0.0552, -0.0058] | worse than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | all_2021_26 | glm | auc | -0.0141 [-0.0958, 0.0095] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | all_2021_26 | glm | auc | -0.0051 [-0.0785, 0.0242] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | all_2021_26 | xgb | auc | -0.0292 [-0.0840, 0.0022] | not distinguishable from baseline |
| scenario: all dates at window midpoint | all_2021_26 | xgb | auc | -0.0486 [-0.0825, -0.0210] | worse than baseline |
| scenario: all dates earliest | all_2021_26 | xgb | auc | -0.0059 [-0.0253, 0.0121] | not distinguishable from baseline |
| scenario: all dates latest | all_2021_26 | xgb | auc | -0.0113 [-0.0337, 0.0098] | not distinguishable from baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | all_2021_26 | xgb | auc | -0.0262 [-0.0767, 0.0071] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | all_2021_26 | xgb | auc | -0.0155 [-0.0761, 0.0271] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | all_2021_26 | glm | brier | -0.0005 [-0.0021, 0.0004] | not distinguishable from baseline |
| scenario: all dates at window midpoint | all_2021_26 | glm | brier | -0.0015 [-0.0027, -0.0005] | better than baseline |
| scenario: all dates earliest | all_2021_26 | glm | brier | 0.0003 [0.0001, 0.0006] | worse than baseline |
| scenario: all dates latest | all_2021_26 | glm | brier | 0.0055 [0.0008, 0.0103] | worse than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | all_2021_26 | glm | brier | -0.0006 [-0.0020, 0.0004] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | all_2021_26 | glm | brier | -0.0005 [-0.0019, 0.0020] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | all_2021_26 | xgb | brier | 0.0000 [-0.0009, 0.0006] | not distinguishable from baseline |
| scenario: all dates at window midpoint | all_2021_26 | xgb | brier | -0.0006 [-0.0015, 0.0003] | not distinguishable from baseline |
| scenario: all dates earliest | all_2021_26 | xgb | brier | 0.0003 [0.0000, 0.0006] | not distinguishable from baseline |
| scenario: all dates latest | all_2021_26 | xgb | brier | -0.0007 [-0.0011, -0.0004] | better than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | all_2021_26 | xgb | brier | -0.0001 [-0.0010, 0.0006] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | all_2021_26 | xgb | brier | -0.0001 [-0.0010, 0.0005] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | all_2021_26 | glm | p20 | -0.0083 [-0.0667, 0.0417] | not distinguishable from baseline |
| scenario: all dates at window midpoint | all_2021_26 | glm | p20 | -0.0250 [-0.0917, 0.0250] | not distinguishable from baseline |
| scenario: all dates earliest | all_2021_26 | glm | p20 | -0.0333 [-0.0669, 0.0000] | not distinguishable from baseline |
| scenario: all dates latest | all_2021_26 | glm | p20 | -0.1000 [-0.1500, -0.0167] | worse than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | all_2021_26 | glm | p20 | -0.0083 [-0.0667, 0.0333] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | all_2021_26 | glm | p20 | -0.0167 [-0.0833, 0.0333] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | all_2021_26 | xgb | p20 | -0.0250 [-0.1083, 0.0333] | not distinguishable from baseline |
| scenario: all dates at window midpoint | all_2021_26 | xgb | p20 | -0.0250 [-0.0917, 0.0250] | not distinguishable from baseline |
| scenario: all dates earliest | all_2021_26 | xgb | p20 | -0.0583 [-0.1000, -0.0167] | worse than baseline |
| scenario: all dates latest | all_2021_26 | xgb | p20 | -0.0750 [-0.1333, -0.0083] | worse than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | all_2021_26 | xgb | p20 | -0.0208 [-0.1000, 0.0417] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | all_2021_26 | xgb | p20 | -0.0375 [-0.1085, 0.0252] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | oot_2024_26 | glm | auc | -0.0003 [-0.0260, 0.0123] | not distinguishable from baseline |
| scenario: all dates at window midpoint | oot_2024_26 | glm | auc | -0.0107 [-0.0331, 0.0102] | not distinguishable from baseline |
| scenario: all dates earliest | oot_2024_26 | glm | auc | -0.0327 [-0.0586, -0.0086] | worse than baseline |
| scenario: all dates latest | oot_2024_26 | glm | auc | -0.0581 [-0.0948, -0.0233] | worse than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | oot_2024_26 | glm | auc | -0.0004 [-0.0270, 0.0131] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | oot_2024_26 | glm | auc | 0.0030 [-0.0275, 0.0262] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | oot_2024_26 | xgb | auc | -0.0180 [-0.0589, 0.0101] | not distinguishable from baseline |
| scenario: all dates at window midpoint | oot_2024_26 | xgb | auc | -0.0337 [-0.0822, 0.0024] | not distinguishable from baseline |
| scenario: all dates earliest | oot_2024_26 | xgb | auc | -0.0123 [-0.0341, 0.0096] | not distinguishable from baseline |
| scenario: all dates latest | oot_2024_26 | xgb | auc | -0.0236 [-0.0463, -0.0015] | not distinguishable from baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | oot_2024_26 | xgb | auc | -0.0138 [-0.0559, 0.0152] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | oot_2024_26 | xgb | auc | -0.0091 [-0.0610, 0.0447] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | oot_2024_26 | glm | brier | -0.0017 [-0.0046, -0.0001] | not distinguishable from baseline |
| scenario: all dates at window midpoint | oot_2024_26 | glm | brier | -0.0036 [-0.0060, -0.0015] | better than baseline |
| scenario: all dates earliest | oot_2024_26 | glm | brier | 0.0013 [0.0005, 0.0023] | worse than baseline |
| scenario: all dates latest | oot_2024_26 | glm | brier | 0.0063 [-0.0026, 0.0151] | not distinguishable from baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | oot_2024_26 | glm | brier | -0.0018 [-0.0045, -0.0001] | better than baseline |
| sensitivity: first venue of any kind, 100 date draws | oot_2024_26 | glm | brier | -0.0018 [-0.0044, -0.0001] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | oot_2024_26 | xgb | brier | -0.0003 [-0.0021, 0.0007] | not distinguishable from baseline |
| scenario: all dates at window midpoint | oot_2024_26 | xgb | brier | -0.0018 [-0.0035, -0.0003] | better than baseline |
| scenario: all dates earliest | oot_2024_26 | xgb | brier | 0.0011 [0.0002, 0.0021] | worse than baseline |
| scenario: all dates latest | oot_2024_26 | xgb | brier | -0.0017 [-0.0025, -0.0010] | better than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | oot_2024_26 | xgb | brier | -0.0005 [-0.0023, 0.0006] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | oot_2024_26 | xgb | brier | -0.0005 [-0.0024, 0.0009] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | oot_2024_26 | glm | p20 | 0.0000 [-0.1000, 0.0833] | not distinguishable from baseline |
| scenario: all dates at window midpoint | oot_2024_26 | glm | p20 | 0.0333 [-0.0667, 0.1000] | not distinguishable from baseline |
| scenario: all dates earliest | oot_2024_26 | glm | p20 | -0.0500 [-0.1167, 0.0004] | not distinguishable from baseline |
| scenario: all dates latest | oot_2024_26 | glm | p20 | -0.1667 [-0.2667, -0.0329] | worse than baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | oot_2024_26 | glm | p20 | 0.0000 [-0.1000, 0.0833] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | oot_2024_26 | glm | p20 | -0.0167 [-0.1167, 0.0667] | not distinguishable from baseline |
| main: tracked chain, 100 date draws | oot_2024_26 | xgb | p20 | -0.0167 [-0.1667, 0.0671] | not distinguishable from baseline |
| scenario: all dates at window midpoint | oot_2024_26 | xgb | p20 | -0.0167 [-0.1167, 0.0667] | not distinguishable from baseline |
| scenario: all dates earliest | oot_2024_26 | xgb | p20 | -0.0833 [-0.1500, 0.0000] | not distinguishable from baseline |
| scenario: all dates latest | oot_2024_26 | xgb | p20 | -0.0833 [-0.1833, 0.0333] | not distinguishable from baseline |
| sensitivity: Connecticut CBSAs dropped, 100 date draws | oot_2024_26 | xgb | p20 | -0.0167 [-0.1500, 0.1000] | not distinguishable from baseline |
| sensitivity: first venue of any kind, 100 date draws | oot_2024_26 | xgb | p20 | -0.0417 [-0.2000, 0.0833] | not distinguishable from baseline |

## Coefficients and SHAP importance

Hazard-logit coefficients are per standard deviation of each predictor, from the model trained through 2023. The interval-censored fit uses all-latest store features and is shown for comparison; its coefficients are not on exactly the same footing as the draw-based ones.

| Model | Term | Estimate | 2.5 to 97.5% | Note |
|---|---|---|---|---|
| glm | (Intercept) | -7.003 | -7.773 to -6.577 | median and 2.5 to 97.5 percent across draws |
| glm | franchise | 0.231 | -0.148 to 0.559 | median and 2.5 to 97.5 percent across draws |
| glm | log_arab_other | 2.270 | 1.638 to 3.227 | median and 2.5 to 97.5 percent across draws |
| glm | log_college | 0.118 | -0.400 to 0.532 | median and 2.5 to 97.5 percent across draws |
| glm | log_exposure | 0.086 | -0.157 to 0.353 | median and 2.5 to 97.5 percent across draws |
| glm | log_yemeni | -0.035 | -0.318 to 0.225 | median and 2.5 to 97.5 percent across draws |
| glm_ic | (Intercept) | -7.093 |  | full-information interval-censored fit on every year, in sample, all-latest features |
| glm_ic | log_arab_other | 2.894 |  | full-information interval-censored fit on every year, in sample, all-latest features |
| glm_ic | log_yemeni | -0.064 |  | full-information interval-censored fit on every year, in sample, all-latest features |
| glm_ic | log_college | 0.235 |  | full-information interval-censored fit on every year, in sample, all-latest features |
| glm_ic | log_exposure | 0.383 |  | full-information interval-censored fit on every year, in sample, all-latest features |
| glm_ic | franchise | 0.496 |  | full-information interval-censored fit on every year, in sample, all-latest features |
| xgb_mean_abs_shap | franchise | 0.141 | 0.011 to 0.336 | median and 2.5 to 97.5 percent across draws |
| xgb_mean_abs_shap | log_arab_other | 1.372 | 0.867 to 1.743 | median and 2.5 to 97.5 percent across draws |
| xgb_mean_abs_shap | log_college | 0.944 | 0.459 to 1.497 | median and 2.5 to 97.5 percent across draws |
| xgb_mean_abs_shap | log_exposure | 0.350 | 0.139 to 0.597 | median and 2.5 to 97.5 percent across draws |
| xgb_mean_abs_shap | log_yemeni | 0.170 | 0.071 to 0.523 | median and 2.5 to 97.5 percent across draws |

![SHAP](idea1_shap.png)

![Calibration](idea1_calibration.png)

## Draft forecast: first chain cafe in 2027

Mean predicted hazard across 100 date draws, from models fitted on 2017 to 2026. The 2027 predictors use the 2024 ACS window carried forward twice (end years 2025 and 2026 do not exist yet) and stores dated before January 1, 2027. Coming-soon stores never enter the predictors; "announced" marks areas where a chain store is listed as coming soon, which the model does not use. Connecticut rows for outcome years 2017 to 2022 rest on allocated county tables, but the 2027 predictors come from the 2022 and later windows and are not approximated. The hazards understate the level (see the calibration section) and are best read as a ranking; the baseline rank is the area's rank by Other Arab ancestry among the same areas. This table is a draft, not a release.

| Rank | Metro area | Hazard (logit) | Hazard (trees) | Share of draws in top 20 | Baseline rank | Chain store announced |
|---|---|---|---|---|---|---|
|  1 | Hartford-West Hartford-East Hartford, CT | 0.294 | 0.414 | 1.00 |  6 |  |
|  2 | St. Louis, MO-IL | 0.268 | 0.292 | 1.00 |  5 |  |
|  3 | Bridgeport-Stamford-Danbury, CT | 0.203 | 0.319 | 1.00 | 26 | yes |
|  4 | Pittsburgh, PA | 0.200 | 0.278 | 1.00 |  2 |  |
|  5 | Modesto, CA | 0.193 | 0.041 | 1.00 |  8 |  |
|  6 | Kiryas Joel-Poughkeepsie-Newburgh, NY | 0.189 | 0.044 | 1.00 | 20 |  |
|  7 | Bakersfield-Delano, CA | 0.170 | 0.184 | 1.00 |  4 |  |
|  8 | Stockton-Lodi, CA | 0.158 | 0.027 | 1.00 | 12 |  |
|  9 | Kalamazoo-Portage, MI | 0.139 | 0.022 | 1.00 | 32 |  |
| 10 | Harrisburg-Carlisle, PA | 0.132 | 0.023 | 1.00 | 17 |  |
| 11 | Dayton-Kettering-Beavercreek, OH | 0.131 | 0.158 | 1.00 | 10 | yes |
| 12 | Champaign-Urbana, IL | 0.119 | 0.018 | 1.00 | 44 |  |
| 13 | Utica-Rome, NY | 0.115 | 0.057 | 0.99 | 18 |  |
| 14 | Waterbury-Shelton, CT | 0.113 | 0.019 | 1.00 | 45 |  |
| 15 | Trenton-Princeton, NJ | 0.107 | 0.018 | 0.99 | 61 |  |
| 16 | Visalia, CA | 0.099 | 0.053 | 0.91 | 11 |  |
| 17 | Salinas, CA | 0.090 | 0.019 | 0.98 | 36 |  |
| 18 | Allentown-Bethlehem-Easton, PA-NJ | 0.085 | 0.055 | 0.81 | 76 |  |
| 19 | Columbia, SC | 0.084 | 0.166 | 0.96 | 16 |  |
| 20 | Worcester, MA | 0.077 | 0.175 | 0.51 | 66 |  |

## Cautions

- The variant table holds 312 model, metric, window and variant comparisons against the baseline, 15 of them read "better than baseline" and 50 read "worse than baseline"; with that many comparisons a few verdicts of either kind can arise by chance, so each should be read next to the other rows.
- A verdict needs the interval end nearest zero to clear zero by 2 Monte Carlo standard errors (found by resampling the date draws); 2 gap intervals that excluded zero by less than that are reported as not distinguishable and carry `borderline = TRUE` in `idea1_gaps.csv`. With 100 draws and 10 CBSA resamples each, a gap end close to zero can still move with another run.
- The bootstrap resamples CBSAs and rescores fixed predictions without refitting the models, so model-estimation variance is not in the intervals.
- The interval-censored fit uses lower bounds that come from stores found later, which is a mild look-ahead; a reviewer's refit that treats those CBSAs as event-free through the training end changed that model's Brier score by about 0.0001.
- Metro size is not controlled except through the count predictors, so the models partly rank metros by size.
- Closed stores count as existing for the exposure and franchise terms because the dataset has no closing dates.
- Pooled AUC compares risk scores across test years, so it also rewards getting the level of the yearly hazard right; precision@20 is computed within each year.
- Inside a bootstrap replicate a CBSA drawn twice can appear twice in a year's top 20; this widens the intervals for precision@20 slightly.
- The 2025 ACS rows are the 2024 window carried forward and feed 2026 predictors only; the 2021 to 2025 window is expected in December 2026.
- Connecticut CBSAs use allocated pre-2022 county data (`ct_approx`); the sensitivity table drops them.
- The 100 km exposure scale, the 300 km franchise radius and the boosted-tree settings were fixed before any result was seen and were not tuned.
- Delah Coffee stores carry the 2010 placeholder floor as their lower bound, so the first-store date of the metros where Delah is the only chain is the least certain.
