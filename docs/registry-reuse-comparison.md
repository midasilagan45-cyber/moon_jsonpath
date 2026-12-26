# Reusing an existing compiled query and function registry

The published `0.2.6` already permits a caller to keep an explicit `FuncRegistry` alongside a compiled query. It avoids constructing the default registry for every evaluation and can retain the bounded I-Regexp cache. This is a usage recommendation, **not** a new release, an optimization of the default API, or a universal ranking. Registries are mutable; callers should manage ownership and avoid unintended concurrent mutation.

```moonbit
let registry = @jsonpath.FuncRegistry::default()
let q = @jsonpath.parse("$.events[4,0,4,-1].id", registry=registry)
let values = q.eval_values(document, registry=registry)
```

[Reproduction bundle, raw results and adapter](registry-reuse-repro.zip). The earlier [fixed-release comparison](public-api-comparison.md) gives the complete baseline, including its weaker workloads.

## Recorded public-package comparison, 2026-12-26

Same locked SDK, official `midasilagan45-cyber/jsonpath@0.2.6` and `moonbitstack/moonjson@0.7.0`, 5,000 synthetic records, identical expected outputs; five randomized paired trials, five arms (including both identical-binary controls), 250 processes. Ratios are paired medians greater than 1 when the explicit reuse mode is faster. All measured cells retained.

| Backend | Warm workload | Default/reuse | Peer/reuse | Default A/A | Reuse A/A |
|---|---|---:|---:|---:|---:|
| js | union-repeat | 1.961 | 1.183 | 0.949 | 1.159 |
| js | all-values | 1.109 | 1.050 | 0.950 | 1.027 |
| js | level-filter | 1.095 | 1.533 | 1.126 | 1.014 |
| js | slice-sample | 1.036 | 0.961 | 0.877 | 1.008 |
| js | combined-filter | 0.980 | 0.743 | 1.751 | 0.772 |
| native | union-repeat | 2.270 | 0.899 | 1.091 | 1.072 |
| native | all-values | 1.046 | 0.880 | 0.985 | 1.041 |
| native | level-filter | 0.894 | 3.008 | 0.966 | 0.904 |
| native | slice-sample | 1.245 | 0.827 | 0.781 | 0.915 |
| native | combined-filter | 0.975 | 0.996 | 0.972 | 0.926 |

## Independent rebuilt-consumer recheck

Three additional randomized trials per cell, 90 processes on six workload cells. The two evaluated API modes were rebuilt from the same freshly installed package. The host had measurable variance; do not infer that the JS peer/reuse advantage in the first run is stable. Both runs agree that repeated union improves versus our own default API. All recorded cells follow.

| Backend | Warm workload | Default/reuse | Peer/reuse | Default A/A | Reuse A/A |
|---|---|---:|---:|---:|---:|
| native | union-repeat | 1.716 | 0.606 | 0.945 | 0.848 |
| native | level-filter | 0.905 | 2.330 | 1.458 | 0.834 |
| native | all-values | 0.914 | 0.453 | 0.635 | 0.588 |
| js | union-repeat | 1.513 | 0.706 | 0.714 | 0.804 |
| js | level-filter | 1.213 | 0.786 | 1.059 | 0.711 |
| js | all-values | 0.882 | 0.718 | 1.427 | 1.213 |

The practical gain is the repeated four-output union compared with the same module's default mode: Native 2.270× then 1.716×, JS 1.961× then 1.513×. Peer relative timing varies and the full-value and slice workloads still need work. There is no claim of a broad speed lead. The exact reuse example also successfully ran on all four targets with two different JSON documents.

## Portable driver short check

30 additional real processes, repeated union only, three paired trials per target. This checks the provided driver; it is not a separate official ranking.

| Backend | Default/reuse | Peer/reuse | Default A/A | Reuse A/A |
|---|---:|---:|---:|---:|
| native | 2.212 | 0.706 | 0.917 | 1.240 |
| js | 1.241 | 0.836 | 1.062 | 0.949 |
