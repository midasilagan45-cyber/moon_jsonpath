# Runtime extension type contract / 宿主函数类型契约

This robustness update is against the public parent `af6e6f4`. RFC 9535
requires appropriately typed function extensions; switching registries or
mutating host metadata is a host API concern, not a new RFC requirement.
The parser and public signatures are unchanged.

## Observed failure and behavior

Before invoking a registered host callback, the engine checks the actual
evaluated argument count and value variants against the runtime specification.
A callback whose result conflicts with its declared type yields `Nothing`
(`FuncValue::Value(None)`). An invalid argument prevents the incompatible
outer invocation; already-evaluated nested callbacks retain their existing
order. A bare, single filter query `@` or `$` produces the declared argument
type without invoking another callback, so that path can avoid a redundant
argument check; its callback result is still checked.

This does not promise that arbitrary user-supplied callback bodies cannot
trap, nor that different registries must have identical signatures. Valid
runtime coercions still work; malformed runtime values are no longer
passed across the incompatible boundary.

Frozen real parent JS failures (0/3) and final candidate (3/3):
- A literal Value sent to a callback declaring LogicalType, including
  the 80-level continuation scheduler.
- A function declared LogicalType returning a nonempty Nodes value was
  incorrectly accepted as true.
- A prior argument's callback mutates another parameter's type without
  changing its array length; the previously evaluated argument no longer
  matches. Direct and scheduled paths are tested.

## Reproduction and measurements

Run the usual 12 fixed holdout generators and the upstream 753 CTS cases
according to [validation](validation.md) and [mixed filter barriers](mixed-filter-barriers.md).
On the fixed SDK all four targets passed 3,429/3,429 (plus CLI 240/240
and both external consumers, all four targets). Regular suites are 193.
This is local engineering verification only.

Same source benchmark (JS release, one pinned core, 7 independent
alternating process measurements; median microseconds/query):
| Case | Parent | Candidate |
| --- | ---: | ---: |
| host_func_values (8,000 callbacks) | 727.47 | 825.44 |
| ordinary_filter_values | 0.263 | 0.267 |
| ordinary_filter_paths | 0.882 | 0.869 |
| ordinary_filter_first | 1.445 | 1.471 |

The host-callback stress case incurs ~13.5% cost for defensive runtime type
validation. Two alternative guard implementations were measured and retained
~19.8% and ~24.7% host-callback costs in their paired trials; the simpler
safe bare-query fast path reduced that overhead. Ordinary filters without
host callbacks remain near parity in the final measured runs. This is a
correctness fix, not an unconditional optimization; all compared runs
validated their results and callback counts.
