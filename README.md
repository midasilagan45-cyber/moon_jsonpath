# moon_jsonpath

[![MoonBit](https://img.shields.io/badge/MoonBit-SDK-purple)](https://www.moonbitlang.com/)
[![RFC 9535](https://img.shields.io/badge/RFC-9535%20JSONPath-blue)](https://www.rfc-editor.org/rfc/rfc9535)
[![RFC 9485](https://img.shields.io/badge/RFC-9485%20I--Regexp-teal)](https://www.rfc-editor.org/rfc/rfc9485)
[![License](https://img.shields.io/badge/License-Apache--2.0-green)](LICENSE)
[![Mooncakes 0.3.3](https://img.shields.io/badge/Mooncakes-0.3.3-blue)](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3)
[![MoonBit CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/workflows/ci.yml/badge.svg)](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/workflows/ci.yml)

MoonBit 的 JSONPath 查询库，支持 [RFC 9535](https://www.rfc-editor.org/rfc/rfc9535) 语法。可以直接查询标准库 `Json`；返回值、对应路径、首个结果或是否存在均有独立接口。`iregexp/` 子包可以单独使用，实现 [RFC 9485](https://www.rfc-editor.org/rfc/rfc9485) 的 I-Regexp 匹配。

A MoonBit JSONPath library using the standard `Json` type, with a standalone I-Regexp matcher. The same API has been exercised on JS, Wasm, Wasm-GC and Native. The module has no third-party package dependency.

## 快速开始 / Quick start

**从一个实际问题开始**　[筛选有库存的商品、从 JSONL 追踪支付错误、定位多层配置里关闭 TLS 的接口](docs/worked-examples.md)。三组示例包含输入文件、可复制的命令、精确输出和四端检查脚本。

**一条命令试用**：无需克隆仓库、无需 Mooncakes 账号；安装 [MoonBit SDK](https://www.moonbitlang.com/download/) 后运行下面的已核验 0.3.3 预编译命令行。库安装和 Native CLI 安装亦已核验（见下方）。实测 SDK 为 `moonc v1.0.0-rc3+59b6157b9`、`moon 0.1.20261218`（Linux）。

```sh
moonx midasilagan45-cyber/jsonpath/cmd/query@0.3.3 \
  --query '$[?@.level=="ERROR"].message' \
  --json '[{"level":"INFO","message":"ready"},{"level":"ERROR","message":"failed"}]' --mode nodes
# [{"path":"$[1]['message']","value":"failed"}]
```

**也可以直接打开**：[JSONPath 浏览器实验台](https://midasilagan45-cyber.github.io/moon_jsonpath/)，使用编译后的 MoonBit JavaScript 引擎，可试验六种查询模式、正则及规范化路径，无需登录且输入不上传。[从源码构建与运行](docs/browser-playground.md)。

**核验证据入口**：

- [仓库验收清单](SUBMISSION_CHECKLIST.md)：九项工程要求、公开版本、实际 CI 和复现命令。
- [Mooncakes 0.3.3](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3) · [发行及匿名安装记录](docs/registry-release.md) · [标准合规 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52211400254)，四后端各 4,688/4,688（含固定 RFC 9535 CTS 753/753）。
- [竞品同口径对照](docs/full-rfc9535-comparison.md) · [真实任务、部署成本与复现包](docs/competitive-evidence-030.md)，[0.3.2 真实全值对照](docs/tokenizer-common-tail.md#real-world-full-selection-comparison) · [Kubernetes OpenAPI 投影数据四端对照](docs/openapi-real-comparison-032.md) · [count 与 Unicode 类别实现优化及复现](docs/count-category-optimization.md)，明确保留当前未领先的工作负载。

也可使用 `mkdir -p ./jsonpath-bin && moon install --bin "$PWD/jsonpath-bin" midasilagan45-cyber/jsonpath/cmd/query@0.3.3` 安装本地 Native 命令行工具（Linux 实测）。[无仓库安装、文件权限及独立验证](docs/registry-cli-install.md)。

**真实数据案例**：以 Kubernetes v1.34.0 的 3.8 MB 公开 OpenAPI 文档进行离线目录查询，Native 与线性 Wasm 各 6 条查询、1,736 个匹配的位置和值全部与独立参考结果一致。[运行说明和验证脚本](docs/real-openapi-workflow.md)。 另以固定版本 TypeScript 的依赖锁定文件演示版本、可选依赖、引擎约束等元数据查询；JS、Native 与线性 Wasm 的文件/stdin 共 36/36 次真实进程通过。[复现步骤](docs/real-lockfile-workflow.md)。


在已安装 MoonBit SDK 的环境克隆此仓库。从仓库根目录检查、构建、运行固定示例：

```sh
moon check --deny-warn --frozen
moon build --frozen
moon test --frozen
moon run --frozen cmd/main
```

查询实际 JSON 文件。例如从日志筛出错误消息：

```sh
moon run --target native --frozen cmd/query -- \
  --query '$[?@.level=="ERROR"].message' \
  --file examples/audit-log.json --mode nodes
```

```json
[{"path":"$[2]['message']","value":"disk write failed"}]
```

配置筛选示例：

```sh
moon run --target native --frozen cmd/query -- \
  --query '$.services[?@.enabled==true && @.timeout_ms>$.defaults.timeout_ms].name' \
  --file examples/service-config.json --mode values
# ["worker"]
```

`cmd/query` 支持 `nodes`、`paths`、`values`、`first`、`exists`、`check` 六种模式。所有目标支持 `--json`；Node.js、Native 和线性 Wasm 实测支持文件与标准输入。无匹配是正常结果，错误返回非零退出码。 使用 `--jsonl` 对日志逐行查询，一行一个 JSON 文档，每个成功记录输出一行带原物理行号的 JSON；Node.js / Native / 线性 Wasm 支持真实流式文件和标准输入，首个错误即停。Node.js 使用只读文件描述符与 64 KiB 输入块，保持 16 MiB 总输入上限；Wasm-GC 仍仅支持内联输入。`first` 区分缺少结果与实际 JSON `null`。

[命令行完整说明、实际用例和错误格式](docs/query-cli.md)。长十进制指数抵消在文档输入与 JSON Lines 中保留原数值拼写，比较使用正确的 binary64 值：[兼容性说明与独立测试](docs/cli-document-numbers.md)。Node、Native 与线性 Wasm 支持可检查的输出交付；不同宿主的失败语义和逐行确认成本见[真实 I/O 交付验证](docs/cli-output-delivery.md)。

## 作为库使用 / Library API

模块已在 [Mooncakes](https://mooncakes.io/) 公开发布。最新正式发行版为 `0.3.3`，安装与发行状态及匿名下载验证见[发行记录](docs/registry-release.md)；历史版本 `0.3.2`、`0.3.1`、`0.3.0`、`0.2.8`、`0.2.7`、`0.2.6`、`0.2.5`、`0.2.4`、`0.2.3`、`0.2.2`、`0.2.1`、`0.2.0`、`0.1.1`、`0.1.0` 仍可安装；注册表版本可用 `moon view midasilagan45-cyber/jsonpath --json` 查询。独立项目安装对应发行版无需注册表账号：

```sh
moon add midasilagan45-cyber/jsonpath@0.3.3
```

也可手动在 `moon.mod` 写入：

```moonbit
import { "midasilagan45-cyber/jsonpath@0.3.3", }
```

在 `moon.pkg` 导入需要的包：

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

适用于高频重复的值查询；一次性查询仍可直接使用既有 API。[准备开销与适用边界](docs/prepared-values.md)。

[重复查询复用的实测对照与复现材料](docs/registry-reuse-comparison.md)：联合索引场景受益明显；其他查询的收益与竞品差距如实保留。

[默认注册表延迟初始化冷解析基准](docs/parser-cold-parse-benchmark.md)：JS 与 Native 普通路径分别 2.45×、2.37× 实测加速；函数过滤有轻微波动或退步，完整原始记录与复现命令一并提供。本指标不等于端到端查询提速。

扩展函数采用 `ValueType`、`NodesType`、`LogicalType` 的显式类型声明。用 `FuncRegistry::register` 注册，查询和求值时传入同一个 registry；参见[独立 consumer](docs/consumer-parser.md)及[运行时类型契约](docs/runtime-type-contract.md)。

### 独立 I-Regexp / Standalone I-Regexp

`iregexp/` 可以不经过 JSONPath 调用：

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
| `eval.mbt`, `eval_nested.mbt` | 查询求值、显式深层过滤续帧 |
| `eval_value_stream.mbt`, `eval_path_stream.mbt` | 保序值及路径游标 |
| `eval_filter_reduction.mbt`, `eval_mixed_values.mbt` | 存在/首值归约与混合筛选屏障 |
| `functions.mbt`, `regex_cache.mbt` | 内置函数、自定义注册表及有界编译复用 |
| `iregexp/` | 正则解析、Thompson NFA、Unicode 分类和独立测试 |
| `cmd/main/`, `cmd/query/` | 固定 API 演示及实用查询 CLI |
| `tools/`, `docs/` | 独立测试生成、验收、基准和设计记录 |

## 竞品与性能证据 / Comparative evidence

**核心验证证据（0.3.3 源码）**：固定上游 RFC 9535 JSONPath CTS 四端各 753/753；独立生成测试与常规测试完整矩阵各 4688/4688；[0.2.4 四端基准](docs/four-target-benchmark.md)；[匿名安装与发行记录](docs/registry-release.md)。这些是可复现的测试结果，不是认证或赛事评分。

**公开 API 对照（0.2.6 / MoonJSON 0.5.2、0.7.0）**：相同 SDK、独立合成数据及 63 个查询用例，三发行版四端均通过；本库另外验证规范化位置。Native 5,000 条日志的已编译 ERROR 过滤查询，配对耗时比中位数 3.80×，独立复测 3.25×（共享主机有波动）；重复索引联合及部分普通全值查询则慢于对照库。参见[完整对照、边界及可复现代码](docs/public-api-comparison.md)。新增 [Unicode 两级类别表去重](docs/unicode-page-dedup.md)：保持 Unicode 17 与公开 API，独立分类验证、实际产物体积和双轮性能结果。另有 [0.2.8 与 MoonJSON 0.7.0 同口径复测](docs/public-api-comparison.md#028-vs-moonjson-070-exact-release-follow-up-2026-12-27)，全部原始记录和慢项都保留。

**完整标准测试集对照（0.2.8 / MoonJSON 0.7.0）**：同一固定上游 RFC 9535 CTS 全部753例，两份准确发行包四端逐项验证，本库均753/753（含值和规范化路径），对照库均745/753（值与非法语法拒绝）。[八项可复现差异、原始结果及复现下载](docs/full-rfc9535-comparison.md)。此结果仅衡量当前JSONPath接口的标准合规性。

**预编译值查询（0.3.0 已发布）**：新增可选PreparedValueQuery接口，一次准备纯Child执行计划，反复查询不同Json文档；旧Query接口完全保留。[使用方式、性能证据与适用边界](docs/prepared-values.md)。完整本地验收通过，正式包可匿名安装；另有实际四端外部消费者测试。

[词法器公共尾部去重](docs/tokenizer-common-tail.md)：四端实际编译产物进一步缩小，保留双轮性能守门和原始记录。

**0.3.3 count 与 Unicode 类别优化**：同一投影 Kubernetes OpenAPI 的四端 32 项全值对照中，23 项配对中位数领先 MoonJSON 0.7.0，Native 8/8；JS 等仍有未领先项。两轮重点 count 对照与专项回归见[完整原始数据和复现](docs/count-category-optimization.md)。

**0.3.0 真实任务与部署对照**：同一实际锁文件的 339 条依赖记录，首值和存在检测任务在 Native / JS 全部 24 个配对中位数领先 MoonJSON 0.7.0 的完整选择后处理方法；这是任务专用接口优势。两种 Wasm 主机的等价全值查询 12/16 项中位数领先，宽切片、递归以及部分部署体积/冷启动仍有劣势。 同一实际锁文件的四后端全值对照 13/20 项中位数领先（Native 5/5，JS 2/5，普通 Wasm 4/5，Wasm-GC 2/5），没有全面领先。[完整结果、限制与可移植复现包](docs/competitive-evidence-030.md)。

## 验证 / Verification

2026-12-28 在固定 SDK `moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9` 的 Linux 环境实测：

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
