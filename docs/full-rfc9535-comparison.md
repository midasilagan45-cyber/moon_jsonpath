# Full pinned RFC 9535 CTS: two published JSONPath APIs

**Recorded on 2026-12-28 (Beijing).** [Reproduction bundle and all raw results](full-rfc9535-comparison-repro.zip), SHA-256 **bbc0af52988f9bc5745b8abc24cb6014addbee511b7edc8389f6e8c947fa82f4**.

## Scope and method

- Corpus: the upstream [JSONPath compliance-test-suite revision 9c3681e](https://github.com/jsonpath-standard/jsonpath-compliance-test-suite/tree/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be), exact snapshot SHA-256 9041d15d892e65c6ded600581abed3c2fa988c3987e4dff91db90e5a2eede858. 483 valid and 270 invalid-selector cases; no filtering or exclusions.
- Exact published packages: [midasilagan45-cyber/jsonpath 0.2.8](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath) and [moonbitstack/moonjson 0.7.0](https://mooncakes.io/docs/moonbitstack/moonjson). Mooncakes archive hashes and all transitive dependencies are locked in the bundle. SDK 0.1.20261218, compiler v1.0.0-rc3+59b6157b9.
- Valid cases: this library's query API returns values and normalized paths; its query_values and compiled eval_values must also agree exactly with node values. MoonJSON's public path.select is checked against the same accepted alternatives **for values only**. Invalid cases: this library's parse and MoonJSON's path.compile must reject.
- The same harness was built using the released source, then from the actual hash-verified anonymous registry archives, and again from the standalone reproducer with the verified cache. All results matched byte for byte on four backends. No competitor source modifications.

## Results (technical regression test, not official contest score)

| Backend | jsonpath valid | jsonpath invalid rejected | jsonpath total | MoonJSON valid | MoonJSON invalid rejected | MoonJSON total |
|---|---:|---:|---:|---:|---:|---:|
| JS | 483/483 | 270/270 | 753/753 | 477/483 | 268/270 | 745/753 |
| Wasm | 483/483 | 270/270 | 753/753 | 477/483 | 268/270 | 745/753 |
| Wasm-GC | 483/483 | 270/270 | 753/753 | 477/483 | 268/270 | 745/753 |
| Native | 483/483 | 270/270 | 753/753 | 477/483 | 268/270 | 745/753 |

The eight observed differences, consistent across all four backends:

| Zero-based CTS case | Description | MoonJSON public API result |
|---:|---|---|
| 543 | match: caret is an ordinary character | value mismatch |
| 544 | match: dollar is an ordinary character | value mismatch |
| 545 | match: caret in the middle | value mismatch |
| 546 | match: dollar in the middle | value mismatch |
| 571 | search: caret is an ordinary character | value mismatch |
| 572 | search: dollar is an ordinary character | value mismatch |
| 599 | filter: space inside a singular index segment is invalid | compile accepted |
| 600 | filter: space inside a singular name segment is invalid | compile accepted |

The regular expression cases assess [RFC 9485](https://www.rfc-editor.org/rfc/rfc9485) semantics, rather than conventional anchor interpretations. The whitespace cases assess the singular-query grammar.

All 753 case IDs and results, including passes, are in the bundle; all four programs exited successfully. Reproduce using the pinned public packages with no account; the cached-archive offline workflow was executed end to end. The runner also supports obtaining public packages into a fresh registry cache.

These results concern the assessed JSONPath API and exact versions, not the whole MoonJSON library, all possible inputs, or universal performance superiority. Some measured speed comparisons still favor MoonJSON: see [public API performance evidence](public-api-comparison.md).
