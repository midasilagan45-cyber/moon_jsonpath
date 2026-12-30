# moon_jsonpath

[![MoonBit](https://img.shields.io/badge/MoonBit-SDK-purple)](https://www.moonbitlang.com/)
[![RFC 9535](https://img.shields.io/badge/RFC-9535%20JSONPath-blue)](https://www.rfc-editor.org/rfc/rfc9535)
[![RFC 9485](https://img.shields.io/badge/RFC-9485%20I--Regexp-teal)](https://www.rfc-editor.org/rfc/rfc9485)
[![License](https://img.shields.io/badge/License-Apache--2.0-green)](LICENSE)
[![Mooncakes 0.4.0](https://img.shields.io/badge/Mooncakes-0.4.0-blue)](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.4.0)
[![MoonBit CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/workflows/ci.yml/badge.svg)](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/workflows/ci.yml)

**用一条 JSONPath 从日志中找到错误，点回原文，再把这条规则带进 MoonBit 项目。** 支持 JSON、JSON Lines 和可单独导入的 I-Regexp，纯 MoonBit 实现。

**[在线试用，生成代码与测试 →](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)**　·　[下载离线演示](https://midasilagan45-cyber.github.io/moon_jsonpath/moon-jsonpath-offline.zip)　·　[安装 0.4.0](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.4.0)　·　[验收清单](SUBMISSION_CHECKLIST.md)

### 为什么选 moon_jsonpath？

| 开发任务 | moon_jsonpath 0.4.0 | moonbitstack/moonjson 0.8.0 |
|---|---|---|
| [通过同一版 JSONPath 标准用例](docs/registry-release.md) | **753 / 753** | 745 / 753 |
| [引入第三方包](docs/developer-workflow.md#选用更直接的接口) | **0 个** | 3 个 |
| [判断有无结果、取首值、只取路径](docs/developer-workflow.md#选用更直接的接口) | **直接调用** `exists`、`query_first`、`query_paths` | 查询后判空、取首项或提取路径 |
| [普通支付筛选函数](docs/developer-workflow.md) | 4 行 | 4 行 |

以上标准用例在 JS、Wasm、Wasm-GC 和 Native **每端分别核对**。八处差异集中在正则字面量和特定查询的空格规则。[查看差异](docs/release-comparison.md#八个差异) · [两库都能返回值与路径](docs/release-comparison.md)

**支付样本直接查值，MoonJSON 耗时为本库的 1.78–2.33 倍。** [两轮四端原始记录](docs/prepare-once.md)比较 Git `af22e95` 与 MoonJSON 0.8.0，输入为已解析的三笔模拟请求，不含文件读取和 JSON 解析。此处只比较 JSONPath，MoonJSON 另有多种格式和编辑工具。

### 试一次，带走一个可运行项目

1. [打开支付排障](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)。切换 `search` 和 `match`，确认为什么 `repay-api` 应排除。两种匹配规则都由本库运行。
2. 选 **MoonBit 代码**、**终端命令** 或 **回归测试**。可复制当前内容，或点 **下载项目 ZIP**，同时拿到三个文件和依赖配置。
3. 解压后在目录运行 `moon run --target js .` 和 `moon test --target js`。需要 MoonBit SDK、Node.js 和首次安装依赖的网络。样本在浏览器本地处理，分享文件前请脱敏。[使用说明](docs/browser-playground.md#把查询带回项目)

[![在浏览器里回查支付误报。三笔模拟请求中，第二行的 repay-api 仅被子串搜索命中](docs/browser-preview.png)](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)

| 从这里开始 | 能解决什么问题 | 看什么结果 |
|---|---|---|
| [查出一条误报](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments) | 在 3 笔模拟请求里查支付服务的错误 | 子串搜索命中 **4** 条，整串匹配保留 **3** 条。点第二行的 `repay-api` 查看原文和路径 |
| [分清「𠮷」和「吉」](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html#example=unicode) | 直接复核扩展汉字，匹配姓名、地名等字段 | 点号能认出两个字，字面量只命中对应的字。[两库逐项结果](docs/iregexp-results.md) |
| [在线校验服务名](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html) | 不处理 JSON，也能用 Unicode 规则校验服务名 | `pay-支付` 整串匹配，`repay-api` 仅子串匹配 |
| [下载离线演示包](https://midasilagan45-cyber.github.io/moon_jsonpath/moon-jsonpath-offline.zip) | 不装 SDK、不启动服务器，完整解压后双击打开 | `index.html` 查日志，`iregexp.html` 验证服务名 |
| [复核验收结果](SUBMISSION_CHECKLIST.md) | 查阅四端测试、性能原始记录、安装与许可 | 分开复核 Git 源码与 Mooncakes 发行包 |

**能少写多少代码？** [同一条支付筛选的三种写法](docs/developer-workflow.md)在四端逐项核对。整串匹配时，示例手写函数 8 行，两个查询库各 4 行。两个查询库都只需把 `match` 换成 `search` 就能改为子串搜索。这里只统计筛选函数，不估算开发工时。

**[Mooncakes 0.4.0](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.4.0) 已发布。** 现在可以直接安装逐条输出支付错误的 CLI 和支持短模式加速的独立正则子包。公开 ZIP 共 136 个文件、201,380 字节，比 0.3.3 小 **86.7%**。[匿名安装与四端验收](docs/registry-release.md) · [发行包内容和复核方法](docs/distribution.md)

**只需要正则？** 在 `moon.pkg` 中单独导入 `midasilagan45-cyber/jsonpath/iregexp` 即可。[中文接入指南](iregexp/README.md)给出可运行的独立项目。[四端构建检查](tools/check_iregexp_consumer.py)确认本模块只编译了正则子包。在[结果一致的 8 组字符串任务](docs/iregexp-runs.md)上，双方逐条传入模式，Git 版在四端 **32/32 项**均快于 MoonJSON 0.8.0。旧版 0.3.3 在[服务名对照](docs/iregexp-comparison.md)中仍较慢。

**值班时，哪条报错该交给支付团队？** 假设该团队只负责名称以 `pay-` 开头的服务。在[支付排障](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)里点击「回查第 2 行原文」，可以看到 `repay-api` 的 `refused`。它的名称中间也有 `pay-`。返回后点「search 子串」，三行命中数就从 **1、0、2** 变成 **1、1、2**。在任一行结果上点「定位原文」，可以选中整笔请求，再返回同一条结果。[查看输入和输出](docs/worked-examples.md#2-从-json-lines-链路日志里找出支付错误)

```text
$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]
```

[![在支付样本上，直接、逐份编译和预编译复用各有 80/80 组用时短于 MoonJSON 0.8.0，查看测量条件与完整表格](docs/payment-comparison.svg)](docs/prepare-once.md)

[切换查看三种调用方式的四端实测](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments&view=bench) · [下载原始计时记录](docs/prepare-once-evidence.zip)

**正确性也能复核。** 在同一份上游合规测试集上，四端各自复现 [753/753 对 745/753](docs/registry-release.md)。此处使用 Mooncakes 下载的本库 0.4.0 和 MoonJSON 0.8.0。上图比较 `af22e95` 与 MoonJSON 0.8.0 的固定样本，未计 CLI 输入输出或 JSON 解析。[查阅该轮的局限](docs/prepare-once.md)。

**新一轮四端复测。** [Kubernetes 取字段](docs/selector-performance.md) 60 项、商品和日志等原有场景 36 项，均达到对 MoonJSON 0.8.0 的领先门槛。两组各有 5 项同版波动提示。执行 `python3 tools/bench_singular.py --reference` 可离线复算。

A pure MoonBit JSONPath library and JSON Lines CLI. Locate matching values, reselect them using normalized paths, or use the standalone RFC 9485 regex engine. Tested on JS, Wasm, Wasm-GC and Native.

## 快速开始 / Quick start

### 先在浏览器试用

[商品筛选](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=locations)能回查两个同名商品的原始位置。[支付排障](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)展示三份日志逐行命中 1、0、2 条。[配置审计](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=endpoints)区分布尔值和字符串。所有查询都在浏览器内执行。[三分钟操作指南](docs/browser-playground.md)

### 30 秒试一次查询

安装 [MoonBit SDK](https://www.moonbitlang.com/download/) 后，在 Bash 中运行已发布的 CLI。首次运行可能需要联网下载公开包，无需账号。

```sh
moonx midasilagan45-cyber/jsonpath/cmd/query@0.4.0 \
  --query '$[?@.level=="ERROR"].message' \
  --json '[{"level":"INFO","message":"ready"},{"level":"ERROR","message":"failed"}]' --mode nodes
```

```json
[{"path":"$[1]['message']","value":"failed"}]
```

### 在本地跑完三个场景

克隆仓库，在根目录运行下列命令。需要 MoonBit SDK、Python 3.10+ 和 Node.js，无需第三方 Python 包。

```sh
python3 tools/check_examples.py --demo
```

| 输入 | 要解决的问题 | 输出中值得核对的细节 |
| --- | --- | --- |
| [商品目录](examples/catalog.json) | 单价低于 100 且有库存的商品在哪里？ | 两个“素描本”分别来自 `products[0]` 和 `products[3]` |
| [支付链路](examples/payment-traces.jsonl) | 哪些请求出现了支付服务错误？ | 三行命中 1、0、2 条。`matches` 直接输出三条错误，排除 `repay-api` |
| [环境配置](examples/environments.json) | 哪些节点显式关闭了 TLS？ | 返回生产与测试环境各一个完整节点，字符串 `"false"` 不命中 |

这条命令会编译并执行 `cmd/query`，校验真实结果，最后运行独立正则示例。默认使用 JS。可加 `--target wasm`、`--target wasm-gc` 或 `--target native`。各目标支持 `--json`，文件与标准输入适用于 JS、线性 Wasm 和 Native。详见[三条查询及原始输出](docs/worked-examples.md)。

### 试试完整的公开数据

[Kubernetes 接口说明](docs/openapi-example.md)有 534 条路径、1,062 个操作。用现有 CLI 找出 4 个 `PATCH /scale` 操作，再用每条规范化路径取回原值。下列命令只下载固定版公开 JSON，不连接集群。也可[预先下载，离线复核](docs/openapi-example.md#无网络或多后端复核)。

```sh
python3 tools/demo_openapi.py --download
```

### 直接提取每条支付错误

[免安装，直接看三条错误](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments&view=matches)。第 2、3 条都来自第 3 笔请求。点「定位原文」可以复查，点「复制」只取 JSONL，每条错误一行。想知道哪些请求没有命中这条规则，点「按请求分组」。

把[示例日志](https://raw.githubusercontent.com/midasilagan45-cyber/moon_jsonpath/1a4e5777746185fb57a63d5da0991b11a1f2c6aa/examples/payment-traces.jsonl)保存为 `payment-traces.jsonl`，在同一目录用 Bash 运行。标准输入由 shell 传入，无需给 `moonx` 开放目录读取权限。

```sh
moonx midasilagan45-cyber/jsonpath/cmd/query@0.4.0 \
  --jsonl --stdin --mode matches \
  --query '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]' < payment-traces.jsonl
```

输出三行 JSON，分别是 `pay-db` 超时、`pay-api` 拒绝请求、`pay-queue` 队列已满。想回查每条记录的输入行号和路径，可把 `matches` 换成 `nodes`。[查看完整输出](docs/worked-examples.md#2-从-json-lines-链路日志里找出支付错误)

<details>
<summary>其他运行方式、真实数据和 CLI 边界</summary>

- [无仓库安装与文件权限](docs/registry-cli-install.md)和[各发行版验证记录](docs/registry-release.md)。Linux 上可执行 `mkdir -p ./jsonpath-bin && moon install --bin "$PWD/jsonpath-bin" midasilagan45-cyber/jsonpath/cmd/query@0.4.0` 安装 Native CLI。
- [Kubernetes OpenAPI](docs/real-openapi-workflow.md)使用 3.8 MB 的真实文档，核对 6 条查询的 1,736 个位置与值。[TypeScript 依赖锁文件](docs/real-lockfile-workflow.md)演示版本、可选依赖和引擎约束查询。
- 单份文档支持 `nodes`、`paths`、`values`、`first`、`exists`。可单独用 `check` 校验查询。`first` 区分缺值与 JSON `null`。`--jsonl` 可选每条命中一行的 `matches`，其他结果模式保留输入行号。遇到错误时停止，接收程序应检查退出码。输入上限为 16 MiB。[数字处理](docs/cli-document-numbers.md)和[真实输出错误](docs/cli-output-delivery.md)分别有专项测试。
- [浏览器示例](docs/browser-playground.md)由 MoonBit 编译，文档在本机处理。需要查看库调用、切片及注册函数时可运行 `moon run --frozen cmd/main`。

</details>

## 作为库使用 / Library API

通过 [Mooncakes 0.4.0](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.4.0) 匿名安装。在独立项目中运行下列命令。版本查询、安装实测及源码对应关系见[发行记录](docs/registry-release.md)。

```sh
moon add midasilagan45-cyber/jsonpath@0.4.0
```

也可手动在 `moon.mod` 写入：

```moonbit
import { "midasilagan45-cyber/jsonpath@0.4.0", }
```

下面列出 `moon.pkg` 中可选的导入。仅保留实际用到的项，以免严格检查时遇到未使用的导入。

```moonbit
import {
  "moonbitlang/core/json",
  "midasilagan45-cyber/jsonpath" @jsonpath,
  "midasilagan45-cyber/jsonpath/iregexp" @iregexp,
}
```

如果使用本地 Git checkout 而不是注册表版本，在独立项目目录运行 `moon work init . /absolute/path/to/moon-jsonpath`。本地方式不需要登录、发布或远程包；[完整可运行外部示例](docs/consumer-parser.md)包含工作区、manifest 和四目标实测命令。独立匿名安装的四目标实测及版本校验参见[发布记录](docs/registry-release.md)。

```moonbit
let doc = @json.parse(raw_json)
let titles = @jsonpath.query_values("$.store.book[?@.price < 15].title", doc)
let paths = @jsonpath.query_paths("$.store.book[?@.isbn].title", doc)
let first = @jsonpath.query_first("$..book[-1].author", doc)
let has_color = @jsonpath.exists("$.store.bicycle.color", doc)
```

重复执行同一个查询时可先解析，再使用 `Query::eval`、`eval_values` 或 `eval_paths`。如果在多个文档上复用同一个编译查询，也可一起复用一个明确的 `FuncRegistry`，避免每次省略 registry 时重新构造标准函数注册表；内置 `match` 和 `search` 可以复用该注册表私有的有界正则缓存。注册表为可变实例，请由调用方管理其所有权。

```moonbit
let registry = @jsonpath.FuncRegistry::default()
let q = @jsonpath.parse(
  "$.store.book[?match(@.published, '2026-[0-9]{2}-[0-9]{2}')].title",
  registry=registry,
)
for node in q.eval(doc, registry=registry) {
  println("\{node.path} => \{node.value.stringify()}")
}
// 多次只取值时，也使用 q.eval_values(doc, registry=registry)。
```

`0.3.0` 还提供可选的预编译值查询：不缓存文档或结果，同一个计划可用于不同 JSON 输入。将下面完整 `main` 示例放入已按上述步骤仅导入 `moonbitlang/core/json` 与 `@jsonpath`（本例无需 `@iregexp`，严格检查时请省略该导入） 的可执行项目中：

```moonbit
fn main {
  let query = try! @jsonpath.prepare_values("$.items[2,0,2].id")
  let a = try! @json.parse("{\"items\":[{\"id\":1},{\"id\":2},{\"id\":3}]}")
  let b = try! @json.parse("{\"items\":[{\"id\":4},{\"id\":5},{\"id\":6}]}")
  println(Json::array(query.eval_values(a)).stringify()) // [3,1,3]
  println(Json::array(query.eval_values(b)).stringify()) // [6,4,6]
}
```

同一条查询要处理多份文档时，可复用编译结果。只查一次时可直接调用 `query_values`。[执行计划](docs/prepared-values.md) · [准备成本与复用收益](docs/prepared-field.md)

[重复查询复用的实测对照与复现材料](docs/registry-reuse-comparison.md)：联合索引场景受益明显；其他查询的收益与竞品差距如实保留。

[默认注册表延迟初始化冷解析基准](docs/parser-cold-parse-benchmark.md)：JS 与 Native 普通路径分别 2.45×、2.37× 实测加速；函数过滤有轻微波动或退步，完整原始记录与复现命令一并提供。本指标不等于端到端查询提速。

扩展函数采用 `ValueType`、`NodesType`、`LogicalType` 的显式类型声明。用 `FuncRegistry::register` 注册，查询和求值时传入同一个 registry；参见[独立 consumer](docs/consumer-parser.md)及[运行时类型契约](docs/runtime-type-contract.md)。

### 独立 I-Regexp / Standalone I-Regexp

[只用正则子库](iregexp/README.md)给出了可直接复制的 `moon.mod`、`moon.pkg` 和 `main.mbt`。只想看匹配结果，在仓库根目录运行 `moon run --frozen examples/iregexp`。要验证子包能独立使用，运行下面的命令。它在临时外部项目中直接编译指南里的代码，检查构建产物、完整输出及错误处理。

```sh
python3 tools/check_iregexp_consumer.py --target js
```

去掉 `--target js` 可验证四端。默认使用 Git 源码，无需联网。[复核 0.4.0](docs/distribution.md) 时，从源码打包用 `--repacked`，验证固定发行 ZIP 用 `--distribution`。加 `--registry` 可从 Mooncakes 安装并校验 0.4.0 的全部文件。

以下片段展示日期、Unicode 分类和编译复用。

```moonbit
let matched = @iregexp.full_match("[0-9]{4}-[0-9]{2}-[0-9]{2}", "2026-12-24")
let found = @iregexp.search("\\p{Lo}+", "MoonBit 黑客松 2026")
let re = @iregexp.compile("\\p{L}+")
let letters = re.full_match("हिन्दी") // false: vowel signs are marks
```

## 支持范围 / Scope

| 能力 | 示例 |
| --- | --- |
| 成员选择、通配符与联合 | `$.name`, `$['name','other']`, `$[*]` |
| 正负索引和切片 | `$[-1]`, `$[1:5:2]`, `$[::-1]` |
| 后代遍历 | `$..title`，按节点前序遍历 |
| 过滤与比较 | `$[?@.price < 15 && @.title]`，含 Nothing 与深层结构相等 |
| 函数扩展 | `length`、`count`、`match`、`search`、`value`，支持自定义强类型函数 |
| 规范化路径 | `$['store']['book'][2]['title']`，保留重复匹配 |
| I-Regexp | 字符类、量词、Unicode 17 类别，以及符合 RFC 的 `.` 行为 |

当前数字比较遵循库的 binary64 策略，非任意精度十进制。正则编译设置有限量词单值1000和200000状态的资源预算；详见[正则资源边界](docs/iregexp-robustness.md)。CLI 限制输入为16 MiB，但输出、复杂查询以及宿主自定义函数仍需要调用方自己的资源配额。这不是不受信任查询的沙箱。

## 实现结构 / Source layout

| 文件 | 职责 |
| --- | --- |
| `ast.mbt`, `error.mbt` | 查询 AST、返回节点、规范化路径与错误 |
| `lexer.mbt`, `parser.mbt` | Unicode 词法、语法和函数静态类型检查 |
| `field_filter.mbt` | 短查询的成员过滤与结果投影 |
| `eval.mbt`, `eval_nested.mbt` | 查询求值、显式深层过滤续帧 |
| `eval_value_stream.mbt`, `eval_path_stream.mbt` | 保序值及路径游标 |
| `eval_filter_reduction.mbt`, `eval_mixed_values.mbt` | 存在/首值归约与混合筛选屏障 |
| `functions.mbt`, `regex_cache.mbt` | 内置函数、自定义注册表及有界编译复用 |
| `iregexp/` | 短模式识别、正则解析、Thompson NFA、Unicode 分类和独立测试 |
| `cmd/main/`, `cmd/query/` | 固定 API 演示及实用查询 CLI |
| `examples/`, `web/` | 输入、独立 I-Regexp 示例和本地浏览器实验台 |
| `tools/`, `docs/` | 独立测试生成、验收、基准和设计记录 |

## 竞品与性能证据 / Comparative evidence

### 发行包的 JSONPath 标准测试

两边都返回值与规范化路径。下面的结果在 JS、Wasm、Wasm-GC、Native 各自复现，按单端计数。使用同一份上游 CTS，另外对照商品、三条支付记录及环境配置。

| 实测项目 | moon_jsonpath 0.4.0 | MoonJSON 0.8.0 |
|---|---:|---:|
| 合法查询的值和路径 | 483/483 | 477/483 |
| 非法查询在解析时拒绝 | 270/270 | 268/270 |
| CTS 合计 | **753/753** | **745/753** |
| 三场景的五份文档，单独统计 | 5/5 | 5/5 |

差异来自正则里的 `^`、`$` 和单值查询中的空白。[用 0.4.0 公开包复跑](docs/registry-release.md)时，四端的原始输出摘要和逐项判定都与 [0.3.3 对照归档](docs/release-comparison.md)一致。`python3 tools/compare_releases.py --replay` 离线重算的是该历史归档。

### 只校验字符串，四端独立正则对照

**先核对结果。** 在[13 组固定样本](docs/iregexp-results.md#工单编号的最少位数)上，四端各自实测，本库 0.3.3 与 Git 版均符合 **260/260** 项预期，MoonJSON 0.8.0 为 **229/260**。差异集中在两条规则。`🌐.+` 漏掉了 11 条应匹配的文本，含 `{2,}` 的工单编号规则有 20 次调用返回错误。这是独立正则自测，与上方 JSONPath CTS 分开。

**速度对照沿用原来结果一致的八组。** 每次都传入模式。20 个服务名分别用 `pay-.*` 和 `pay-\p{L}+` 做整串匹配与子串搜索。另外四组覆盖 Unicode 数字、重叠前缀、分支和限定长度。下表列出每个后端、每类四组任务、各两轮的配对用时比中位数范围。大于 1 表示本库更快。

| 后端 | 服务名 · MoonJSON 0.8.0 ÷ Git | 其余四组 · MoonJSON 0.8.0 ÷ Git | Git 用时更短的配对 |
|---|---:|---:|---:|
| JS | 2.231–3.483 | 1.960–2.436 | 160/160 |
| Wasm | 2.687–3.948 | 2.039–3.376 | 160/160 |
| Wasm-GC | 2.380–2.771 | 2.209–2.898 | 160/160 |
| Native | 5.414–9.092 | 2.983–5.919 | 160/160 |

**分支与限定长度曾在四端全部落后。** 新版本只在边界明确时用短模式扫描。以 Native 搜索颜色标签为例，每批 20 条的中位耗时为本库 5.829 µs、MoonJSON 22.739 µs。全部 32 项中有 9 项同程序重复计时波动超过 10%。[逐项数据、波动标记和复跑命令](docs/iregexp-runs.md) · [之前落后的 8 项](docs/iregexp-results.md#哪些规则还值得优化) · [独立导入示例](iregexp/README.md)

### 三种调用方式，四端支付日志对照

每批查询三份已解析的日志，按顺序命中 1、0、2 条。直接查用 `query_values`，逐份编译在每份文档上执行 `prepare_values` 和 `eval_values`，重复查询时可提前准备一次。对手相应使用 MoonJSON 0.8.0 的 `select`、`compile` 后执行一次、`compile` 后重复执行。

下表为**同组 MoonJSON 耗时 ÷ 本库 `af22e95` 耗时**的中位数。两数对应两轮，每轮十组。12 项各有 20/20 组本库更快。† 表示至少一轮的同版对照中位比超出 0.90–1.10。

| 后端 | 直接查 | 逐份编译再查 | 预编译后复用 |
|---|---:|---:|---:|
| JS | 2.163 / 2.098 | 1.648 / 1.736 | 4.901 / 5.212 † |
| Wasm | 1.781 / 1.883 | 1.460 / 1.528 | 8.216 / 7.925 |
| Wasm-GC | 2.318 / 2.231 † | 2.121 / 2.109 † | 3.848 / 4.164 |
| Native | 2.175 / 2.329 † | 1.932 / 1.547 | 9.023 / 8.785 |

每轮均达到 1.05 且至少 8/10 组严格更快才称领先。商品、支付和配置三个样例共 36 项达到门槛，718/720 组本库用时更短，15 项同版对照有波动。该轮固定下标查询逐份编译在 Wasm 落后，另三端未决。下节给出改进后的实测。完整[方法、分配、体积与局限](docs/prepare-once.md)及[原始记录](docs/prepare-once-evidence.zip)均可下载。

以下命令分别复算归档和对照 Git 构建输入。后者需要含对照提交的完整历史。重新测量见[复跑指引](docs/prepare-once.md#重新测量)。

```sh
python3 tools/report_scenarios.py --once-study
python3 tools/report_scenarios.py --once-study --check-source af22e95
```

### 从 API 响应取第一条记录

从 Kubernetes 的 1,062 条操作中，用 `$.api.operations[0].operationId` 读第一条操作的标识符。新版沿用原有词法检查，直接为短名称和下标路径生成取值计划。Native 直接查一次的外部分配请求从 74 次降到 33 次。下表是两轮 MoonJSON 0.8.0 ÷ 本库 Git 版的配对耗时比中位数，判定方法与 † 标记同上。

| 后端 | 直接查 | 逐份编译 | 预编译后复用 |
|---|---:|---:|---:|
| JS | 1.402 / 1.448 | 1.393 / 1.427 | 4.382 / 3.792 † |
| Wasm | 1.361 / 1.365 | 1.396 / 1.389 | 6.561 / 6.551 |
| Wasm-GC | 1.553 / 1.573 † | 1.467 / 1.489 | 3.649 / 3.779 |
| Native | 1.932 / 1.857 | 1.889 / 1.823 | 8.927 / 9.377 |

首项查询 12 项中每项都达门槛，238/240 组本库更快。另测了末项、单字段、缺失值和多选，再复测原有三场景。支付日志 240/240 组本库更快。详见[绝对时间、分配、波动及复现步骤](docs/selector-performance.md)。该版本的改进主要来自解析与准备阶段，复用已编译查询时相对本库前版没有测到稳定提速。

<details>
<summary>此前四版的结果与复核命令</summary>

[三场景基线](docs/scenario-timings.md)中，`86ce61f` 四端的直接支付查询均落后。运行 `python3 tools/report_scenarios.py` 可离线复核。[短正则版本](docs/payment-match.md)把每批支付的 Native 外部 `mi_malloc` 请求从 823 次降到 404 次。[紧凑过滤语法树](docs/field-filter.md)进一步降至 176 次，四端两轮均赢 10/10 组，耗时比 1.88–2.47×。当时配置查询在 JS 上仍落后，线性 Wasm 未决。此后的[递归成员过滤](docs/descendant-filter.md)让配置审计四端都达到领先门槛。[复用字段计划](docs/prepared-field.md)加快了重复求值，但每份文档都重新编译时，支付查询还只有 Wasm-GC 达到门槛。

```sh
python3 tools/report_scenarios.py --payment-study --check-source 930de15
python3 tools/report_scenarios.py --field-study --check-source f1441bb
python3 tools/report_scenarios.py --walk-study --check-source 3cbf8d6
python3 tools/report_scenarios.py --prepared-study --check-source 2972e2f
```

</details>

### 主线 JS 已编译查询

提取公开锁文件和 OpenAPI 中被查询的字段。三个实现都使用相同的字段投影和 SDK，核对输出后再计时。下表为四轮配对耗时比的范围，取对照耗时除以本次主线候选耗时，大于 1 表示本库更快。比较对象为改动前的 `9e67a23` 和 MoonJSON 0.8.0。0.3.3 尚未包含此项优化。

| 实际任务 | 结果数 | 改动前 ÷ 主线 | MoonJSON ÷ 主线 |
|---|---:|---:|---:|
| TypeScript 常见依赖版本 | 26 | 1.75–1.90× | 3.40–3.86× |
| TypeScript 罕见依赖版本 | 1 | 1.90–1.98× | 3.30–3.47× |
| Kubernetes 数组字段引用 | 324 | 1.49–1.72× | 3.67–4.23× |
| 常见版本，反转两个判断 | 26 | 0.96–1.01× | 2.48–2.67× |

JS 最小普通消费者增加 3,561 字节。反转判断后没有稳定提速。Linux 或 WSL2 下，在完整克隆中执行 `python3 tools/bench_filters.py --suite all --out ../filter-run`。见[13 个任务、计时边界、未领先项与原始数据](docs/js-conjunction.md)。

<details>
<summary>历史发行版的完整对照、未领先项与复现材料</summary>

**核心验证证据（0.3.3 源码）**：固定上游 RFC 9535 JSONPath CTS 四端各 753/753；独立生成测试与常规测试完整矩阵各 4688/4688；[0.2.4 四端基准](docs/four-target-benchmark.md)；[匿名安装与发行记录](docs/registry-release.md)。这些是可复现的测试结果，不是认证或赛事评分。

**公开 API 对照（0.2.6 / MoonJSON 0.5.2、0.7.0）**：相同 SDK、独立合成数据及 63 个查询用例，三发行版四端均通过；本库另外验证规范化位置。Native 5,000 条日志的已编译 ERROR 过滤查询，配对耗时比中位数 3.80×，独立复测 3.25×（共享主机有波动）；重复索引联合及部分普通全值查询则慢于对照库。参见[完整对照、边界及可复现代码](docs/public-api-comparison.md)。新增 [Unicode 两级类别表去重](docs/unicode-page-dedup.md)：保持 Unicode 17 与公开 API，独立分类验证、实际产物体积和双轮性能结果。另有 [0.2.8 与 MoonJSON 0.7.0 同口径复测](docs/public-api-comparison.md#028-vs-moonjson-070-exact-release-follow-up-2026-12-27)，全部原始记录和慢项都保留。

**完整标准测试集对照（0.2.8 / MoonJSON 0.7.0）**：同一固定上游 RFC 9535 CTS 全部753例，两份准确发行包四端逐项验证，本库均753/753（含值和规范化路径），对照库均745/753（值与非法语法拒绝）。[八项可复现差异、原始结果及复现下载](docs/full-rfc9535-comparison.md)。此结果仅衡量当前JSONPath接口的标准合规性。

**预编译值查询（0.3.0 已发布）**：新增可选PreparedValueQuery接口，一次准备纯Child执行计划，反复查询不同Json文档；旧Query接口完全保留。[使用方式、性能证据与适用边界](docs/prepared-values.md)。完整本地验收通过，正式包可匿名安装；另有实际四端外部消费者测试。

[词法器公共尾部去重](docs/tokenizer-common-tail.md)：四端实际编译产物进一步缩小，保留双轮性能守门和原始记录。

**0.3.3 count 与 Unicode 类别优化**：同一投影 Kubernetes OpenAPI 的四端 32 项全值对照中，23 项配对中位数领先 MoonJSON 0.7.0，Native 8/8；JS 等仍有未领先项。两轮重点 count 对照与专项回归见[完整原始数据和复现](docs/count-category-optimization.md)。

**0.3.0 真实任务与部署对照**：同一实际锁文件的 339 条依赖记录，首值和存在检测任务在 Native / JS 全部 24 个配对中位数领先 MoonJSON 0.7.0 的完整选择后处理方法；这是任务专用接口优势。两种 Wasm 主机的等价全值查询 12/16 项中位数领先，宽切片、递归以及部分部署体积/冷启动仍有劣势。 同一实际锁文件的四后端全值对照 13/20 项中位数领先（Native 5/5，JS 2/5，普通 Wasm 4/5，Wasm-GC 2/5），没有全面领先。[完整结果、限制与可移植复现包](docs/competitive-evidence-030.md)。

</details>

## 验证 / Verification

[0.4.0 发行源码](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/1a4e5777746185fb57a63d5da0991b11a1f2c6aa)的 [CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52677057052) 在四端各通过 322 项常规测试。[完整验收](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52677105222)各通过 4,749 项，含 753 项上游 CTS。

当前源码支持按请求和按命中输出 JSONL。`python3 tools/check_examples.py` 会启动实际 CLI，四端共核对 58 项。另有 [194 项 JSONL 检查](tools/query_jsonl_smoke.py)和 [69 项输出与故障检查](docs/cli-output-delivery.md)，后者包括 Linux 管道与 `/dev/full`。Wasm-GC 只接受内联数据，写失败时宿主可能直接终止。

[短正则版本完整矩阵](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52304685998)对应 `930de15`。主线的 [CTS 生成器](tools/make_cts_tests.py)还将直接查询的返回值和错误对象与完整解析路径逐项对照。[三场景 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52255318065)在 `9e67a23` 上逐端运行真实 CLI 和独立正则示例。详见[实验记录](experiments.md)。

以下是 Mooncakes 0.3.3 对应发行源码的历史记录。2026-12-28 在固定 SDK `moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9` 的 Linux 环境实测：

| 测试 | JS | Wasm | Wasm-GC | Native |
| --- | ---: | ---: | ---: | ---: |
| 仓库常规测试 | 261/261 | 261/261 | 261/261 | 261/261 |
| 固定上游 JSONPath CTS（包含于下一行） | 753/753 | 753/753 | 753/753 | 753/753 |
| 常规、固定 CTS 与独立生成测试全集 | 4688/4688 | 4688/4688 | 4688/4688 | 4688/4688 |
| CLI 实际进程 | 63/63 | 65/65 | 56/56 | 63/63 |
| JSON Lines 实际进程 | 39/39 | 41/41 | 29/29 | 39/39 |
| 长查询 Unicode CLI | 14/14 | 14/14 | 13/13 | 14/14 |
| 长十进制文档 CLI | 162/162 | 162/162 | 144/144 | 162/162 |
| 真实输出故障与慢消费者 CLI | 14/14 | 13/13 | 10/10 | 13/13 |
| 外部 API consumer、日志与配置审计应用 | 通过 | 通过 | 通过 | 通过 |

其中上游固定 [JSONPath CTS 修订 9c3681e](https://github.com/jsonpath-standard/jsonpath-compliance-test-suite/tree/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be) 为753例，已包含在4688例中；不重复计数。该版本用值和规范化路径同时验证，不代表所有输入的形式化证明，也不是赛事官方评分。

用一条命令在隔离的已提交 Git 快照中复现常规验收（需 Git、Python 3.10+、Node.js、MoonBit SDK）：

```sh
python3 tools/verify_acceptance.py
```

完整验收需提供固定的 CTS 和 Unicode 原始数据；工具记录真实退出状态、数量和每步日志，不修改原源码。参见[一键验收说明](docs/acceptance-runner.md)。

可选额外专项：[扩展 RFC 文法与 I-Regexp 独立合规审查](docs/extended-audits.md)，四端各 582 与 337 项独立测试并附公共 API 消费程序复现，未计入上表原完整回归。

性能比较采用相同输入和独立正确性检查；例如深层递归下降、重复动态正则、早停首值与混合筛选的结果各有取舍。保留所有轮次数字、测试复现及被拒绝的原型记录：[开发与验证记录](docs/development-history.md)、[性能与正确性总览](docs/validation.md)、[规范化路径输出对照](docs/normalized-path-formatting.md)、[JSON Lines 实测对照](docs/jsonl-release.md)、[首值查询](docs/callback-free-first.md)、[Unicode 词法](docs/lexer-spans.md)。

## 许可与来源 / License and sources

项目采用 [Apache-2.0](LICENSE)。标准语义参考 IETF [RFC 9535](https://www.rfc-editor.org/rfc/rfc9535) 与 [RFC 9485](https://www.rfc-editor.org/rfc/rfc9485)。固定上游 JSONPath CTS 是独立测试数据（[BSD-2-Clause](third_party/jsonpath-cts/LICENSE)），Unicode 数据采用 [Unicode License v3](third_party/unicode/LICENSE.txt)。验证记录中的外部来源及边界保留在对应文档中。
