# Count on singular paths: focused candidate evidence

The built-in count implementation can compute cardinality without producing Node/path values for a callback-free singular prefix and terminal wildcard. Its immutable private implementation identity and current runtime signature gate the optimization; a custom registered function, replaced spec, unsupported path or any reachable callback retains the old evaluator. The implementation shares the existing filter reduction scanner rather than materializing a duplicate AST traversal. An absent singular prefix terminates with count zero because there are no nodes for any later selector or callback. Actual legacy public field reading, destructuring, invocation and alias/override paths were separately checked; constructing or mutating private state is not newly exposed.

## Exact paired primary workload

The same deterministic projected Kubernetes OpenAPI source, data, original expression, independent oracle and public API used in the released 0.3.2 comparison. The count predicate selects 46 required arrays from 424 candidate array nodes. These are exact same-workload comparisons against 0.3.2 (two independent executions of the same binary) and MoonJSON 0.7.0. Each of the two rounds contains ten balanced four-arm groups on four targets (160 actual invocations each); all outputs and independent selected value count pass. Numbers >1 favor the isolated combination; ratios refer to earlier time divided by candidate time. A separate Unicode category dispatch optimization offsets deployment-code growth; this evidence is for the combination, not a stand-alone count-only release.

| Target | Round 1 baseline/twin/peer | Round 2 baseline/twin/peer | Pooled baseline/twin/peer | Both baseline wins |
|---|---:|---:|---:|---:|
| js | 2.223 / 2.229 / 1.116 | 2.296 / 2.348 / 1.220 | 2.258 / 2.264 / 1.155 | 20/20 |
| wasm-gc | 1.434 / 1.473 / 1.028 | 1.586 / 1.585 / 1.077 | 1.469 / 1.528 / 1.068 | 18/20 |
| native | 2.160 / 2.260 / 1.144 | 2.187 / 2.271 / 1.119 | 2.175 / 2.271 / 1.134 | 19/20 |
| wasm | 2.507 / 2.312 / 1.128 | 2.306 / 2.278 / 1.042 | 2.360 / 2.309 / 1.057 | 19/20 |

The primary gate was set before measurement: at least three targets >1.5× against both controls with >=8/10 paired wins in each round, and at least two targets pooled >=1.05× against the peer. The candidate passed this specific gate. Neither this table nor the deployment measurements establish overall peer superiority. Broader independent workload and regression testing is required before release.

## Actual minimal consumer payload sizes

| Consumer | Backend | 0.3.2 | Candidate | Bytes difference |
|---|---|---:|---:|---:|
| plain | js | 796,152 | 799,673 | +3521 |
| plain | wasm | 168,765 | 168,658 | -107 |
| plain | wasm-gc | 187,251 | 187,197 | -54 |
| plain | native | 800,024 | 798,336 | -1688 |
| regexp | js | 796,228 | 799,749 | +3521 |
| regexp | wasm | 168,889 | 168,782 | -107 |
| regexp | wasm-gc | 187,377 | 187,323 | -54 |
| regexp | native | 800,024 | 798,336 | -1688 |

All sixteen output comparisons were exact. Maximum measured growth was 0.443%, below the fixed 0.5% guard. Native code text and overall artifact size both decreased (−832 and −1688 bytes, respectively).

## Full projected OpenAPI comparison

An additional independent 32-cell matrix (8 queries × 4 backends × 10 paired four-arm groups = 1,280 actual executions) uses the same pinned published source and independent expected values. All complete outputs, raw process counts and all 32 summary records were independently rechecked. The candidate led the peer by the median paired ratio in 23/32 cells (JS 2/8, Wasm-GC 6/8, Native 8/8, linear Wasm 7/8). The earlier published 0.3.2 independent comparison had 20/32 median leads; these are separate runs and individual timing variation must be considered. The JS count cell in this third run was close to parity rather than the lead measured in the two focused runs. All slower cells remain visible. No broad cell had both controls more than 10% faster and at least 8/10 paired losses, and no cell had 8/10 paired RSS increases greater than 10% over both controls. This is not a universal performance claim.

| Target | Workload | Reference / candidate | Twin / candidate | Peer / candidate | Both-control wins |
|---|---|---:|---:|---:|---:|
| js | required3 | 2.153 | 2.545 | 0.998 | 10/10 |
| js | all_ops | 0.961 | 0.994 | 0.872 | 3/10 |
| js | list_ops | 1.018 | 0.993 | 1.085 | 3/10 |
| js | kinds | 0.994 | 1.037 | 0.968 | 4/10 |
| js | response200 | 0.878 | 0.973 | 0.939 | 3/10 |
| js | arrayrefs | 0.939 | 0.995 | 0.750 | 1/10 |
| js | pod_type | 1.056 | 0.927 | 1.515 | 4/10 |
| js | all_types | 1.139 | 0.993 | 1.000 | 4/10 |
| wasm-gc | required3 | 1.619 | 1.541 | 1.036 | 10/10 |
| wasm-gc | all_ops | 1.164 | 1.120 | 1.024 | 6/10 |
| wasm-gc | list_ops | 0.998 | 1.125 | 1.233 | 5/10 |
| wasm-gc | kinds | 1.250 | 1.030 | 0.943 | 8/10 |
| wasm-gc | response200 | 1.034 | 1.108 | 1.083 | 6/10 |
| wasm-gc | arrayrefs | 0.998 | 1.071 | 1.174 | 5/10 |
| wasm-gc | pod_type | 1.092 | 1.041 | 1.436 | 6/10 |
| wasm-gc | all_types | 0.999 | 1.017 | 0.815 | 3/10 |
| native | required3 | 2.145 | 2.321 | 1.177 | 10/10 |
| native | all_ops | 0.989 | 0.993 | 1.131 | 1/10 |
| native | list_ops | 1.066 | 1.032 | 1.352 | 5/10 |
| native | kinds | 0.973 | 1.131 | 1.548 | 4/10 |
| native | response200 | 0.909 | 1.007 | 1.247 | 3/10 |
| native | arrayrefs | 1.053 | 1.075 | 1.194 | 5/10 |
| native | pod_type | 0.879 | 0.964 | 2.378 | 1/10 |
| native | all_types | 1.031 | 0.922 | 1.340 | 3/10 |
| wasm | required3 | 2.641 | 2.419 | 1.048 | 10/10 |
| wasm | all_ops | 1.035 | 0.947 | 1.059 | 3/10 |
| wasm | list_ops | 0.954 | 1.025 | 1.337 | 3/10 |
| wasm | kinds | 0.896 | 0.990 | 1.371 | 2/10 |
| wasm | response200 | 0.968 | 0.941 | 1.261 | 4/10 |
| wasm | arrayrefs | 1.032 | 1.005 | 1.112 | 6/10 |
| wasm | pod_type | 0.943 | 1.017 | 2.694 | 2/10 |
| wasm | all_types | 0.919 | 0.953 | 0.810 | 1/10 |

## Additional regression controls

Seven distinct auxiliary workloads (explicit Nodes arguments, dynamic regexp and custom callbacks, ordinary parsing, simple/mixed compiled filter, scalar length comparisons), four targets, ten balanced paired groups each: 840 actual invocations, no errors or nonempty stderr, all exact results. All 28 summaries independently rederived, no cell reached the frozen both-control performance or RSS regression guard. The combination preserves the original public fields and externally verified registry behavior. See the independent [category dispatch evidence](category-dispatch.md) for the standalone size and Unicode comparison.

[Combined reproduction package](count-category-repro.zip), SHA-256 `7d4f2ee6d4370b0edcc455a585af492e5957425f1f20cda1e3a0a58707dcb387`, contains the exact code patch, source generators, manifest and harness sources, complete primary/broad/auxiliary measurements, size receipts and the independent validator. The archived file hashes and all aggregate results were recomputed after extracting into a clean directory.
