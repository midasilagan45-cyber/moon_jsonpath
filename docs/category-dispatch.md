# Exact Unicode category-name dispatch (isolated comparison)

The category-name mapping is independent from Unicode scalar classification. The non-JS backends use an exact 182-byte table for the 29 accepted two-letter category names, while JS keeps the original string dispatch. All seven major masks, invalid names and the reserved bit in major C are unchanged. The scalar data, regexp compiler and public interface are unchanged.

The independently tested candidate changes only the category-dispatch code and one whitebox test. Exhaustive ASCII names of lengths 1 and 2 (16,512 inputs), the empty and non-ASCII cases, and isolated UTF-16 surrogates are checked against a separate explicit oracle on all four backends. These tests refer to name dispatch, not repeated claims of additional standard test cases.

## Actual minimal consumer artifact sizes

| Consumer | Target | Released 0.3.2 | Isolated candidate | Difference |
|---|---|---:|---:|---:|
| plain | js | 796,152 | 796,152 | +0 |
| plain | wasm | 168,765 | 168,058 | -707 |
| plain | wasm-gc | 187,251 | 186,829 | -422 |
| plain | native | 800,024 | 798,240 | -1784 |
| regexp | js | 796,228 | 796,228 | +0 |
| regexp | wasm | 168,889 | 168,182 | -707 |
| regexp | wasm-gc | 187,377 | 186,955 | -422 |
| regexp | native | 800,024 | 798,248 | -1776 |

Native ELF executable .text decreased from 396,078 to 393,774 bytes (−2,304) in both consumers. The file-size reduction is smaller because ELF segments and sections have alignment and other metadata. Both real consumers returned the exact same JSON in all four backends.

## Independent repeat runs

Each of two rounds measures 5 controlled workloads on 4 targets with ten balanced paired groups (600 actual invocations per round). A stable twin repeats the same reference binary. Timing uses the same SDK and host, CPU 2, one process at a time. Every invocation checks exact expected results. Ratios >1 favor the candidate; pairs are reference / candidate and twin / candidate. No repeated case breached the preregistered >10% regression with at least 8/10 paired losses against both controls, and no persistent RSS growth was observed. Shared-host variability remains visible.

| Target | Workload | Round 1 reference / twin | Round 2 reference / twin | Both-control wins R1/R2 |
|---|---|---:|---:|---:|
| js | direct | 1.067 / 0.981 | 0.965 / 0.861 | 3/10 · 1/10 |
| js | hot | 1.057 / 1.082 | 1.045 / 1.107 | 5/10 · 5/10 |
| js | cold | 1.039 / 1.116 | 0.995 / 0.905 | 4/10 · 3/10 |
| js | invalid | 1.072 / 1.126 | 1.094 / 1.163 | 6/10 · 7/10 |
| js | literal | 1.003 / 0.978 | 1.098 / 1.055 | 2/10 · 6/10 |
| wasm-gc | direct | 2.620 / 2.875 | 4.314 / 4.412 | 10/10 · 10/10 |
| wasm-gc | hot | 2.027 / 1.808 | 1.703 / 1.496 | 10/10 · 9/10 |
| wasm-gc | cold | 1.462 / 1.365 | 1.607 / 1.456 | 7/10 · 7/10 |
| wasm-gc | invalid | 1.616 / 2.048 | 1.916 / 1.887 | 9/10 · 9/10 |
| wasm-gc | literal | 1.047 / 0.954 | 0.914 / 0.958 | 3/10 · 0/10 |
| native | direct | 1.185 / 1.150 | 0.947 / 1.136 | 5/10 · 2/10 |
| native | hot | 1.177 / 1.155 | 1.190 / 1.035 | 6/10 · 6/10 |
| native | cold | 0.882 / 1.035 | 1.375 / 1.145 | 3/10 · 6/10 |
| native | invalid | 1.302 / 1.287 | 0.907 / 1.014 | 5/10 · 4/10 |
| native | literal | 0.947 / 0.768 | 0.929 / 0.954 | 0/10 · 3/10 |
| wasm | direct | 2.756 / 2.858 | 2.234 / 2.735 | 10/10 · 10/10 |
| wasm | hot | 1.757 / 1.758 | 1.523 / 1.622 | 10/10 · 10/10 |
| wasm | cold | 1.111 / 1.140 | 1.068 / 1.190 | 8/10 · 5/10 |
| wasm | invalid | 1.338 / 1.369 | 1.130 / 1.187 | 6/10 · 7/10 |
| wasm | literal | 1.060 / 0.974 | 0.943 / 1.036 | 5/10 · 3/10 |

In particular, the compiled Unicode positive/negated workload is about 1.5–2.0× faster in the Wasm hosts in these runs, while the Native literal and cold-compile controls show noisy or slower medians. This comparison reports the standalone candidate against 0.3.2, not a guarantee for all regexp patterns or a peer-library score.

[Reproduction package](category-dispatch-repro.zip): archive SHA-256 172099cf83788857d0865ce220959c50522835b13e1dde057ebc9e3499e95fe2; exact patch, fixtures, raw pairs, independent summary validator, size receipts and instructions. All archive hashes and both 20-cell summaries independently matched after extraction.
