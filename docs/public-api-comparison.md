# Published JSONPath API comparison

Reproduction source, synthetic fixtures, package locks, all recorded results and the independent verification: [download the reproducibility bundle](public-api-comparison-repro.zip). The ZIP includes Apache-2.0 license and SHA-256 manifest.

# Recorded public-API comparison (2026-12-26, Beijing)

## Correctness and scope

Same official SDK, same 63 independently specified cases. Each of the three exact public releases passed 63/63 on each of JS, Wasm, Wasm-GC and Native (756 total execution verdicts). For `jsonpath@0.2.6`, normalized location+value pairs were checked; for both `moonjson` versions, values only. The fixtures include five standard RFC function examples and invalid queries. This is a sample, not full RFC certification, not a contest score, and not a universal library ranking.

| Public JSONPath-facing API | jsonpath 0.2.6 | moonjson/path 0.5.2, 0.7.0 |
|---|---|---|
| Public value query + compiled reuse | Yes | Yes |
| Standard five JSONPath functions, I-Regexp full/search functions (sample exercised) | Yes | Yes |
| Public normalized matched-location returns (`Node`, paths) | Yes | Not on published `path` select API |
| Public purpose-built first / exists evaluation | Yes | Not on published `path` select API |
| Public typed custom-function registry | Yes | Not on published `path` select API |
| Public reusable standalone compiled I-Regexp object | Yes | `matches` and `finds` accept input and pattern on assessed path API |
| Module third-party runtime dependencies | 0 package deps | 2 at 0.5.2; 3 at 0.7.0 (toolchain core not counted) |

The `moonjson` package is intentionally much broader than this module (JSON family, pointer, patch and additional formats). It is not appropriate to infer overall library quality from this path-only comparison. The other two older JSONPath modules `ppyj663/moon-jsonpath@0.2.0` and `Freesia666/moonjsonpath@0.1.1` could not compile unmodified against the assessed SDK due to calls to removed old `to_json` methods; an attempted historical SDK download did not succeed in the test environment. No semantic/pass or speed claim is made for either.

## Historical 0.5.2 timing, all 44 scenario/target cells

Five randomized paired outer trials, three processes per pair (own, same-binary A/A, peer). Every process has independently checked exact output. Ratio = peer/own query time (>1 faster for own). CPU ratios include startup and are separate. A/A near 1 supports repeatability; highly variable cells should not be used as strong claims. All slower cells are included.

| Backend | Rows | Query | Cold/warm | Own µs/query | Peer µs/query | paired peer/own | A/A | CPU ratio |
|---|---:|---|---|---:|---:|---:|---:|---:|
| js | 5000 | all-values | cold | 1207.970 | 731.924 | 0.605 | 0.744 | 0.723 |
| js | 5000 | all-values | warm | 871.228 | 714.494 | 0.866 | 0.857 | 0.808 |
| js | 5000 | level-filter | cold | 1063.831 | 1269.562 | 1.193 | 1.029 | 1.143 |
| js | 5000 | level-filter | warm | 903.348 | 1173.581 | 1.292 | 0.934 | 1.101 |
| js | 5000 | combined-filter | cold | 3416.120 | 2622.556 | 0.714 | 1.073 | 0.937 |
| js | 5000 | combined-filter | warm | 3057.441 | 2112.311 | 0.757 | 0.949 | 1.013 |
| js | 5000 | slice-sample | cold | 845.705 | 455.177 | 0.466 | 0.627 | 0.709 |
| js | 5000 | slice-sample | warm | 852.609 | 519.692 | 0.610 | 0.752 | 0.967 |
| js | 5000 | union-repeat | cold | 7.795 | 3.642 | 0.381 | 1.015 | 0.599 |
| js | 5000 | union-repeat | warm | 3.110 | 1.535 | 0.483 | 1.240 | 0.722 |
| native | 5000 | all-values | cold | 624.827 | 457.073 | 0.837 | 1.786 | 0.892 |
| native | 5000 | all-values | warm | 521.436 | 313.582 | 0.601 | 1.179 | 0.642 |
| native | 5000 | level-filter | cold | 585.475 | 1875.040 | 2.771 | 1.065 | 2.708 |
| native | 5000 | level-filter | warm | 735.084 | 1433.131 | 2.107 | 1.038 | 2.107 |
| native | 5000 | combined-filter | cold | 1842.768 | 3940.206 | 2.576 | 0.996 | 2.113 |
| native | 5000 | combined-filter | warm | 3056.684 | 2303.345 | 0.877 | 0.868 | 0.947 |
| native | 5000 | slice-sample | cold | 107.907 | 87.773 | 0.800 | 0.813 | 0.695 |
| native | 5000 | slice-sample | warm | 100.772 | 79.522 | 0.828 | 1.731 | 1.007 |
| native | 5000 | union-repeat | cold | 2.968 | 1.304 | 0.382 | 1.002 | 0.440 |
| native | 5000 | union-repeat | warm | 1.422 | 0.668 | 0.402 | 0.961 | 0.488 |
| js | 500 | all-values | cold | 215.801 | 126.798 | 0.583 | 0.769 | 0.760 |
| js | 500 | all-values | warm | 125.325 | 82.994 | 0.671 | 1.076 | 0.834 |
| js | 500 | combined-filter | cold | 325.597 | 361.942 | 1.010 | 1.011 | 1.085 |
| js | 500 | combined-filter | warm | 284.774 | 262.540 | 0.903 | 0.991 | 1.010 |
| js | 500 | slice-sample | cold | 144.340 | 88.523 | 0.625 | 1.088 | 0.812 |
| js | 500 | slice-sample | warm | 113.483 | 65.342 | 0.576 | 0.938 | 0.772 |
| js | 20000 | all-values | cold | 6047.223 | 22313.452 | 3.069 | 1.463 | 2.561 |
| js | 20000 | all-values | warm | 3980.054 | 4249.062 | 0.960 | 1.243 | 0.742 |
| js | 20000 | combined-filter | cold | 23836.116 | 19600.844 | 0.651 | 0.959 | 0.770 |
| js | 20000 | combined-filter | warm | 32430.964 | 38800.560 | 1.070 | 0.740 | 0.979 |
| js | 20000 | slice-sample | cold | 2879.032 | 2254.315 | 0.685 | 0.958 | 1.102 |
| js | 20000 | slice-sample | warm | 3765.655 | 3854.137 | 0.843 | 1.039 | 1.774 |
| native | 500 | all-values | cold | 89.032 | 31.379 | 0.593 | 1.362 | 0.653 |
| native | 500 | all-values | warm | 59.426 | 27.555 | 0.441 | 1.039 | 0.564 |
| native | 500 | combined-filter | cold | 188.348 | 216.729 | 1.108 | 0.931 | 1.123 |
| native | 500 | combined-filter | warm | 154.888 | 203.914 | 1.298 | 0.937 | 1.284 |
| native | 500 | slice-sample | cold | 20.009 | 6.755 | 0.376 | 0.754 | 0.590 |
| native | 500 | slice-sample | warm | 10.061 | 7.212 | 0.717 | 1.172 | 0.887 |
| native | 20000 | all-values | cold | 4467.811 | 2644.495 | 0.593 | 0.853 | 0.786 |
| native | 20000 | all-values | warm | 3742.462 | 2833.736 | 0.929 | 0.888 | 1.003 |
| native | 20000 | combined-filter | cold | 12595.169 | 14690.362 | 1.166 | 1.025 | 1.173 |
| native | 20000 | combined-filter | warm | 12494.007 | 15194.183 | 1.288 | 0.923 | 1.179 |
| native | 20000 | slice-sample | cold | 885.100 | 474.310 | 0.655 | 0.992 | 0.942 |
| native | 20000 | slice-sample | warm | 506.183 | 697.808 | 0.933 | 1.165 | 1.107 |

The strongest repeatable 0.5.2 advantage was the 5k Native error-log filter (2.771× cold, 2.107× warm); the repeated four-output union clearly exposed a weakness (0.382×/0.402× Native). These are different query shapes, **not** a broad performance guarantee. 0.7.0 was released later and is assessed separately.


## Latest version 0.7.0 timing: 12 paired key cells

Registry timestamp: 2026-12-25 22:11:21 UTC. Five randomized outer trials, three processes per pair (180 actual validated processes). Same frozen workload and same SDK, exactly as above. The paired median ratio is not necessarily the ratio of independently calculated column medians. All slower cells are retained.

| Backend | Rows | Query | Cold/warm | Own µs/query | Peer µs/query | paired peer/own | A/A | CPU ratio |
|---|---:|---|---|---:|---:|---:|---:|---:|
| js | 5000 | level-filter | cold | 1120.188 | 1462.090 | 1.035 | 0.955 | 1.092 |
| js | 5000 | level-filter | warm | 931.812 | 1326.903 | 1.345 | 0.928 | 1.082 |
| js | 5000 | union-repeat | cold | 8.854 | 4.038 | 0.499 | 0.937 | 0.699 |
| js | 5000 | union-repeat | warm | 6.083 | 2.647 | 0.464 | 0.798 | 0.491 |
| js | 5000 | all-values | cold | 1853.266 | 2199.560 | 0.948 | 2.525 | 0.990 |
| js | 5000 | all-values | warm | 1758.164 | 1562.264 | 0.884 | 0.988 | 0.682 |
| native | 5000 | level-filter | cold | 1687.722 | 1867.990 | 2.929 | 0.851 | 2.558 |
| native | 5000 | level-filter | warm | 1355.858 | 3572.419 | 3.802 | 1.039 | 2.940 |
| native | 5000 | union-repeat | cold | 5.314 | 1.882 | 0.337 | 0.933 | 0.388 |
| native | 5000 | union-repeat | warm | 2.888 | 0.890 | 0.387 | 1.008 | 0.459 |
| native | 5000 | all-values | cold | 560.531 | 464.910 | 0.730 | 1.508 | 0.982 |
| native | 5000 | all-values | warm | 582.807 | 356.915 | 0.656 | 0.900 | 0.719 |

In the strongest repeatable current scenario, the Native warmed compiled query on 5000 synthetic log records with an ERROR-level filter had 3.802× median paired speed ratio (CPU 2.940×, A/A 1.039). This is a workload-specific measurement; the same latest peer was faster on the repeated four-output union (Native warm 0.387× for the evaluated module) and on total 5000-row value collection (Native warm 0.656×). These two losses are real improvement targets, not hidden. No broader performance or contest standing is inferred.


## Independent quick recheck (same official package receipts, no fresh download)

A separate reviewer reran the strict harness in a copied, verified initialized workspace without downloading again. Both 0.2.6 and 0.7.0 passed 63/63 on four backends (504 total). The 60 independent benchmark processes in four cells were correct. The host was shared and had measured A/A variance, so treat these as a secondary check, not a more precise speed estimate.

| Backend | 5,000-row warm workload | Paired peer/own ratio | A/A | Process CPU ratio |
|---|---|---:|---:|---:|
| JS | level-filter | 1.657 | 0.837 | 2.833 |
| JS | union-repeat | 0.529 | 1.600 | 0.910 |
| Native | level-filter | 3.250 | 0.666 | 2.771 |
| Native | union-repeat | 0.709 | 1.481 | 0.835 |

Each run agrees on the direction of the Native level-filter and repeated-union difference, but A/A variability precludes extrapolation. The matched data for this secondary check are in `root-recheck/`.


## 0.2.8 vs MoonJSON 0.7.0: exact release follow-up (2026-12-27)

[Reproduce this version-pinned follow-up and inspect all raw records](public-api-comparison-028-repro.zip). Package SHA-256 locks both checked. Both public releases passed the 63 independent fixtures on all four backends: 504 verdicts; own values plus normalized locations, peer values only. All 180 benchmark processes validated expected results. Five randomized paired rounds, same 5,000-row synthetic data, JS and Native, cold and warm. Ratio = peer/own query time (>1 means own faster); A/A is the same own binary. Whole-process CPU ratios are reported separately.

| Backend | Query | Mode | Paired peer/own | A/A | CPU peer/own |
| --- | --- | --- | ---: | ---: | ---: |
| js | union-repeat | cold | 0.391 | 1.011 | 0.474 |
| js | union-repeat | warm | 0.261 | 0.787 | 0.304 |
| js | level-filter | cold | 0.796 | 0.547 | 1.307 |
| js | level-filter | warm | 1.687 | 1.235 | 1.161 |
| js | all-values | cold | 0.977 | 1.008 | 0.538 |
| js | all-values | warm | 0.691 | 0.484 | 0.559 |
| native | union-repeat | cold | 0.447 | 0.788 | 0.472 |
| native | union-repeat | warm | 0.199 | 0.645 | 0.233 |
| native | level-filter | cold | 3.239 | 0.825 | 1.988 |
| native | level-filter | warm | 2.406 | 0.989 | 1.799 |
| native | all-values | cold | 0.565 | 1.233 | 0.574 |
| native | all-values | warm | 1.292 | 1.095 | 1.177 |

Own is faster in 4 of the 12 elapsed-time cells and 5 of the 12 whole-process CPU cells. Several same-binary A/A controls fluctuate materially; these measurements identify bottlenecks, not a universal ranking. Native repeated-index union remains slower, while Native ERROR filtering retains an advantage. No claim of overall superiority or contest score. Earlier versions and results above remain unchanged.


## Full upstream CTS follow-up (2026-12-28)

The pinned 753-case upstream RFC 9535 corpus was also run against both exact published releases on all four backends. See the [full CTS report and raw reproduction bundle](full-rfc9535-comparison.md). The JSONPath-facing results were 753/753 for this library (values + paths and direct/compiled agreement) and 745/753 for MoonJSON 0.7.0 (values and invalid syntax rejection); no performance conclusion is drawn from this compliance result.
