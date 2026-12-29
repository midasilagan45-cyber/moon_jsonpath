# moon_jsonpath

给 MoonBit 开发者的 JSONPath 查询库和 JSON Lines 命令行工具。用一条规则筛出支付错误，拿到原始位置，再用同一条路径回查。只处理字符串时可以单独导入 I-Regexp。两个库包均为纯 MoonBit，零第三方包依赖，支持 JS、Wasm、Wasm-GC 和 Native。

[在线查支付日志](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments) · [独立正则演示](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html) · [中文文档和完整源码](https://github.com/midasilagan45-cyber/moon_jsonpath)

本页把 `moonx` 和 `moon add` 固定到 0.4.0。如果注册表还未提供这个版本，两个命令均可将 `@0.4.0` 换成 [`@0.3.3`](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3) 运行下列示例。0.3.3 不含文末的 JSONL `--mode matches`。

## 先查一次支付错误

安装 [MoonBit SDK](https://www.moonbitlang.com/download/) 后在 Bash 里执行。两条记录的级别都是 `ERROR`，`match` 检查整个服务名，因此只有 `pay-db` 符合。输出同时给出结果和可以再次查询的规范化路径。

```sh
moonx midasilagan45-cyber/jsonpath/cmd/query@0.4.0 \
  --query '$.spans[?@.level=="ERROR" && match(@.service,"pay-.*")].service' \
  --json '{"spans":[{"level":"ERROR","service":"repay-api"},{"level":"ERROR","service":"pay-db"}]}' \
  --mode nodes
```

```json
[{"path":"$['spans'][1]['service']","value":"pay-db"}]
```

## 把查询加到自己的项目

在空目录创建 `moon.mod`。

```moonbit
name = "demo/payment-check"

version = "0.1.0"
```

然后运行下列命令。

```sh
moon add midasilagan45-cyber/jsonpath@0.4.0
```

把导入写入 `moon.pkg`。

```moonbit
import {
  "moonbitlang/core/json",
  "midasilagan45-cyber/jsonpath" @jp,
}

pkgtype(kind: "executable")
```

把以下程序保存为 `main.mbt`。两次请求复用同一条规则。空结果表示该请求中没有符合条件的服务。

```moonbit
///|
fn main {
  let filter = try! @jp.prepare_values(
    "$.spans[?@.level == 'ERROR' && match(@.service, 'pay-.*')].service",
  )
  for raw in [
    "{\"spans\":[{\"level\":\"ERROR\",\"service\":\"pay-db\"}]}",
    "{\"spans\":[{\"level\":\"ERROR\",\"service\":\"repay-api\"}]}",
  ] {
    let doc = try! @json.parse(raw)
    println(Json::array(filter.eval_values(doc)).stringify())
  }
}
```

执行 `moon run --target js --frozen .`，需要 Node.js。也可选择 `wasm`、`wasm-gc` 或 `native`。示例的查询和输入为固定常量，处理外部输入时请用 `try … catch` 处理错误。

```text
["pay-db"]
[]
```

## 按场景选择接口

| 需要什么 | 入口 |
|---|---|
| 取一个字段或一组值 | `@jp.query_values`，重复请求可用 `@jp.prepare_values` |
| 定位同名结果 | `@jp.query_paths` 或 CLI `--mode nodes` |
| 区分字段缺失与值为 `null` | `@jp.query_first` 区分 `None` 和 `Some(Json::null())` |
| 按行处理 JSONL | `--jsonl --mode values` 保留行号与空结果，`--jsonl --mode matches` 每个命中输出一行 |
| 只匹配 Unicode 字符串 | [独立导入 `/iregexp`](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/iregexp/README.md)，`compile` 一次即可重复调用 `full_match` 或 `search` |

CLI 总输入上限为 16 MiB。Wasm-GC 命令行使用 `--json` 内联输入。文件和标准输入请用 JS、Wasm 或 Native，并遵循运行环境的文件访问策略。正则支持 RFC 9485 的语法，单个范围量词上限为 1,000，展开后最多 200,000 个状态。

[命令行参数与错误处理](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/docs/query-cli.md) · [复现测试和性能对照](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/SUBMISSION_CHECKLIST.md) · [Apache-2.0](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/LICENSE) · [第三方许可说明](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/NOTICE)

The distribution contains both library packages, their tests, the CLI and examples. The repository also contains the independent validation tools, raw measurements and browser demos.
