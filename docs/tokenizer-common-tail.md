# Tokenizer common tail (0.3.2 release)

The tokenizer now returns the TokenKind from each matching branch and constructs the Token once at the shared tail. Scalar offsets, after_blank, exact lexical errors, quoted string decoding, signed number parsing and EOF remain the same. No public API changes. On the original compiler-emitted JS function, the repeated constructor/push paths were replaced by the shared operation: 14,675 → 9,256 bytes (−36.9%). This reduction is local codegen, not a universal query performance claim.

Correctness: a frozen prior-tokenizer differential checked 27,946 inputs on each of the four backends, including token sequence, exact errors, offsets, blank flags and numeric bit representation; three additional direct whitebox regression tests preserve explicit expectations without retaining a duplicate old implementation in public runtime/test code.

## Measured footprint
Both tiny public API consumers give the same size savings; their exact outputs are independently checked. Baseline from official anonymous 0.3.1 install. Same SDK and flags.

| Target | 0.3.1 plain bytes | 0.3.2 bytes | Saved bytes |
|---|---:|---:|---:|
| js | 801,571 | 796,152 | 5,419 |
| wasm | 169,969 | 168,765 | 1,204 |
| wasm-gc | 187,586 | 187,251 | 335 |
| native | 804,392 | 800,032 | 4,360 |

## Runtime guard
Two rounds of 40 cells × 10 groups × three arms = 2,400 validated benchmark processes. Higher ratios are faster for the candidate. Both references use identical older artifacts in separate processes. No cell has a repeatable >10% slowdown against both reference invocations with ≥8/10 both-losses. Some cells vary (e.g. early-invalid Wasm-GC, late-invalid Native); retain both rounds and A/A controls rather than selecting favorable results.

| Target | Workload | R1 stable/twin | R2 stable/twin | Both losses R1/R2 |
|---|---|---:|---:|---:|
|js|ordinary|0.945/1.123|1.013/0.887|1/10, 4/10|
|js|wide_union|1.075/1.104|0.976/1.185|2/10, 3/10|
|js|long_segments|1.011/1.202|0.922/0.962|1/10, 5/10|
|js|long_name|0.994/0.944|1.185/0.952|5/10, 2/10|
|js|long_escaped|1.050/0.972|1.199/0.918|2/10, 2/10|
|js|early_invalid|1.076/1.251|1.593/1.089|2/10, 2/10|
|js|late_invalid|1.028/1.012|1.148/0.930|4/10, 3/10|
|js|long_number|1.176/1.049|1.162/0.968|3/10, 3/10|
|js|deep_function|1.325/1.316|0.954/1.019|0/10, 2/10|
|js|long_value_arg|1.021/0.984|1.207/1.324|3/10, 1/10|
|wasm|ordinary|1.043/1.100|1.108/1.108|1/10, 2/10|
|wasm|wide_union|1.079/1.018|0.914/0.917|2/10, 7/10|
|wasm|long_segments|1.052/1.026|0.941/1.010|3/10, 3/10|
|wasm|long_name|0.921/0.942|0.995/1.060|6/10, 4/10|
|wasm|long_escaped|1.030/0.999|1.090/0.972|2/10, 2/10|
|wasm|early_invalid|0.971/1.031|1.116/1.051|3/10, 0/10|
|wasm|late_invalid|0.954/0.988|1.015/0.956|4/10, 3/10|
|wasm|long_number|1.064/0.943|1.079/0.913|2/10, 4/10|
|wasm|deep_function|1.049/1.027|1.223/0.942|3/10, 2/10|
|wasm|long_value_arg|1.082/1.004|1.126/1.132|4/10, 2/10|
|wasm-gc|ordinary|1.083/1.078|1.011/1.065|0/10, 3/10|
|wasm-gc|wide_union|1.020/1.010|0.937/0.965|3/10, 5/10|
|wasm-gc|long_segments|0.915/0.940|1.032/1.075|6/10, 3/10|
|wasm-gc|long_name|1.023/1.056|1.011/1.037|2/10, 3/10|
|wasm-gc|long_escaped|0.982/0.947|0.889/1.289|5/10, 3/10|
|wasm-gc|early_invalid|0.730/0.688|1.168/1.045|5/10, 0/10|
|wasm-gc|late_invalid|0.949/0.973|1.104/1.083|5/10, 3/10|
|wasm-gc|long_number|1.106/0.997|1.204/0.965|2/10, 3/10|
|wasm-gc|deep_function|0.933/0.820|1.010/1.040|6/10, 4/10|
|wasm-gc|long_value_arg|1.126/0.998|1.024/0.899|2/10, 5/10|
|native|ordinary|1.134/1.033|1.082/1.018|4/10, 3/10|
|native|wide_union|0.926/1.099|1.036/1.025|2/10, 3/10|
|native|long_segments|1.022/1.164|0.876/0.931|0/10, 5/10|
|native|long_name|1.139/1.188|1.035/1.155|2/10, 2/10|
|native|long_escaped|1.072/1.098|0.873/1.067|1/10, 4/10|
|native|early_invalid|1.035/1.079|1.045/1.003|3/10, 2/10|
|native|late_invalid|0.866/0.792|0.988/0.978|6/10, 4/10|
|native|long_number|1.135/1.092|1.171/1.055|1/10, 2/10|
|native|deep_function|1.086/1.162|1.012/1.135|2/10, 3/10|
|native|long_value_arg|1.105/1.092|0.913/0.963|0/10, 5/10|

[Raw evidence and reproduction](tokenizer-common-tail-repro.zip), SHA-256 `9dd2b9c09545a75274352bed6f11fab2bf632f76e0b5fb6a81a8fcfc92964903`. Baseline commit `64529f228790366751c494481f09467169190cfe`.

## Real-world full-selection comparison

Exact public 0.3.2 branch versus 0.3.1, its independent A/A twin, and MoonJSON 0.7.0. Same 339-dependency TypeScript lockfile, five fixed oracle lists, 20 cells × 10 groups × 4 arms = 800 correct processes. Higher ratios favor 0.3.2. No cell met the >10% loss against both references with at least 8/10 both losses guard. Median ahead of the peer in 13/20 cells; this is not a universal speed advantage.

| Target | Case | 0.3.1 / new | Twin / new | Peer / new | New wins vs peer |
|---|---|---:|---:|---:|---:|
| js | dense | 1.049 | 1.064 | 0.890 | 3/10 |
| js | sparse | 0.963 | 0.908 | 0.992 | 5/10 |
| js | reverse | 1.003 | 0.961 | 0.845 | 0/10 |
| js | stride | 1.010 | 1.090 | 1.348 | 10/10 |
| js | union | 0.889 | 0.874 | 1.071 | 6/10 |
| native | dense | 1.056 | 0.936 | 1.077 | 9/10 |
| native | sparse | 0.990 | 1.013 | 1.238 | 9/10 |
| native | reverse | 1.095 | 1.077 | 1.108 | 8/10 |
| native | stride | 1.058 | 0.989 | 1.162 | 9/10 |
| native | union | 1.049 | 0.935 | 1.419 | 10/10 |
| wasm | dense | 1.052 | 1.110 | 1.038 | 7/10 |
| wasm | sparse | 1.021 | 1.021 | 1.123 | 8/10 |
| wasm | reverse | 0.871 | 1.018 | 0.884 | 4/10 |
| wasm | stride | 0.965 | 0.971 | 1.214 | 8/10 |
| wasm | union | 1.053 | 0.994 | 1.263 | 10/10 |
| wasm-gc | dense | 0.904 | 0.981 | 0.851 | 2/10 |
| wasm-gc | sparse | 1.089 | 1.063 | 0.997 | 5/10 |
| wasm-gc | reverse | 1.003 | 0.954 | 1.097 | 6/10 |
| wasm-gc | stride | 1.032 | 1.133 | 1.054 | 7/10 |
| wasm-gc | union | 1.029 | 0.998 | 0.864 | 2/10 |

[Raw results, build scripts and independent validator](tokenizer-real-full-032-repro.zip), SHA-256 `4cba49915338b8c2e685ccfe1b9324398f50349315fce16d7edab7843c4f7b02`.
