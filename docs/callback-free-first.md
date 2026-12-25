# Early first/exists on a provably callback-free member comparison

The established evaluator completes filter barriers because user function
extensions can mutate input, registry entries, and public query arrays.
This remains correct but scans/materializes an entire set even for a simple
record condition, e.g. the first event whose status is ERROR.

The optimization is intentionally narrow:
- exactly one filter in the entire query; a child segment with just
  that filter, not a descendant filter or a union containing filters;
- a comparison between one relative named member and a literal, in either
  operand orientation, with the existing comparator for all operators;
- no filters in the prefix (which may be pure unions, wildcards, slices,
  descendant traversal or ordinary names/indices), and only deterministic
  single name/index selectors after the filter.

No callback can execute in this shape. Thus lazy prefix iteration, child
comparison and immediate suffix lookup are equivalent to the old ordered
concatenation for the first result. Missing or wrong-type suffixes continue
to later candidates. A selected JSON null is present and causes success.
Array order, object iteration order and duplicate semantics are inherited
from the existing traversal. All equality, Nothing, ordering, numeric,
and Unicode behavior still use the central comparator. Each row performs
its own map lookup; the prepared comparison avoids reconstructing singular
query/operand handling or a path on every row.

The live AST is inspected each invocation, not cached. All other shapes
(compound logical predicates, function calls including builtins, existence
tests, nested filters, multiple filter stages and branching suffixes) immediately
retain the original full-filter barriers; no speculative re-evaluation.
This restraint follows actual holdouts: more general callback-free probes
sometimes slowed late/missing or mixed workloads. No new signatures or
query-size/resource limit are introduced. Other evaluation APIs are unchanged.

The local benchmark tests real compiled first/exists and independent expected
results, including early/late/miss, short/large, suffix miss, array/object
prefix, builtin-function/compound filter fallback and pure controls. Use an
isolated CPU with the local MoonBit SDK and Node:

    taskset -c 3 python3 tools/benchmark_callback_free_first.py --base 3e45d9b --out /tmp/first-comparison

The benchmark builds exact Git revisions, isolates workloads in separate
processes, and keeps all observed timings. The Python oracle generates
independent values and canonical paths, including missing suffixes, Unicode,
duplicates, reversed prefixes, null and distinct types. Direct regressions
cover builtin replacement, mutating later callbacks, public AST replacement
and comparison orientation. Actual CLI full-file and JSON Lines modes can
verify the same result semantics; overall speedup still depends on JSON
decoding, output and where the first match occurs.

## Measured scope and tradeoffs

Baseline `3e45d9b` and narrow candidate `c8e4116` are compared using the same
compiled queries and documents. A further 17-pair run with randomized
within-pair ordering gave a large early-hit gain (JS first 543.5×, Native
first 7571.7×; all 17 pairs faster). Direct large no-match first was
1.41× and 1.88× respectively. These are in-memory compiled API timings,
not end-to-end application throughput. On a 40,000-record input file,
Native CLI first median 35.60→32.87 ms over 17 pairs (16/17 faster).
Non-target controls do not uniformly improve: in that randomized test JS
compound no-match first paired median 0.917×, multiple-filter first
0.955× (JS) / 0.951× (Native). The old barrier remains in these cases;
compiler layout, warmup and allocation noise can affect measurements.
A further guard before the helper call removed the JS compound-first
loss in one run (1.004×) but saw Native compound exists at 0.824×;
we rejected that extra variant, and did not claim universal speedup.

No changes to the public API or RFC semantics. The exact generated holdout
contains 103 independent cases and the focused test groups preserve
callback order and mutations of exposed ASTs. The narrow implementation
is chosen for the measured direct member comparison workload rather than
expanding speculation to every filter.
