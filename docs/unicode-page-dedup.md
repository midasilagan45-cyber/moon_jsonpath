# Unicode page-local category table (0.3.1 candidate)

The original Unicode 17.0.0 input and public I-Regexp API are unchanged. The new table deduplicates 256-code-point pages and groups of 16 page IDs, then binary-searches only a page-local run. It does not decompress at runtime or change the category mask. 4,352 pages reduce to 162 page patterns and 272 groups to 33 patterns. Logical table bytes: 25,410 → 9,620 (−62.1%); this is not an installed artifact size. The previous compiler could deduplicate bytes too.

The pinned generator verifies all 1,114,112 code points; separate direct decoding of the emitted literal table independently matched the source data, including surrogate categories (not permitted as a user predicate). The existing independent generated test suite ran 260/260 and layout tests 5/5 on each of the four backends.

## Actual release artifacts and compression
Identical small public-API consumers, stable 0.3.0, candidate code, MoonJSON 0.7.0. Linux x86_64, pinned same SDK and Node 24.24.0. Each consumer prints the identical expected result. Size does not prove startup speed. Compression uses gzip level 9/Brotli quality 11, checked decompression equality (all 24 artifacts), not network transfer.

| Plain target | Stable bytes | Candidate bytes | MoonJSON bytes | Candidate gzip9 / Brotli11 |
|---|---:|---:|---:|---:|
| js | 832,800 | 801,571 | 511,997 | 104,521 / 79,343 |
| wasm | 181,900 | 169,969 | 186,662 | 77,182 / 65,393 |
| wasm-gc | 199,368 | 187,586 | 149,599 | 82,514 / 67,076 |
| native | 824,792 | 804,400 | 665,184 | 340,676 / 281,560 |

The regex case gives the same size savings (31,229 / 11,931 / 11,782 / 20,392 bytes by backend). The plain linear Wasm artifact is smaller than the peer, while JS, Wasm-GC and Native remain larger; the linear Wasm Brotli result remains larger too. All measured compression sizes decrease versus the prior version.

## Paired runtime guard
Two rounds of 24 cells × 10 groups × 3 arms = 1,440 validated processes. The same public benchmark source, fixed CPU, no concurrent builds, paired stable / independent stable twin / candidate. Each cell reports median stable/candidate and twin/candidate (higher is better); no cell shows a repeatable >10% slowdown against both stable invocations with at least 8/10 both-losses.

| Target | Workload | Round 1 stable/twin | Round 2 stable/twin | Both wins R1/R2 |
|---|---|---:|---:|---:|
| js | unicode_run | 1.173 / 1.315 | 1.534 / 1.380 | 10/10, 10/10 |
| js | pipeline | 0.927 / 1.017 | 1.046 / 1.127 | 2/10, 5/10 |
| js | dense_categories | 0.976 / 0.980 | 1.027 / 1.003 | 2/10, 5/10 |
| js | mixed_categories_miss | 1.572 / 1.306 | 1.584 / 1.399 | 6/10, 6/10 |
| js | ascii_short | 1.079 / 0.972 | 1.041 / 1.023 | 4/10, 3/10 |
| js | literal_short | 1.007 / 1.051 | 0.928 / 1.050 | 6/10, 1/10 |
| wasm | unicode_run | 1.315 / 1.360 | 1.244 / 1.264 | 9/10, 9/10 |
| wasm | pipeline | 0.989 / 0.972 | 0.957 / 1.035 | 2/10, 2/10 |
| wasm | dense_categories | 0.999 / 1.019 | 1.097 / 1.070 | 5/10, 5/10 |
| wasm | mixed_categories_miss | 0.937 / 0.803 | 1.083 / 1.019 | 2/10, 5/10 |
| wasm | ascii_short | 0.988 / 0.984 | 0.968 / 0.987 | 3/10, 4/10 |
| wasm | literal_short | 1.007 / 1.035 | 1.065 / 1.008 | 4/10, 4/10 |
| wasm-gc | unicode_run | 1.076 / 1.115 | 1.092 / 1.158 | 6/10, 8/10 |
| wasm-gc | pipeline | 0.984 / 0.933 | 1.101 / 0.989 | 3/10, 4/10 |
| wasm-gc | dense_categories | 1.030 / 1.005 | 1.045 / 0.961 | 4/10, 2/10 |
| wasm-gc | mixed_categories_miss | 1.291 / 1.477 | 1.128 / 1.339 | 4/10, 6/10 |
| wasm-gc | ascii_short | 1.022 / 0.999 | 1.132 / 1.043 | 3/10, 7/10 |
| wasm-gc | literal_short | 0.989 / 1.051 | 1.027 / 1.040 | 3/10, 6/10 |
| native | unicode_run | 1.285 / 1.323 | 1.237 / 1.215 | 9/10, 9/10 |
| native | pipeline | 1.059 / 1.014 | 1.095 / 1.111 | 7/10, 6/10 |
| native | dense_categories | 0.976 / 0.967 | 1.030 / 1.031 | 2/10, 6/10 |
| native | mixed_categories_miss | 1.421 / 1.383 | 1.373 / 1.282 | 8/10, 8/10 |
| native | ascii_short | 1.024 / 0.984 | 1.048 / 1.044 | 2/10, 5/10 |
| native | literal_short | 0.989 / 1.065 | 1.075 / 0.980 | 4/10, 3/10 |

Wide variation in some cells (e.g. linear Wasm mixed-category miss first round vs second) is retained in the raw records. Results establish a small-table and workload-specific speed improvement, not universal query performance.

[Reproduction archive](unicode-page-dedup-repro.zip), SHA-256 `232e4f4be883f686e1104020d5f73bfafacde4afd8a45064e2f153d94fb449a5`. Includes every raw row, summaries, size and compression receipts, same tiny consumers and benchmark scripts. Baseline commit `2ca6cb9bf7b652ad5ac8a3f15483f2cfdcad9094`.
