# Prepared value queries / 预编译值查询

Use `prepare_values` to apply one query to multiple documents when you only need values. For one document, call `query_values`. Use `query` to retain normalized paths.

## Usage

After preparing an expression once, evaluate it on multiple documents without reparsing:

    let program = @jsonpath.prepare_values("$.events[4,0,4,-1].id")
    let first = program.eval_values(first_doc)
    let second = program.eval_values(second_doc)

Each call returns a new array and reads the current document. The elements can still refer to the same JSON objects as the input. No documents or results are cached.

For explicit registry ownership (or custom extensions), provide a registry when preparing, and optionally an explicit runtime override:

    let registry = @jsonpath.FuncRegistry::default()
    let program = @jsonpath.prepare_values("$[?match(@.name,'a.*')].name", registry=registry)
    let values = program.eval_values(document)

A fallback program retains the supplied mutable registry by reference, or a new per-instance default registry, including its bounded regex compilation cache. Registering, replacing, removing functions or changing their parameter definitions remains visible according to the existing runtime type contract. An explicit runtime registry overrides the retained one for that call. Callers must manage ownership; this API does not promise safe concurrent mutation of a shared registry. Normal synchronous reentry is supported by the underlying evaluator.

## Execution routes and limits

The opaque `PreparedValueQuery` holds its own query tree or specialized value plan. A fallback plan retains the registry. The caller cannot mutate the private query through `Query.segments`. All paths share the same lexer.

- Deterministic name/index paths: iterative fixed-atom evaluation. Index conversion happens only during preparation, with checked exact Int32 bounds; out-of-range indices match no nodes.
- Short Child name/index unions: at most 16 query segments; fixed choices and preclassified deterministic prefix/suffix, bounded recursive streaming into one result array, retaining order and repeated matches.
- Short pure Child wildcard/slice: preclassified choices, original slice semantics using the current array length, current object iteration order. Zero step, negative bounds, missing values and actual JSON null are preserved.
- In the Git version, a default field filter under 64 tokens can reuse a compact plan and a bounded pattern cache. The input can include one descendant member immediately before the filter. The tests use a single field of the current item, comparisons with literals, and the standard `match` or `search` with a constant pattern. A conjunction keeps its original test order. The [single-use study](prepare-once.md) compares fresh preparation, direct calls and reuse. The [earlier study](prepared-field.md) covers the original two-pass implementation.
- Other filtered queries, other descendant paths and long branching queries run through `Query.eval_values`. Preparing a field filter with any explicit registry uses this route too. Overriding the registry for one evaluation uses the validated general query, preserving callbacks and leaving the default plan and its private cache untouched.

The field plan uses direct traversal for the first 16 container levels and an iterative cursor for the remaining subtree. The short field grammar accepts only complete, well-typed expressions for the default functions. It constructs the equivalent public query tree for runtime overrides. An unsupported shape restarts the general parser at the first token, including the normal type and syntax diagnostics. These plans can allocate memory. Hosts that accept untrusted input should set their own resource limits.

## Original pure Child study

The candidate was checked on the complete fixed 753-case upstream RFC 9535 CTS with an independent adapter that also compares the new prepared values to existing compiled/direct/nodes values and confirms invalid selectors are rejected. Four target results matched the existing stable report byte-for-byte. Additional directed tests cover mutable registries and callback reentry, duplicate/null/alias behavior, Int32/Int64 index boundaries, 15/16/17 nested branches and same-input mutation (array length and object insertion order).

Warm timing is performed using the same official SDK, same two documents per case (5000 and 128 records with different values), alternating documents, each arm precompiled once outside a timed loop, 10 balanced groups per shape. Five arms distinguish existing default, two independently built identical stable Query implementations with a reused registry, Prepared, and peer MoonJSON Path.compile/select.

The observed medians of paired CPU ratios below use the actual local candidate (not registry release or competition score); larger than one favors Prepared. A/A' is the two independent reused stable builds and exposes host/code-layout variability.

| Target | Workload | Stable reused / Prepared | A' reused / Prepared | Peer / Prepared | Both stable bases slower |
|---|---|---:|---:|---:|---:|
| JS | Repeated index union | 2.291 | 2.706 | 2.459 | 10/10 |
| JS | Singular | 3.692 | 3.589 | 6.966 | 9/10 |
| JS | Nested union | 2.025 | 1.968 | 1.854 | 9/10 |
| JS | Wide values | 0.826 | 0.960 | 1.677 | 4/10 |
| JS | Slice | 1.359 | 1.040 | 1.229 | 5/10 |
| JS | Filter | 0.702 | 0.956 | 1.949 | 1/10 |
| Native | Repeated index union | 1.778 | 2.079 | 1.393 | 10/10 |
| Native | Singular | 2.569 | 2.480 | 4.355 | 9/10 |
| Native | Nested union | 2.650 | 2.777 | 1.877 | 10/10 |
| Native | Wide values | 1.942 | 2.085 | 1.332 | 10/10 |
| Native | Slice | 2.119 | 1.878 | 1.197 | 10/10 |
| Native | Filter | 1.062 | 0.930 | 2.348 | 4/10 |

All 12 reported median paired CPU ratios (six workloads × two targets) exceeded 1 in this warm run; individual pairs did not all win, but some controls vary substantially (JS wide A/A' 0.688, filter 0.761). This is not a universal comparison of the full MoonJSON library or all JSONPath expressions, and it does not establish a cold preparation advantage. Preserve existing public API usage where it is more appropriate. Independent holdout results and preparation costs follow.


## Preparation cost and amortization (separate measured experiment)

The following CPU time medians include constructing and retaining the parsed/prepared object. Each timed arm executed the public parser/prepare or peer compile repeatedly, with identical retention overhead; these are not warm evaluation times. The break-even estimate divides the median additional preparation time above an already reused stable registry by the separate measured median per-call warm saving. It is an approximation, not a guarantee; — means a positive warm saving was not observed in that comparison.

| Target | Workload | Stable parse with reused registry µs | Prepared compile µs | Peer compile µs | Approx. evaluations to amortize vs stable reuse |
|---|---|---:|---:|---:|---:|
| js | union | 4.307 | 8.883 | 2.698 | 7 |
| js | singular | 2.151 | 6.760 | 2.085 | 20 |
| js | nested | 6.311 | 21.108 | 3.006 | 8 |
| js | dense | 1.870 | 6.158 | 1.051 | — |
| js | slice | 1.617 | 6.979 | 1.310 | 1* |
| js | filter | 2.665 | 5.020 | 1.477 | — |
| native | union | 1.490 | 2.277 | 0.514 | 3 |
| native | singular | 1.487 | 2.990 | 0.542 | 9 |
| native | nested | 3.608 | 3.611 | 1.079 | 1 |
| native | dense | 1.754 | 4.493 | 0.619 | 1 |
| native | slice | 2.140 | 3.355 | 0.687 | 1 |
| native | filter | 3.089 | 3.885 | 1.707 | 1* |

For repeated pure queries, the preparation cost is usually small relative to repeated execution savings in the measured workloads; for one-off queries, or fallback cases with no measured improvement, use the existing API. This library does not claim faster cold compilation than MoonJSON.

*The arithmetic estimate is 1, but the warm gain against both identical-source controls was not established; do not interpret this as a demonstrated break-even.*

## Independent holdout (seven additional shapes per target)

A separate run used 10 balanced groups per shape, including small mixed arrays, deep paths, wide outputs and a descendant fallback. All outputs matched exactly. The same five arms were used; every timed group prepared outside timing. Ratios are medians of the within-group CPU ratios, not ratios of median CPU times.

| Target | Workload | Stable reuse / Prepared | A' reuse / Prepared | Peer / Prepared |
|---|---|---:|---:|---:|
| JS | Small union | 1.926 | 2.501 | 2.975 |
| JS | Mixed slice | 1.610 | 1.454 | 1.640 |
| JS | Wide (60k outputs) | 1.545 | 1.773 | 1.402 |
| JS | Wide slice | 1.130 | 0.986 | 0.804 |
| JS | Descendant fallback | 0.890 | 0.848 | 1.029 |
| JS | Deep singular | 2.495 | 2.605 | 10.593 |
| JS | Small mixed | 1.441 | 1.125 | 1.980 |
| Native | Small union | 2.266 | 2.206 | 1.696 |
| Native | Mixed slice | 3.187 | 2.900 | 1.283 |
| Native | Wide (60k outputs) | 2.566 | 2.467 | 1.952 |
| Native | Wide slice | 2.858 | 2.506 | 1.417 |
| Native | Descendant fallback | 1.108 | 1.036 | 0.788 |
| Native | Deep singular | 2.093 | 2.189 | 6.399 |
| Native | Small mixed | 1.113 | 1.263 | 1.852 |

12 of 14 peer median ratios exceed one on this separate holdout; JS wide slice and Native descendant are slower than the peer. JS dense/filter and descendant work do not show consistent advantage over the best existing reused-registry interface. Prefer the existing Query API for one-off, filter and descendant queries where appropriate. For repeated pure paths, choose the prepared API based on your own workload. The original interface remains available unchanged.

Raw timings, exact harnesses, source and registry hash locks and a reproduction script are available in [the reproducibility bundle](prepared-values-repro.zip). The full CTS result rows are included; the pinned upstream source fixture is in [the full CTS bundle](full-rfc9535-comparison-repro.zip).
