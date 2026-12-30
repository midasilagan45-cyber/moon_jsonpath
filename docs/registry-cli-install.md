# No-clone execution / 无仓库安装运行

## 0.4.0 · 直接查支付日志

安装 [MoonBit SDK](https://www.moonbitlang.com/download/) 后，把[支付示例](https://raw.githubusercontent.com/midasilagan45-cyber/moon_jsonpath/1a4e5777746185fb57a63d5da0991b11a1f2c6aa/examples/payment-traces.jsonl)保存到当前目录。在 Bash 中运行以下命令。用标准输入即可读取日志。

```sh
moonx midasilagan45-cyber/jsonpath/cmd/query@0.4.0 \
  --jsonl --stdin --mode matches \
  --query '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]' < payment-traces.jsonl
```

在 Linux x86-64 上也可将 Native 程序装入单独目录，直接传入文件名。

```sh
mkdir -p ./jsonpath-bin
moon install --bin "$PWD/jsonpath-bin" midasilagan45-cyber/jsonpath/cmd/query@0.4.0
./jsonpath-bin/query --jsonl --file ./payment-traces.jsonl --mode matches \
  --query '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]'
```

两个命令都应输出[三行 JSON](worked-examples.md#2-从-json-lines-链路日志里找出支付错误)，服务名依次为 `pay-db`、`pay-api`、`pay-queue`。[公开安装记录](registry-release.md)列出环境和预期摘要。

## 0.2.6 · Historical verification

MoonBit SDK `moonx` directly executes an executable package from Mooncakes. For the published `midasilagan45-cyber/jsonpath@0.2.6`, the existing `cmd/query` package works without Git checkout or an application scaffold. The examples here use a POSIX shell and the tested Linux x86-64 environment. Install the [official MoonBit SDK](https://www.moonbitlang.com/download) first; tested `moon/moonrun 0.1.20261218`, `moonc v1.0.0-rc3+59b6157b9`. Other operating systems are not verified by this receipt.

### Quick try: inline JSON

```sh
moonx midasilagan45-cyber/jsonpath/cmd/query@0.2.6 \
  --query '$[?@.level=="ERROR"].message' \
  --json '[{"level":"INFO","message":"ready"},{"level":"ERROR","message":"failed"}]' \
  --mode nodes
```

Output:

```json
[{"path":"$[1]['message']","value":"failed"}]
```

Keep the explicit version. Do not put secrets in inline arguments (command histories/process listings can expose them). This invokes the linear-memory Wasm registry artifact, not the Native backend. The first execution may need network access to obtain the public artifact; a warm cache may work without downloading again.

### File input using a restricted guest policy

Run these commands in a fresh working directory holding only the intended example data. `moonx --experimental-policy` is an SDK facility; availability and syntax depend on the installed SDK. The policy below permits file reads in its own directory, but grants no other filesystem roots, network permissions, or process spawning.

```sh
printf '%s\n' '[{"level":"INFO","message":"ready"},{"level":"ERROR","message":"failed"}]' > logs.json
printf '%s\n' '{"fs":{"read":["."]}}' > query-policy.json
moonx --experimental-policy query-policy.json midasilagan45-cyber/jsonpath/cmd/query@0.2.6 \
  --query '$[?@.level=="ERROR"].message' --file ./logs.json --mode nodes
```

For a JSON Lines input, `--jsonl` retains the source line numbers:

```sh
printf '%s\n%s' '{"level":"INFO","message":"ready"}' '{"level":"ERROR","message":"failed"}' > logs.jsonl
moonx --experimental-policy query-policy.json midasilagan45-cyber/jsonpath/cmd/query@0.2.6 \
  --query '$.message' --jsonl --file ./logs.jsonl --mode values
```

The output is two objects (one per line, even when the final input line has no LF):

```jsonl
{"line":1,"result":["ready"]}
{"line":2,"result":["failed"]}
```

A real read of an unrelated synthetic file outside the allowed directory was denied, with exit code 3 and structured guest `input_read` diagnostic. The host may additionally report the refused path. An invalid query `$[?]` returned exit code 5 and `query_parse`. These policies limit access but do not bound execution time or output size.

### Native CLI installation

When many queries are needed or Native is preferred, use a dedicated installation directory so that the generic executable name `query` doesn't collide with existing commands:

```sh
mkdir -p ./jsonpath-bin
moon install --bin "$PWD/jsonpath-bin" midasilagan45-cyber/jsonpath/cmd/query@0.2.6
./jsonpath-bin/query --query '$[?@.level=="ERROR"].message' --file ./logs.json --mode values
```

On the tested Linux environment this produced `query` (1,414,752 bytes), executable without the MoonBit SDK in PATH. It requires the platform's ordinary native runtime libraries (observed glibc and dynamic loader); do not assume the binary is portable across OS/architecture or libc versions. The public source package is version-pinned and the official CLI installed it without Git. The exact installed binary may differ between builds.

### Verification receipt, 2026-12-26

- Actual `moonx`, empty independent working directory and isolated HOME, no project file: inline JSON, explicit minimal policy, scoped file, JSON Lines, invalid query, outside-root denial all verified. An additional isolated HOME invocation passed; the fixed SDK registry cache may be reused and a cold-cache guarantee is not claimed.
- Observed registry Wasm asset (363,465 bytes) SHA-256 `9e1156c2e8ea6a478c372b7df25ef5a15a6b9d6eb742d3730579adf4c8078f61`; the official package archive cached from registry has SHA-256 `947af45aa8b4297292eebe50410990fa43b79619555b205db5a3d7a956a9e2cd`.
- Native executable built by `moon install` into a new dedicated directory; **13/13 actual process cases** passed in empty working directory with ordinary system-only PATH. Cases cover nodes/paths/values/first/exists/check, file/stdin, JSONL file/stdin, invalid query and missing file. Observed executable SHA-256 `58c01ab840c57e879bc990de059ac9a88438043509cc03bd38632eb82794df86`.
- This is an observed installation workflow, not a new version, a security guarantee, or competition certification. For complete semantics and limits see [CLI reference](query-cli.md) and [registry release verification](registry-release.md).
