# Default registry: cold parse benchmark

Default function signatures are initialized only on the first parsed function call. Explicit `FuncRegistry` instances still use the caller's registry. The public parsing API and error semantics are unchanged. This benchmark times repeated **uncompiled queries passed to `parse()`**, not evaluation of precompiled queries or end-to-end CLI execution.

On one Linux cloud host (MoonBit JS and Native release builds, process affinity CPU 2), 7 randomized A1/A2/B triplets for each target and case completed with correct public AST segment counts and selected values. The median ratio is baseline elapsed time divided by candidate elapsed time; >1 means candidate faster. A1/A2 compares two identical baseline processes to show timing noise.

| Query | JS ratio | Native ratio |
|---|---:|---:|
| Simple path | 2.452 | 2.366 |
| Repeated-index union | 1.429 | 1.544 |
| Wildcard | 1.475 | 1.799 |
| Literal filter | 1.390 | 1.559 |
| Function filter | 1.086 | 0.952 |
| Nested function | 1.085 | 0.970 |

The simple case won 7/7 pairs on both targets (process CPU ratios 2.208 and 2.260). Native function controls showed small elapsed regressions and wide A/A variation, so there is no claim that every query became faster. The data is a single-host microbenchmark, not an across-library or official contest score.

[252 individual process records](benchmarks/parser-public-20261227/raw.jsonl) and [summary, including CPU and A/A controls](benchmarks/parser-public-20261227/summary.json). The exact baseline is `2269f8491e33ebad468284875375d509d03e4c5c`. For the measured source, `parser.mbt` SHA-256 was `44327403f77fb02042faa740e4d525aa4d72a201dde15f046c83786adaa395d1` (baseline: `58d3f4d06ca9800c9dd32f8ec0ca7a8a9e951ed8c049accf786f3f23ee892f76`).

## Reproduce

Use a committed checkout containing this change, and the same MoonBit SDK version for both arms. The two clones are created under a new directory outside the checkout. Run on an idle Linux host; replace CPU 2 if unavailable or omit affinity.

```sh
python3 tools/compare_parser_public.py --baseline 2269f8491e33ebad468284875375d509d03e4c5c --candidate HEAD --out /tmp/jsonpath-parse-bench --cpu 2 --trials 7
```

The runner uses the exact same miniature MoonBit program in both clones, compares returned values before and after timing, and stores every result and timing control. It does not use contest data.
