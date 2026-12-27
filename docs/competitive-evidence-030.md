# 0.3.0: independent consumer comparison

This is a comparison of **specific equivalent tasks**, not a claim of universal performance superiority. The current library includes RFC 9535 value/location operations, early-result APIs and a prepared values interface. Measurement here uses the independently installed, pinned MoonJSON `0.7.0` public API as a comparison, and our published `0.3.0` source snapshot `2b711de2f7dd4602a49ba6ec2e8d839242c213c8`. 174 matching source/interface/manifest files in the official 0.3.0 registry archive were checked byte-for-byte against the measured source. See the [full RFC 9535 comparison](full-rfc9535-comparison.md) for the separate complete 753-case standard evidence.

- [Mooncakes jsonpath@0.3.0](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.0) archive SHA-256 `1f3d55e76e9be2980664cbde6bb21c1722b8e3dff4465930d52bc46dd461d17e`.
- [MoonJSON 0.7.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.7.0) pinned archive SHA-256 `ee9ca92c6b9ad85b64a06be2deaa83f62ca6fa79c215d5895fd2b967af2d34b8`; all transitive modules pinned in the reproducer.
- Linux shared x86-64 host, CPU affinity 2, MoonBit `0.1.20261218`, `moonc 1.0.0-rc3+59b6157b9`; all consumers built strict release, independent processes, same inputs. CPU-time ratios and internal wall-time ratios are not interchangeable. Results are historical local measurements, not competition scores.

## 1. First value and existence tasks on a real dependency dataset

Input is the [TypeScript v5.9.3 package-lock](https://github.com/microsoft/TypeScript/blob/c63de15a992d37f0d6cec03ac7631872838602cb/package-lock.json) (commit `c63de15a992d37f0d6cec03ac7631872838602cb`, SHA-256 `472c30604eef217bec1b807a81590f07cd5cad765e57757948606c6b727a3642`, 366,720 bytes, [source license](https://github.com/microsoft/TypeScript/blob/c63de15a992d37f0d6cec03ac7631872838602cb/LICENSE.txt)). The real top-level `dependencies` mapping has **339 entries**; it is converted into an array sorted by name with the original metadata preserved. The 398 `packages` entries are not the inputs here. The deterministic transformation deliberately controls matching position, not production traffic or origin order. The separate null case uses the repository’s [service configuration example](../examples/service-config.json). No dependency is installed or executed.

Every consumer parses the same document and compiles the same query before the measured loop. The task is either first matching value (an array `[]` or `[value]`, including `[null]`) or existence (boolean). Our `Query::eval_first` / `eval_exists` is compared against our full `Query::eval_values` followed by first/nonempty, and against MoonJSON’s public `Path::select` followed by first/nonempty. MoonJSON 0.7.0’s public compiled path interface does not expose the dedicated JSONPath first/exists methods. This is a task-level API advantage, not a full-selection benchmark.

Ten interleaved independent process groups per cell; both pre- and post-loop output checked against the independent Python expectation. Inner CPU timing includes result wrapping and the same benchmark keeper, excludes parsing the document, compiling the query, and warmup. **720/720 processes** returned verified outputs. Native CPU timer uses Linux/glibc `clock()`; host timing varies.

Cells below show median per-query CPU time **ours / peer in microseconds**, then median within-group `peer / ours` speed ratio and number of paired wins. A speed ratio above 1 favors our task API. The ratio is not computed by dividing the two displayed medians.

| Workload | Native first | Native exists | JS first | JS exists |
|---|---:|---:|---:|---:|
| First record (index 0) | 0.275 / 52.352; 192.07× (10/10) | 0.279 / 64.394; 237.84× (10/10) | 2.754 / 47.263; 16.76× (10/10) | 2.134 / 40.523; 18.49× (10/10) |
| Middle (169) | 6.853 / 55.684; 8.08× (10/10) | 8.694 / 64.596; 7.27× (10/10) | 8.088 / 37.356; 4.43× (10/10) | 8.258 / 44.103; 5.18× (10/10) |
| Last (338) | 12.740 / 55.913; 4.44× (10/10) | 15.627 / 61.883; 3.99× (10/10) | 16.357 / 53.888; 3.21× (10/10) | 15.156 / 46.263; 3.10× (10/10) |
| No matching name | 12.483 / 54.095; 4.18× (10/10) | 12.123 / 53.027; 4.35× (10/10) | 15.293 / 45.630; 3.18× (10/10) | 13.462 / 39.250; 2.92× (10/10) |
| Multiple `dev` matches | 35.572 / 137.230; 3.99× (10/10) | 35.417 / 129.072; 3.62× (10/10) | 37.805 / 122.032; 3.08× (10/10) | 39.006 / 115.625; 3.00× (10/10) |
| Actual null (small sample) | 0.498 / 0.930; 1.89× (10/10) | 0.304 / 0.749; 2.58× (10/10) | 2.202 / 2.414; 1.10× (7/10) | 2.007 / 2.207; 1.07× (8/10) |

All 24 median ratios favor the dedicated task API; the two small null JS cells are not strong wins (7/10 and 8/10). The unusually high Native first-record ratio is the result of an early stop in an array with 339 entries versus collecting the complete output; it does not apply to arbitrary full queries or callback-dependent predicates. Middle/last/no-match and many-match cases are included to avoid interpreting a best-case workload as a universal result. Whole-process peak RSS recorded in the raw data is not operator-specific memory and establishes no general memory saving. The Native observations share an approximately 8.5 MiB process floor.

## 2. Equivalent warm full-values queries on both Wasm hosts

Same publicly pinned packages, independent single-package consumers, fixed generated documents of different sizes alternated within each timed evaluation loop. Pre- and post-loop exact values checked. Query compilation outside the timed loop; internal elapsed (wall) time only, with entire-process CPU and wall time recorded separately. 16 cells × 10 paired groups = **320 verified processes**. Here the task is **full selection**, not first/exists.

| Workload | Linear Wasm peer/ours | Wasm-GC peer/ours |
|---|---:|---:|
| small-union | 1.401× (10/10) | 1.112× (7/10) |
| mixed-slice | 1.223× (8/10) | 1.030× (5/10) |
| wide | 1.313× (7/10) | 1.035× (5/10) |
| slice-wide | 0.876× (4/10) | 0.783× (4/10) |
| descendant | 0.747× (1/10) | 0.817× (3/10) |
| deep-singular | 5.867× (10/10) | 3.026× (10/10) |
| mixed-small | 1.829× (10/10) | 1.732× (9/10) |
| bare-slice | 1.702× (9/10) | 1.101× (6/10) |

Our medians are faster in 12 of 16 cells. Both `slice-wide` and `descendant` are slower on both Wasm hosts; those are current limitations, not excluded results. Mixed-host differences and timing noise are significant; this does not establish universal speed across arbitrary inputs.

## 3. Actual minimal deployed artifacts and process startup

Two functionally equivalent small consumers: plain member retrieval and RFC `match` filter. Independent package-only apps with the same module name, strict optimized release, actual unstripped artifact bytes. Ten interleaved pairs per cell, entire process wall and CPU time including runtime startup, document parse, compilation, and evaluation (not merely query speed). All 160 processes printed the expected output. The artifact size is the actual generated executable/script/module, excluding installation size of the SDK/runtime; it is not source package size or a general tree-shaking claim. Whole-process elapsed includes parse+compile+eval and is not a separate cold-compilation measurement. See [prepared values](prepared-values.md#preparation-cost-and-amortization-separate-measured-experiment) for earlier preparation-cost limits; these experiments do not establish cold-compilation superiority.

| Workload | Target | Our / peer artifact (KiB) | Peer / ours whole-process elapsed |
|---|---|---:|---:|
| plain | native | 805.5 / 649.6 | 0.934× |
| plain | js | 813.3 / 500.0 | 0.919× |
| plain | wasm | 177.6 / 182.3 | 1.092× |
| plain | wasm-gc | 194.7 / 146.1 | 0.679× |
| regexp | native | 805.5 / 649.6 | 1.096× |
| regexp | js | 813.4 / 500.1 | 0.817× |
| regexp | wasm | 177.8 / 182.4 | 1.068× |
| regexp | wasm-gc | 194.8 / 146.2 | 0.892× |

The linear Wasm file is slightly smaller for both tasks; the other six artifacts are larger than the peer. Whole-process elapsed medians favor our library in three of eight cells, not the other five. Zero third-party runtime dependencies is a dependency property, not a guarantee of smallest output or fastest cold start.

## 4. Full values on the real dependency lockfile (separate held-out experiment)

The same pinned TypeScript v5.9.3 lockfile (339 sorted top-level dependencies, metadata unchanged) also supports full-value projections, without the earlier first/exists special-purpose API advantage. Five deterministic independent Python expected-value lists cover dense `version`/`dev`, sparse `optional`/`requires`, reverse duplicate `version`, stride, and repeated-index union. Query compilation and document loading are outside the timed loop; both consumers check the entire ordered output before and after timing. Independent optimized release consumer processes on four targets, 10 interleaved pairs per cell: **400/400 verified processes**. These are internal per-query elapsed-time ratios, not compilation or official judging scores.

Each value shows the median within-pair `peer / ours` elapsed time ratio followed by paired wins for our published 0.3.0. Above 1 favors ours; near 1 is not a convincing speed advantage.

| Workload | Returned values | Native | JS | Linear Wasm | Wasm-GC |
|---|---:|---:|---:|---:|---:|
| dense | 678 | 1.094× (8/10) | 0.874× (3/10) | 1.005× (5/10) | 0.886× (3/10) |
| sparse | 188 | 1.476× (9/10) | 1.003× (5/10) | 1.140× (7/10) | 0.986× (4/10) |
| reverse | 678 | 1.052× (6/10) | 0.789× (1/10) | 0.954× (2/10) | 1.098× (8/10) |
| stride | 98 | 1.228× (9/10) | 1.222× (9/10) | 1.123× (6/10) | 1.025× (6/10) |
| union | 6 | 1.429× (8/10) | 0.954× (3/10) | 1.286× (10/10) | 0.711× (1/10) |

Our median is faster in 13/20 cells (Native 5/5, JS 2/5, linear Wasm 4/5, Wasm-GC 2/5), but only seven cells show 8/10 or more paired wins. In particular the dense and reverse JavaScript cases and GC union remain slower than the comparison library. These real-document cases strengthen the evidence that workload and backend matter; they do not imply a universal speed advantage. The full values APIs return equivalent results on all of these cases.

[Additional reproducibility bundle](competitive-real-full-030-repro.zip) contains the five-case source generator, pinned registry hashes, measured raw timings, summary and independent oracle; the original lockfile and packages are acquired separately. SHA-256 `889dafa19225ef27b968f639091e9ee50f6b6984d6ffa74f79d37ca3538e40de`. It is separate from the 1,200-process bundle below. `--quick` runs only a plumbing smoke, not a comparative result.

## Reproduce and audit

Download the [reproducibility bundle](competitive-evidence-030-repro.zip), which includes the actual consumer sources, raw paired timings, fixed package archive hashes, independent expected-value fixture generator and extra missing-field/null/order oracle. It does not redistribute the third-party lockfile or package archives; acquire the exact public files separately. See the bundle README for `--phase first`, `--phase warm`, `--phase footprint`, and `--phase oracle` commands. `--quick` is a smoke test only. The ordinary release/standard validation and public API remain unchanged.

Reproduction bundle SHA-256: `b283d5b6478b4945237cfc3c4bac4f1d29ac93c581de4453a18e618f4e35ec0d`.
