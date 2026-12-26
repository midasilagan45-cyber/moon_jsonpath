# Real-data workflow: offline Kubernetes OpenAPI catalog audit

This is a read-only query example using a **real published API specification**, not a request to a Kubernetes cluster or a security/validation assessment. It shows how the JSONPath command-line interface locates operation IDs and schema members in a multi-megabyte document, with RFC normalized locations and full values suitable for a developer's follow-up.

Input: Kubernetes v1.34.0 [`api/openapi-spec/swagger.json`](https://github.com/kubernetes/kubernetes/blob/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json), source commit `f28b4c9efbca5c5c0af716d9f2d5702667ee8a45`, upstream [Apache-2.0 LICENSE](https://github.com/kubernetes/kubernetes/blob/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/LICENSE). The file is not redistributed here; download it separately from the pinned public repository. Kubernetes [official API documentation](https://kubernetes.io/docs/concepts/overview/kubernetes-api/) describes OpenAPI v2 and v3. This fixed v2 artifact is used as a versioned, reproducible example; this does not imply its schema captures all runtime validation rules or that v1.34.0 is current.

- Exact input: **3,828,201 bytes**, SHA-256 `d3b0cdc2fda15c753206d25ab459dc7c12df64e2fd652b6809687471ea751c37`; 534 API paths, 1,062 operation IDs, 730 definitions.
- Evaluated module: `jsonpath@0.2.6` runtime, fixed SDK `moon 0.1.20261218`, `moonc rc3+59b6157b9`. The separate public-API comparison uses synthetic documents; this is an independent real-data example.
- Six queries were run via the actual Native and linear Wasm file-input CLI. For each, the independent Python standard-library reference traverses the source JSON and compares every normalized location and complete matched value as a multiset (object iteration order is not an RFC guarantee). Wasm file access is read-only and scoped to the supplied data directory. JS and Wasm-GC are not part of this file-input measurement.

| Case | Query use | Native matches | Wasm matches |
|---|---|---:|---:|
| list-operation-ids | regex filter for `list...` operation IDs | 122 | 122 |
| at-least-three-required-fields | query schema definitions with ≥3 required properties | 46 | 46 |
| group-version-kind | locate Kubernetes kind metadata in schema definitions | 183 | 183 |
| response-200 | locate operations declaring a 200 response | 1060 | 1060 |
| pod-containers | exact member in the PodSpec schema | 1 | 1 |
| array-ref-properties | extract referenced item schemas for array properties | 324 | 324 |

All 12 invocations succeeded, **1,736 matches per backend** (3,472 cross-target checks, not unique test cases). The two backends also emitted identical output bytes per case in this run. These are evaluated against the static API description only, not guarantees of API availability or security.

Example output, first matched value from the `list...` query:

```json
{"path":"$['paths']['/api/v1/componentstatuses']['get']['operationId']","value":"listCoreV1ComponentStatus"}
```

## Reproduce

Run from a clean repository checkout using the SDK version above, Python 3 and a Unix-like shell. The only network step below is downloading the public input; the checker and queries run locally.

```sh
work=$(mktemp -d)
curl --fail --location \
  'https://raw.githubusercontent.com/kubernetes/kubernetes/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json' \
  -o "$work/kubernetes-v1.34.0-swagger.json"
moon build --release --target native --frozen --deny-warn -j 1 cmd/query
moon build --release --target wasm --frozen --deny-warn -j 1 cmd/query
python3 docs/real-openapi-audit.py \
  --data "$work/kubernetes-v1.34.0-swagger.json" \
  --native _build/native/release/build/cmd/query/query.exe \
  --wasm _build/wasm/release/build/cmd/query/query.wasm \
  --moonrun "$(command -v moonrun)" --out "$work/results"
```

The script refuses a different input checksum and does not overwrite an existing output directory. The verifier uses explicit exit, output-shape, count, and content checks rather than Python assertions, so these checks remain active under `python3 -O`. To exercise the rejection gate itself (POSIX, same pinned input, no real query processes required):

```sh
python3 docs/real-openapi-audit-negative.py --data "$work/kubernetes-v1.34.0-swagger.json"
```

The synthetic negative controls cover nonzero exit, stderr, malformed JSON, wrong output type, wrong match count, wrong value at the correct count, and a wrong input checksum, in both regular and optimized interpreter modes. They must all be rejected; they are not measurements of JSONPath correctness or performance. The report and per-case actual/reference output are local artifacts. See [reproduction source](real-openapi-audit.py) and [recorded receipt](real-openapi-receipt.json). The times in the receipt are one actual run including process startup, input parsing and output; not a performance benchmark.
