# JSON Lines / 0.2.0 workflow validation

The `--jsonl` option compiles one query and applies it independently to each physical JSON line. On Native and linear Wasm, a real process was observed emitting a line of results before its input pipe was closed. Node.js and Wasm-GC support inline input only. A malformed later record preserves prior complete lines when the destination remains writable. Blank lines, a leading byte order mark at any record, and malformed UTF-8 are rejected; LF/CRLF and a final line without a newline are supported. See the full [CLI contract](query-cli.md).

## Same-record comparison

The synthetic workload has `payload.id`, `payload.status`, `payload.message` and a variable-length detail field. The old route loads a JSON array and extracts all IDs; the new route reads one record at a time and emits a `{line,result}` envelope. All extracted IDs and physical row numbers are independently checked. Output sizes differ, so this is a workflow benchmark, not a claim of uniform algorithmic speedup. Each cold Native process is measured on Linux, seven alternating trials, with peak RSS from a small freshly started measuring process rather than inherited memory from the fixture generator.

| Dataset | Records | Array input bytes | JSONL input bytes | Array output bytes | JSONL output bytes |
|---|---:|---:|---:|---:|---:|
| Larger records | 6000 | 11985781 | 11985780 | 28892 | 177783 |
| Short records | 32000 | 4713781 | 4713780 | 180892 | 1001784 |

The initial independent release measurement compared the baseline `5484bb1` with the functional candidate `33a515f` (the released `3e45d9b` only changes the module version and README):

| Case | Baseline array median ms / peak KiB | New ordinary array median ms / peak KiB | New JSONL median ms / peak KiB |
|---|---:|---:|---:|
| 100 records | 2.441 / 4416 | 2.140 / 4416 | 2.844 / 4416 |
| 6000 larger records | 59.364 / 70952 | 61.155 / 71016 | 65.972 / 4412 |
| 32000 short records | 55.599 / 52448 | 58.325 / 52316 | 189.795 / 4412 |

The 6000-record case drops from about 69.3 MiB to 4.3 MiB peak RSS. The JSONL result format's per-record overhead increases runtime substantially for many short records; do not use this table as a throughput guarantee. The maximum input size remains 16 MiB across the whole stream, and a single record's parsed document, longest partial record and result can all consume memory. This is not a sandbox or a fixed-memory promise.

A separate run of the checked-in benchmark on the released `3e45d9b` snapshot recovered the same memory direction: 6000 larger records, array baseline 70,956 KiB and JSONL 4,764 KiB; 32,000 short records, 52,384 KiB and 4,764 KiB. On that run, median times differed from the earlier run (155.187 → 69.792 ms for larger records, 71.430 → 234.592 ms for short records). This variation reinforces that timing results are workload- and host-dependent; the consistent observation is a substantially smaller measured resident working set for these multi-record inputs.

## Reproducing

From a Git checkout containing both historical commits (Linux, Python 3.10+, MoonBit SDK):

```sh
python3 tools/benchmark_jsonl.py --out /tmp/jsonpath-benchmark-jsonl
python3 tools/query_jsonl_smoke.py
python3 tools/query_jsonl_filter_holdout.py
python3 tools/verify_acceptance.py
```

The benchmark builds exact commit snapshots, keeps all 63 samples, the fixture hashes, both executable build logs and median summary. The driver invokes a new small measurement process for each run; it does not use the fixture-generating process's memory peak. Use a fresh output path. Timing and RSS depend on the host, so report actual results obtained, not these historical numbers as guarantees.

Release `0.2.0`: all four full suites 3668/3668, original CLI 240/240, new JSON Lines CLI 138/138, and independent external consumers. An extra deterministic holdout checked 197 records in five modes plus 31 preserved successful prefix records (1016 outputs per target), on each of the four targets. [Published package and CI](registry-release.md). These are engineering validations, not a contest score.
