# Normalized path formatting: 0.1.1

RFC 9535 §2.7 requires one canonical spelling for each normalized path. The
change is confined to emitting path strings, not parsing or query execution.
Ordinary name runs are copied together, control characters use the 32 fixed
canonical spellings, and repeated escapes use bounded reusable blocks.
One-digit nonnegative array indices use complete path segments.

The prior release already passed the new independent oracle: 228 paths
generated using Python Unicode scalars with independently expected strings,
then re-selected through the public query API. No prior correctness defect is
claimed. The same strings and values pass on all four targets after the
change. Host-only isolated UTF-16 code-unit compatibility is preserved;
that is not a claim that malformed Unicode is valid JSON.

## Matched input measurements

Seven alternating baseline/candidate process pairs on the same Linux CPU
with a fixed installed SDK, JS and Native release builds. Each row verifies
the expected path and the output checksum. Exact baseline `8385bbe` and
implementation `c03c7d7`, before the subsequent package version and additional
test changes. Use
`python3 tools/benchmark_normalized_paths.py --base 8385bbe --candidate c03c7d7 --out NEW_DIR`
from this Git checkout to reproduce all rows including losses.

| Case | JS baseline → new (µs) | Native baseline → new (µs) |
| --- | ---: | ---: |
| Short single key | 0.064 → 0.077 | 0.096 → 0.091 |
| Ordinary mixed path | 0.337 → 0.185 | 0.250 → 0.195 |
| Long ASCII key | 9.569 → 1.812 | 4.172 → 1.463 |
| Long astral Unicode key | 6.441 → 1.226 | 2.135 → 0.958 |
| Dense control keys | 52.431 → 5.842 | 33.343 → 3.909 |
| Dense backslashes | 2.284 → 0.753 | 2.342 → 0.853 |
| Index-only workload | 0.188 → 0.203 | 0.217 → 0.187 |
| Actual 64-result query paths | 281.454 → 221.188 | 104.669 → 58.256 |

A separate five-pair holdout found an alternating plain/escaped key workload
regressed on JS (5.458 → 8.480 µs) and Native (3.058 → 3.889 µs), and a very
short Unicode key regressed on JS (0.127 → 0.201 µs). Candidate selection kept
the broader long-name improvement rather than an experimental short-key
hybrid that regressed long paths and slowed Native query output.

Actual Native CLI cold-process end-to-end measurements (nine pairs; full
output compared against independent expected paths):

| Workload | Count | Before → after (ms) |
| --- | ---: | ---: |
| Ordinary | 12000 | 11.205 → 11.163 |
| Long member | 4000 | 20.628 → 17.977 |
| Escape-heavy member | 6000 | 33.731 → 27.886 |
| Array indices | 18000 | 8.949 → 8.945 |

These are problem-specific local benchmarks rather than universal speedup
claims. Other backends were validated for correctness but not timed.

## Reproduce correctness

```sh
python3 tools/make_normalized_path_holdout.py
moon test --target js --deny-warn --frozen
# Or use the isolated four-target acceptance runner with pinned inputs.
```

The holdout verifies canonical path formatting and matching values, including
empty members, escapes, Unicode, nested object/array paths and index borders.
Checked-in tests also exercise repeated escapes and raw code-unit
compatibility at boundaries. See [acceptance runner](acceptance-runner.md).
