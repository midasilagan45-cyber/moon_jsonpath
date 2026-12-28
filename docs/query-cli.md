# 可运行 JSONPath 命令行 / Runnable query CLI

本功能最初独立基于 `b15e34d`，后在已公开 `a2ed204`（Unicode正则谓词索引）之上集成，添加 `cmd/query`，相对于原先展示固定书店示例的 `cmd/main` 提供真正的用户参数、文件/标准输入和机器可读查询输出。原 demo 本来可正常运行：在父版实际运行，有/无任意附加查询参数均输出同一固定示例，并非先前功能故障。原库、demo、既有公开声明均不改变，无新增 MoonBit 外部依赖。

## 1. 从零运行 / Quick start

从仓库根目录（当前测试工具链 `moon 0.1.20261218` / `moonc 1.0.0-rc3+59b6157b9`，Linux + Node 24.24）。示例中日志与配置都是自行构造的**合成样例**，不是用户日志、官方评测数据或真实事故记录。下面命令均实际执行过：

```sh
moon run --release --target native --frozen --deny-warn -j1 cmd/query -- \
  --query '$[?(@.level=="WARN" || @.level=="ERROR") && @.latency_ms>=250].message' \
  --file examples/audit-log.json --mode nodes --pretty
```

```json
[
  {
    "path": "$[1]['message']",
    "value": "队列延迟 🚦"
  },
  {
    "path": "$[2]['message']",
    "value": "disk write failed"
  }
]
```

从管道过滤配置文件，查已启用且超过默认超时时间的服务：

```sh
cat examples/service-config.json | \
  moon run --release --target native --frozen --deny-warn -j1 cmd/query -- \
  --query '$.services[?@.enabled==true && @.timeout_ms>$.defaults.timeout_ms].name' \
  --stdin --mode values
# ["worker"]
```

Node/JS 命令行：

```sh
moon run --target js --frozen cmd/query -- \
  --query '$.x' --json '{"x":null}' --mode first
# {"found":true,"value":null}
```

区别缺值（found=false）、真实 null（found=true，value=null）。命令示例采用 Linux/POSIX shell 的单引号；Windows/PowerShell 原生运行没有在本次环境中实际测试。

只校验查询语法及静态类型，不需要 JSON 文档：

```sh
moon run --target wasm-gc --frozen cmd/query -- \
  --query '$.services[?@.enabled==true].name' --mode check
# {"valid":true}
```

`--help`（或 `-h`）独立使用；通过 `moon run ... cmd/query -- --help` 将选项传给应用而不是构建工具。

## 2. Interface and output contract

必需 `--query PATH`；除 check 模式外，必须恰好使用一项输入 `--json TEXT`、`--file PATH`、`--stdin`。将字段和参数以**独立 argv 项**传入；不重复指定，也不隐式读取环境变量。可选 `--mode MODE`，默认 nodes；`--pretty` 将成功 JSON 输出按2空格缩进。

| Mode | Success output | No matches |
|---|---|---|
| nodes | Array of `{"path": normalizedPath, "value": value}` | `[]` |
| paths | Array of normalized path strings | `[]` |
| values | Array of selected JSON values | `[]` |
| matches (Git, `--jsonl` only) | One compact JSON value per match | No output |
| first | `{"found":true,"value":...}` | `{"found":false}` |
| exists | `true` or `false` | `false` |
| check | `{"valid":true}`, no document input accepted | N/A |

选择顺序、重复节点、对象成员顺序的规范约束与库本身一致，不排序、不去重。默认函数扩展由原 registry 提供；自定义函数仍可通过公开 MoonBit API 注册（原固定 demo 和独立 consumer 都有示例），CLI 不暴露任意代码执行或注册机制。首值/exists 使用原独立公开API及其既有保序早停止优化；其他模式调用原API。

### Backend support (actually observed)

| Target/host | Inline argv JSON | Stdin/file | CLI error channel | Exit status |
|---|---|---|---|---|
| native, Linux | yes | yes | stderr | actual nonzero status |
| wasm, linear Wasm under moonrun | yes | yes, host access policy permitting | stderr | actual nonzero status |
| js under Node | yes | yes (Node.js file/stdio) | stderr | actual nonzero status |
| wasm-gc under moonrun | yes | no | **stdout fallback** | actual nonzero status |

Host differences are intentionally not hidden: native and linear Wasm use the SDK async filesystem/stdio API. Since source 0.2.7, the Node.js CLI uses read-only `node:fs` and bounded 64 KiB input chunks, while Wasm-GC still rejects `--file` / `--stdin` with exit 3 and a clear diagnostic. The SDK's documented Wasm-GC stdout fallback for `eprintln` was observed directly. Programs consuming output must check exit status first. Verified on Linux with Node.js; browser hosts, arbitrary WASI hosts and Windows-specific behavior are not asserted.

For restricted Wasm file access, use the checked-in minimal read-only Moonrun policy (relative read root is the examples directory; other permission surfaces omitted). The exact command below was exercised against it:

```sh
moon run --release --target wasm --wasm-policy examples/read-only-policy.json \
  --frozen --deny-warn -j1 cmd/query -- \
  --query '$[?@.level=="ERROR"].message' \
  --file examples/audit-log.json --mode values
# ["disk write failed"]
```

Direct release artifacts are also executable (Linux native builds have SDK filename extension .exe). If invoking `moonrun` directly, use the delimiter after the module path to prevent the host from intercepting guest flags such as `--help`:

```sh
moon build --release --target wasm --frozen cmd/query
moonrun _build/wasm/release/build/cmd/query/query.wasm -- --help
```

### Diagnostics, input policies, and limits

| Exit | Meaning |
|---:|---|
| 0 | successful query (no match is not a failure), syntax check or help |
| 2 | invalid arguments or conflicting input options |
| 3 | input mode unsupported, open/read failure, invalid UTF-8, input size exceeded, or checked stdout write failure |
| 4 | invalid JSON document, including duplicate object members |
| 5 | invalid JSONPath query or static type/function error |

The CLI emits a JSON diagnostic envelope `{"error":{"kind":...,"message":...,"exit_code":...}}`. In particular, query errors add the lexer/parser's zero-based **Unicode scalar** `position`. For current SDK JSON-data parse errors with positions, `line` (1-based) and `column` (0-based UTF-16 unit offset) come from the public SDK error representation. Unknown representations use a generic data error, not a panic. JSON errors disclose neither raw document tokens nor repeated member names; I/O errors do not include the file path. Query diagnostics retain the original library message (which can quote a query token). A host error, e.g. Moonrun policy denial, may additionally put a human-readable line on stderr before the CLI's JSON; both the nonzero status and guest structured error were tested. Do not ignore a host permission error.

Example (tested lex error after a supplementary character):

```sh
moon run --target js --frozen cmd/query -- --query '$["😀"]#' --mode check
# exit 5; stderr JSON error kind query_lex, position 6
```

File/stdin reads are read-only, chunked with an explicit **16 MiB byte input cap** (16,777,216 bytes, including any BOM). At exactly the cap a valid document is accepted; larger input is an error, not truncated. Stream input must reach EOF. File/stdin bytes are decoded strictly as UTF-8, accepting one leading BOM like inline input. Inline input uses valid host Unicode argv, counts UTF-8 bytes, and is subject to the OS/host command-line limits (often much lower than 16 MiB). Prefer file/stdin on supported backends for substantial or private data; do not put secrets in command-line arguments, where shell history/process lists may expose them. Output can include whatever values the caller selected.

CLI input uses the installed SDK's JSON parser with duplicate member rejection and original numerical representation preservation. JSON value comparisons are still the library's binary64 policy, not arbitrary precision even if original number spelling is retained in output. Long valid document decimals with exponent cancellation beyond the SDK's observed scanner cap are repaired after validation, retaining their original spelling and correct binary64 comparison value. This is limited to new CLI-owned documents; the public API does not reinterpret caller-supplied Json values. See [document-number interoperability](cli-document-numbers.md). The installed SDK transitions to an explicit stack on deeply nested input; the CLI does not impose another nesting limit. Tests used 4,000 nested arrays for actual query and compact serialization. The input byte cap is **not a bound on evaluation/result size, runtime, pretty-print expansion or memory**: duplicated node selections, complex filters, and large results remain subject to host resources. This is a local CLI, not a sandbox for untrusted queries or a claim of unlimited resource safety.

On the documented Node, native and linear-Wasm targets every successful output line (including `--help`, `check`, ordinary results and inline JSON Lines) is checked: the CLI waits for the host write completion and reports a structured `output_write` diagnostic with exit 3 if it fails. This is delivery to the host writer, not a durable-storage/fsync guarantee. In a real output pipeline, a consumer may already have received part of a failed result; that result is not guaranteed to be complete. JSON Lines stops at the failed row, with its physical line in the error, instead of evaluating a later invalid row. Empty JSON Lines legitimately makes no write. Ordinary argument/input/query errors retain their existing priority before any result is emitted. The current Wasm-GC SDK lacks the checked stdio writer, so an unavailable stdout may instead give a nonzero host abort (and the stdout diagnostic fallback itself can be unavailable). No structured output-write guarantee is claimed for that host or for failure of the diagnostic channel itself. See [output delivery verification](cli-output-delivery.md).

For invalid documents as well as invalid queries, the order is argument/host input validation, JSON parsing, then JSONPath parsing/evaluation. Use check mode to validate a query independently of any document.

**Regular-expression resource refusals.** The built-in `match()` and `search()` preserve the non-throwing library contract: an invalid pattern or one rejected by the implementation resource budget yields false. For example, with input `[{"s":"ok","p":"ok|a{1001}"}]`, query `$[?match(@.s,@.p)]` in paths mode returns `[]` with exit 0, even though the first alternative alone matches. `$[?!match(@.s,@.p)]` selects the row; this is not proof that the pattern's mathematical language excludes the text. `--mode check` validates JSONPath syntax and static types only, not dynamic I-Regexp compilation. If exclusion decisions must distinguish a resource refusal from a genuine non-match, preflight the actual patterns using the standalone `iregexp.compile` API and handle its error before evaluation. The CLI does not currently expose a separate resource-refusal diagnostic. See [I-Regexp resource policy](iregexp-robustness.md).

## 2.1 JSON Lines batch queries (optional)

With `--jsonl`, choose `nodes`, `paths`, `values`, `first` or `exists` to
keep one output record per input. Choose `matches` in a Git checkout to
send one output line per selected value. The published 0.3.3 CLI accepts
the first five JSON Lines modes.
Each physical source line must contain exactly one UTF-8 JSON value, including
scalar values. LF and CRLF are accepted, and the final line may omit its LF.
A completely empty source succeeds with no output; blank or whitespace-only
records are errors, even between valid records. In this mode a byte order mark
at the start of any record is rejected, as required by
[JSON Lines](https://jsonlines.org/). Ordinary single-document BOM policy is
unchanged. No `--pretty` or `check` combination is valid.

The following synthetic example groups each request's nested events into a
separate JSON Lines record; the query selects slow warning/error messages
inside each group.

```sh
moon run --release --target native --frozen --deny-warn -j1 cmd/query -- \
  --jsonl --query '$.events[?(@.level=="WARN" || @.level=="ERROR") && @.latency_ms>=250].message' \
  --mode values --file examples/request-audit.jsonl
```

```jsonl
{"line":1,"result":["队列延迟 🚦"]}
{"line":2,"result":["disk write failed"]}
{"line":3,"result":[]}
```

The same query can read `--stdin`. In `values` mode each successful record
produces one compact JSON envelope in input order. Each `result` is exactly the result that the ordinary command
would produce for that single document. Paths and the absolute root are
relative to the current record.

For [payment logs](worked-examples.md#2-从-json-lines-链路日志里找出支付错误),
`--jsonl --mode matches` prepares a value query once per input stream.
The query collects one input record's selected values in memory and writes
them one at a time in selection order, one JSON value per line.
A record with no matches emits nothing. An array remains one JSON value.
Duplicates, `null` and the textual form of JSON numbers are preserved.
The mode omits input line numbers and paths. Use `nodes` to retain both.
Omitting `--jsonl` or adding `--pretty` to this mode gives a usage error (exit 2).

A syntax/type error is reported before parsing records, even on an empty
source. In file/stdin mode the query is checked before opening the stream.
On a malformed record, the command stops at that record, emits the usual
structured error with the **1-based physical input line** plus the SDK's
optional 0-based column, and returns exit 4 for invalid JSON or exit 3 for
invalid encoding or read/size failures. Earlier successful records remain
on stdout, with no later records. An invalid query uses exit 5 and query
scalar position, not a document line. An output-writer failure returns exit 3
(`output_write`); a partially emitted record cannot be promised complete
if the destination itself fails. A failed file open reports line 1.
As with ordinary input, diagnostics never include raw data tokens or file paths.

Always check the process exit status. A valid prefix can precede a failure.
Native, linear Wasm and Node report errors on stderr. Wasm-GC uses stdout
for a final `{"error":...}` diagnostic after earlier successes. In `matches`
mode an ordinary value may also have an `error` key. Use the exit status
to distinguish failures. Discard incomplete output after a host write failure.

Native/linear Wasm use the SDK binary reader; the Node.js CLI reads file/stdin in bounded 64 KiB chunks. Bytes split across chunks, including Unicode, are reconstructed and validated before each query. Each successful row is written before processing the next; tests keep stdin open while receiving the first output on all three I/O-enabled hosts. Wasm-GC supports only inline `--json`; inline argv is already materialized on every host. Node opens file inputs read-only and closes owned descriptors on completion or error, never closing stdin. Output is checked before the next row; errors return naturally with a nonzero exit code rather than force-exiting while diagnostics drain.

The same **16 MiB total input byte cap** includes delimiters, and therefore
also bounds every individual input record. One line is decoded/parsed and
queried at a time; no list of all parsed input records/outputs is accumulated.
The partial-record buffer may retain capacity of the longest record, and each
record's decoded text, JSON tree, results, serialized output and SDK/host
buffers still require memory. This is not a fixed-memory or output-size
guarantee. If a stream exceeds the cap, complete records ending within the
budget may already have been emitted; an unfinished record crossing the cap
is never truncated into a result. Inline argv size is preflighted as a whole
(as before), with no output for an oversized inline argument. OS argv limits
are normally much smaller. Use files/stdin on supported targets.

The query is compiled once and its bounded regex cache reused across records.
In addition to the existing library methods, the same implementation now
exposes the compiled conveniences `Query::eval_first(root, registry~)` and
`Query::eval_exists(root, registry~)`. They reuse the existing early-stop /
filter-callback-preserving algorithms instead of materializing all values;
the older `query_first` and `exists` helpers still have their original
signatures and semantics. No third-party dependency was added.

Run the single-document and JSON Lines process suites separately.

```sh
python3 tools/query_jsonl_smoke.py
python3 tools/query_cli_smoke.py
```

## 3. Independent application consumer: log and config audit

Beyond the existing README API and regex integration test (`tools/consumer_smoke.py`), a new actual standalone module consumes the public `midasilagan45-cyber/jsonpath` and `midasilagan45-cyber/jsonpath/iregexp` with local workspace mapping and the same checked-in synthetic log/config fixtures. The application:

- compiles an alert query once and reuses it on a second independent input batch;
- compares one-shot/compiled normalized paths, re-applies every returned path to the same document and verifies its value;
- audits enabled services against root-config defaults, identifies port8080 usage and disabled services, distinguishes missing owner vs explicit null;
- imports and compiles an independent I-Regexp expression.

```sh
# Workdir must not exist; leave it out to use a temporary workspace.
python3 tools/consumer_workflows.py --library . --workdir /tmp/jsonpath-audit-consumer
```

The script creates an actual external `moon.mod` and `moon.work` with the local checkout, generates its fixture source from the two example JSON files, then performs strict check, build and run on JS/Wasm/Wasm-GC/Native. It compares the real JSON report to an independent expected report. Expected key excerpts:

```json
{
  "timeout_services": ["worker"],
  "timeout_paths": ["$['services'][1]['timeout_ms']"],
  "missing_owner": ["legacy"],
  "null_owner": ["worker"],
  "port_8080": ["worker", "legacy"],
  "disabled_services": ["legacy"],
  "reused_query_values": ["second batch 🧭"],
  "regex_code_match": true,
  "path_roundtrip": true
}
```

The actual report additionally contains both normalized alert nodes. The independent module, per-target command logs, full expected/report JSON remain in the specified directory. No registry lookup, login, published package or external service required. This is genuine local consumer validation, not official acceptance or prize scoring.

## 4. Process-level regression and existing suite

```sh
# Python standard library; checks actual pre-built command artifacts, argv,
# stdin/file, parsed output, stdout/stderr routing and exit code.
python3 tools/query_cli_smoke.py --library .
# Optional --targets js native  (or any subset)
```

Actual process tests for source 0.2.7 on Linux: JS **63/63**, linear Wasm **65/65**, Wasm-GC **56/56**, Native **63/63**, total **247/247**. The earlier 240-case totals cited in historical integration records below refer to the older CLI. Examples cover all modes, normalized paths, Unicode control/astral keys, duplicates, null vs missing, number spellings/long exponent cancellation, 100,000-byte inline data, 4,000 nesting compact output, invalid syntax/type/unknown function and scalar positions, duplicate JSON keys with redacted source, malformed JSON, invalid UTF-8, 1 MiB UTF-8 file and stdin, exactly 16 MiB versus one-byte-over input, unsupported IO routes, and Wasm host read-scope allow/deny. Shell-free Python subprocess invocations check actual emitted channels, and run `moon run` as well as built artifact entrypoints. The host's extra policy-denial line is verified explicitly rather than ignored. No external test data or remote runner.

Eight additional CLI package whitebox tests check option combinations and structured output/error conversions. The original standalone b15-based CLI branch retained fixed 753-case CTS and ten independent holdout generators. Its independently verified local matrix was:

| Backend | Prior | CLI whitebox | Total |
|---|---:|---:|---:|
| JS | 3002 | 8 | **3010/3010** |
| Wasm | 3002 | 8 | **3010/3010** |
| Wasm-GC | 3002 | 8 | **3010/3010** |
| Native | 3002 | 8 | **3010/3010** |

The original independent branch had 172 regular tests without generated CTS/holdouts. The integrated a2ed204-based version retains all eleven independent holdouts and the original 3290 Unicode-integrity tests; the new CLI adds 8 (total 3298 and 182 regular). Strict check, all prior tests, the original consumer check/build/run, fixed demo CLI and original two public declarations remain verified; the new external audit-report check/build/run also passes on the four targets. Reproduction with the fixed standard tests: [validation.md](validation.md). No old tests were removed; prior generated inputs were reproduced with identical hashes. These observations are local engineering acceptance, not certification by RFC authors or contest organizers.

Integrated acceptance (a2ed204 + CLI): four targets each **3298/3298**, actual CLI process suite **240/240**, original and new external consumers on all four; prior Max files unchanged. Generate the fixed CTS and all ten old holdouts, plus the Unicode oracle as in [iregexp-unicode-integrity.md](iregexp-unicode-integrity.md), before running the complete matrix.

### Exact file-boundary regression / 文件分块边界复测

```sh
python3 tools/query_io_boundary_smoke.py --workdir /tmp/jsonpath-io-boundary-new
```

This separate offline smoke test builds the real JS (Node.js), Native and
linear Wasm CLI and exercises 28 fixed byte fixtures via both file and stdin.
The fixtures position two-, three- and four-byte UTF-8 sequences, escaped
surrogates, split CRLF, invalid UTF-8, a later-line BOM and a truncated final
record around the 65,536-byte boundary. File offsets are exact; pipe reads can
be subdivided by the operating system. The oracle checks output values, exit
codes, diagnostic kind and physical record line, and prior successful rows.
The retained work directory contains generated synthetic bytes, build logs,
per-process JSON records and a summary, including any failures. It does not
modify runtime code, download data, or claim that Wasm-GC supports file/stdin.

Verified on 2026-12-27 (UTC+8) against the published 0.2.7 runtime: all
168 process checks passed (56 per supported target). This is additional
engineering evidence, not a contest score or a change to the runtime API.
