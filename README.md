# moon_jsonpath — RFC 9535 JSONPath & RFC 9485 I-Regexp for MoonBit

[![MoonBit](https://img.shields.io/badge/MoonBit-v1.0-purple)](https://www.moonbitlang.com/)
[![RFC 9535](https://img.shields.io/badge/RFC-9535%20JSONPath-blue)](https://www.rfc-editor.org/rfc/rfc9535)
[![RFC 9485](https://img.shields.io/badge/RFC-9485%20I--Regexp-teal)](https://www.rfc-editor.org/rfc/rfc9485)
[![License](https://img.shields.io/badge/License-Apache--2.0-green)](LICENSE)

一个纯 MoonBit 编写、零外部依赖的 **RFC 9535 JSONPath 查询引擎** 与 **RFC 9485 I-Regexp 线性时间正则引擎**，原生对接 MoonBit 标准库 `Json` 类型，已在 Wasm-GC、Wasm、JS 与 Native 四个目标上验证。

A pure MoonBit, zero-dependency **RFC 9535 JSONPath query engine** paired with a linear-time **RFC 9485 I-Regexp (Thompson NFA)** matcher. Built natively on `moonbitlang/core/json` and validated across Wasm-GC, Wasm, JS, and Native targets.

---

## 核心特性 / Key Features

- **RFC 9535 语法与语义 / JSONPath semantics**
  - 根查询 `$`、当前节点 `@`、点号与方括号成员选择（支持单/双引号、`\uXXXX` 与 UTF-16 代理对、Unicode 标识符）
  - 通配符 `*`、正负数组索引 `[0]` / `[-1]`、完整数组切片 `[start:end:step]`（支持负步长与 `step == 0` 规范行为）
  - 递归下降遍历 `..`（前序遍历）、联合选择器 `[0, 2, -1]`
  - 过滤器表达式 `[? ...]`：存在性测试、逻辑运算 `&&` / `||` / `!`（严格遵循优先级）、括号分组、比较运算 `==` / `!=` / `<` / `<=` / `>` / `>=`、深度 JSON 结构比较、以及 RFC 9535 `Nothing` 比较语义
- **编译期静态类型检查 / Parse-Time Static Type Checking (RFC 9535 §2.4)**
  - 严格校验 `ValueType` / `LogicalType` / `NodesType` 参数与返回类型，以及比较运算中的 `SingularQuery` 约束，在解析阶段即时拦截非法查询
- **全部 5 个 RFC 9535 内置函数 + 可扩展函数注册表 / All 5 Standard Functions + Extensible Registry**
  - 内置：`length()`、`count()`、`match()`、`search()`、`value()`
  - 通过 `FuncRegistry::register` 注册自定义强类型扩展函数
- **内置 RFC 9485 I-Regexp Thompson NFA 引擎 (`iregexp/`)**
  - 独立子包，零依赖，支持字符类、量词 `{n,m}`、Unicode 通用类别 `\p{...}` / `\P{...}`、以及 RFC 9485 规定的 `.` 行为（排除 `\r` 和 `\n`）
  - 同一个已编译的模式可以重复使用；子串搜索按 Unicode 标量只扫描一遍。匹配用显式 epsilon 闭包及代数标记复用，避免每字符清零全体 NFA 状态。有限范围量词单值上限 1,000；自动机扩张预算 200,000 状态（资源限制，不是新增语法规则），见[资源说明](docs/iregexp-robustness.md)。
- **RFC 9535 §2.7 规范化路径 / Normalized Paths**
  - 每个匹配结果都附带规范化路径（如 `$['store']['book'][2]['title']`），严格按照单引号转义规则输出

---

## 项目架构 / Architecture

```text
moon_jsonpath/
├── moon.mod                      # Module manifest (midasilagan/jsonpath)
├── moon.pkg                      # Root package config
├── error.mbt                     # Structured JsonPathError (Lex/Parse/Type/UnknownFunction)
├── ast.mbt                       # RFC 9535 typed AST, Node, NormalizedPath (§2.7)
├── lexer.mbt                     # RFC 9535 tokenizer (Unicode, escapes, strict numbers)
├── functions.mbt                 # RFC 9535 §2.4 FuncType, FuncValue, FuncRegistry + 5 built-ins
├── regex_cache.mbt               # Private bounded per-registry compiled I-Regexp cache
├── parser.mbt                    # Logical frames, cached nested syntax & static checking
├── eval.mbt                      # Iterative descendant/equality/logic evaluator and APIs
├── eval_nested.mbt               # Explicit continuation scheduler for deep filters/functions
├── eval_value_stream.mbt         # Ordered pure-selector value cursors, no path allocation
├── eval_path_stream.mbt          # Resumable normalized-path traversal
├── eval_filter_reduction.mbt      # Safe presence/scalar demand reduction
├── jsonpath_test.mbt             # Bookstore, API & custom function tests
├── deep_traversal_test.mbt       # Deep/wide traversal, equality, regression tests
├── rfc9535_compliance_test.mbt   # RFC 9535 edge cases, slices, Nothing, static type tests
├── lexer_wbtest.mbt              # Lexer & NormalizedPath whitebox tests
├── iregexp/                      # Standalone RFC 9485 I-Regexp subpackage (zero deps)
│   ├── ast.mbt                   # Regex AST & RegexError
│   ├── unicode.mbt               # RFC 9485 §3.1 Unicode general categories
│   ├── parser.mbt                # I-Regexp parser
│   ├── nfa.mbt                   # Thompson NFA compiler & O(M*N) simulator
│   └── iregexp_test.mbt          # I-Regexp, Unicode and search tests
└── cmd/main/
    └── main.mbt                  # Runnable interactive demo CLI
```

---

## 快速开始 / Quick Start

### 环境要求 / Prerequisites
- MoonBit Toolchain (`moon` / `moonc v1.0+`)

### 构建、检查、测试与运行示例 / Build, Check, Test & Run Demo

```bash
# 静态检查（零警告）/ Strict check (0 warnings)
moon check --deny-warn

# 运行全部测试（默认 Wasm-GC）/ Run all tests (Wasm-GC)
moon test

# 跨目标测试 / Multi-target tests
moon test --target wasm
moon test --target js
moon test --target native

# 运行固定示例 / Run fixed demo CLI
moon run cmd/main
```

---

## 实际查询命令行 / Query CLI

独立 `cmd/query` 支持调用方提供 JSONPath 查询和 JSON 输入，提供 nodes / paths / values / first / exists / check 六种模式；原书店固定 demo 保持不变：

```bash
moon run --target native --frozen cmd/query -- \
  --query '$[?@.level=="ERROR"].message' \
  --file examples/audit-log.json --mode nodes --pretty
```

示例输出：`[{"path":"$[2]['message']","value":"disk write failed"}]`。文件及stdin实测支持 native/线性Wasm；JS/Wasm-GC 从 `--json` 参数输入。CLI 用明确非零退出码和 JSON 诊断区分错误，first 模式区分缺失与显式 null。更多实际日志/配置示例、权限范围、输入上限和平台诊断差异见 [查询 CLI](docs/query-cli.md)。

```bash
# 实际执行四后端的命令行输入/输出/状态码验收
python3 tools/query_cli_smoke.py --library .
# 真正独立外部模块的日志/配置审计、路径回查及编译复用
python3 tools/consumer_workflows.py --library . --workdir /tmp/jsonpath-audit-consumer
```

---

## 一键独立验收 / Reproducible acceptance runner

已安装 MoonBit SDK、Node.js、Git 和 Python 3.10+ 后，从 Git checkout 执行：

```sh
python3 tools/verify_acceptance.py
```

它只检出已提交的 `HEAD` 到新的外部目录，不修改原工作树、不下载依赖，逐一执行四目标严格检查和常规测试、实际 CLI 进程验收、两个独立消费者，并保留 `report.json` 与每步日志。若要生成固定上游及完整独立语料，提供本地的两份已固定输入：

```sh
python3 tools/verify_acceptance.py --cts /path/to/cts.json \
  --unicode /path/to/DerivedGeneralCategory.txt --out /tmp/jsonpath-acceptance-new
```

查看 [一键验收说明](docs/acceptance-runner.md) 获取数据源、报告字段与失败复现方式。以上为可重复的本地工程验证，不是赛事评分或官方认证。

---

## 作为独立项目依赖 / External consumer

使用当前 MoonBit toolchain 的本地 workspace（无需发布或登录）。在独立项目 `moon.mod` 中声明 `import { "midasilagan/jsonpath@0.1.0", }`，在 `moon.pkg` 导入 `"midasilagan/jsonpath" @jsonpath` 以及需要时的 `"midasilagan/jsonpath/iregexp" @iregexp`，执行 `moon work init . /absolute/path/to/moon-jsonpath`。完整 manifest 示例与离线复现见 [独立消费者验收](docs/consumer-parser.md)。

```sh
# 在库的干净副本执行，独立 consumer 目录必须尚不存在
python3 tools/consumer_smoke.py --library . --workdir /tmp/jsonpath-consumer-smoke
```

脚本真正构建并运行四目标 consumer、测试 README API、CLI 与公开接口；不依赖远程 registry，不代表已发布 package。

---

## API 使用示例 / Usage Examples

```moonbit
// 1. 解析并一次性查询 / One-shot query
let doc = @json.parse(raw_json)
let titles = @jsonpath.query_values("$.store.book[?@.price < 15].title", doc)
let paths  = @jsonpath.query_paths("$.store.book[?@.isbn].title", doc)
let first  = @jsonpath.query_first("$..book[-1].author", doc)
let has_it = @jsonpath.exists("$.store.bicycle.color", doc)

// 2. 预编译复用查询 / Compile once, evaluate many times
let q = @jsonpath.parse("$.store.book[?match(@.published, '2026-[0-9]{2}-[0-9]{2}')].title")
let nodes = q.eval(doc)
for node in nodes {
  println("\{node.path} => \{node.value.stringify()}")
}

// 3. 注册自定义函数扩展 / Register custom extension function
let reg = @jsonpath.FuncRegistry::default()
reg.register(
  "has_prefix",
  [@jsonpath.FuncType::ValueType, @jsonpath.FuncType::ValueType],
  @jsonpath.FuncType::LogicalType,
  fn(args) {
    match (args[0], args[1]) {
      (
        @jsonpath.FuncValue::Value(Some(Json::String(s))),
        @jsonpath.FuncValue::Value(Some(Json::String(prefix))),
      ) => @jsonpath.FuncValue::Logical(s.has_prefix(prefix))
      _ => @jsonpath.FuncValue::Logical(false)
    }
  },
)
let matched = @jsonpath.query_values(
  "$.store.book[?has_prefix(@.title, 'The ')].title",
  doc,
  registry=reg,
)
```

### 独立使用 `iregexp` 子包 / Standalone `iregexp` Usage

```moonbit
let ok1 = @iregexp.full_match("[0-9]{4}-[0-9]{2}-[0-9]{2}", "2026-12-24") // true
let ok2 = @iregexp.search("\\p{Lo}+", "MoonBit 黑客松 2026")              // true
let re  = @iregexp.compile("\\p{L}+")
let ok3 = re.full_match("हिन्दी") // false: vowel signs are marks, not letters
```

---

## RFC 9535 规范覆盖表 / RFC 9535 Coverage

| RFC 9535 Section | Feature | Status |
| --- | --- | --- |
| §2.2 Root Identifier | `$` | Supported |
| §2.3.1 Name Selector | `.name`, `['name']`, `["name"]`, Unicode & escapes | Supported |
| §2.3.2 Wildcard Selector | `.*`, `[*]` | Supported |
| §2.3.3 Index Selector | Positive & negative indices, strict integer grammar | Supported |
| §2.3.4 Array Slice Selector | `[start:end:step]`, negative steps, `step == 0` | Supported |
| §2.3.5 Filter Selector | `&&`, `||`, `!`, comparisons, `Nothing`, deep equality | Supported |
| §2.4 Function Extensions | Static type checking + `length`, `count`, `match`, `search`, `value` + custom registry | Supported |
| §2.5.1 Child Segment | Dot & bracketed union selectors | Supported |
| §2.5.2 Descendant Segment | `..name`, `..*`, `..[...]` | Supported |
| §2.7 Normalized Paths | Canonical single-quoted escaping | Supported |
| RFC 9485 I-Regexp | Thompson NFA, Unicode categories, `.` excludes CR/LF | Supported |

---

## 测试结果 / Verification

- 独立 JSONPath 标准测试集：**753/753**。有效查询同时检查值和规范化路径；无效查询必须在解析时被拒绝。通过该版本测试集不等于形式化证明。
- Unicode 17 数据替换了手写字符段；无锚点搜索不再复制输入或为每个起点重扫。五篇示例文档标题的 JS 基准：226.22 µs → 15.58 µs（约 **14.5×**，不是所有查询的通用加速比）。
- 迭代式 descendant 遍历与 JSON 结构相等比较，避免递归调用栈溢出和未匹配节点的路径快照；4000 层混合树回归实际覆盖。新增 8 项后该轮四个目标各 **789/789**（含 753 项固定标准测试）。在 4,000 层稀疏查询的特定 JS release 基准，单次中位耗时由 68,992.86 µs 降至 683.61 µs，进程峰值 RSS 中位数从 615,540 降至 58,232 KiB，不是通用性能承诺。
- I-Regexp 后续修正字符类裸短横位置，改用显式闭包与复用代数标记，预先限制过大的自动机展开；新增 11 项回归与 153 个独立合成 holdout 测试组。该轮含固定CTS和生成holdout，四目标各 **953/953**，常规47项。特定10,000字符稀疏匹配样本 JS release 449,177.71→877.95 µs/次（约511.6×，非通用加速比）。
- I-Regexp 分组解析与 AST 编译改为显式帧，保持公开 AST、精确错误位置与 Thompson 状态布局；4000层原先 parser 和 compiler 都溢出的测试已修复，并在四后端实测20,000层纯分组、8,000层真实Seq AST。该轮常规59项，含固定CTS及两套holdout，四目标各 **1074/1074**。不是无限深度或全部资源安全承诺。
- JSONPath自身逻辑分组/否定及真实嵌套过滤、类型化函数语法与求值改用显式帧、按依赖缓存和深层续帧调度。四后端实测4000层逻辑、2000真实过滤/函数、1200嵌套count与4000层直接函数AST。保持公开AST/API、精确静态诊断、短路、重复路径和原正则实现。该轮常规84项，含固定CTS和三套holdout，四目标各 **1255/1255**。
- 首值、存在性及纯值列表在无filter的查询使用保序值游标，避免全部规范化路径物化；有任何filter则完整求值以保留用户函数行为。特定30,000行早首值JS release 14,255.63→35.89 µs（约397×，非通用倍数），完整纯值列表12,171.08→1,232.12 µs。该轮常规99项，含固定CTS及四套holdout，四目标各 **1546/1546**。
- 默认match/search共享私有有界per-registry编译缓存，保留12条目、512长度键、单项8192/总32768保守状态上界和16候选槽；大NFA不retain，原编译限制/错误false/注册覆盖原样。特定4,000行固定模式JS release约3.34×，重复动态1.85×；unique等有小幅代价，并非通用加速。该轮常规离线 **116项**，含固定CTS和五套独立holdout生成器，四目标各 **1611/1611**。
- 带路径的纯查询新增私有单轨迹游标；仅最终 Node 物化独立路径数组，保序/重复/公开接口不变。浅层密集末段、单段、短纯参数及含filter的查询自身仍使用原直接求值，必要时完整生成纯子查询后才交给回调。固定CPU的4,000层具体路径 JS release 样本45,003.51→837.35 µs（约53.75×），30,000行稀疏路径约3.87×；并非通用加速承诺。该轮常规离线 **125项**，含固定CTS及六套独立holdout生成器，四目标各 **1900/1900**。
- 过滤器内部纯存在测试与实际 LogicalType/ValueType 实参，不再物化无用 Node 路径；确定前缀直接读，首项或前两项归约且保留重复、Nothing/null及运行期类型切换。任何可达filter与NodesType仍完整执行回调及真实路径，既有纯值游标源码不变。固定CPU JS release 的20,000行简单存在8,572.37→3,139.44 µs，100行×1,000子项早存在12,020.33→364.82 µs（约32.95×），非通用倍数。该轮常规离线 **134项**，含固定CTS与七套独立holdout，四目标各 **2149/2149**。
- 修复 RFC 9535 Unicode scalar 字典序：MoonBit String 默认长度优先 UTF-16 shortlex 在 ASCII 反长度和 BMP/补充平面边界的真实父版四后端均失败；采用首差标量顺序与安全前缀块，父版新328组独立oracle仅143通过，候选328/328。普通标量等价、宽结构连续标量比较与非JS SDK长度计数优化；无规范化、无身份捷径、原有回调及API不变。Native长ASCII长度计数持续守门4,918.92→794.16µs（约6.19×，特定样本），JS保留原长度计数。该轮常规离线 **145项**，含固定CTS及八套独立holdout，四目标各 **2488/2488**。
- 独立 consumer 本地 workspace 实际导入两个子包，四目标严格 check/build/run、原CLI及公开声明均通过。修复 RFC ValueType 参数内部 bracket 空白误接受与非 RFC 扩展函数名误接受（register/get 原接口保留，非 RFC 拼写改名后调用）；新8项父版四端各5/8，Python 独立172组父JS37/172、候选172/172。Lexer 单标量 lookahead 减少早词法失败时整输入复制，特定附300,000 emoji 的早非法查询 JS release 18,623.85→113.12µs，RSS112,104→58,856KiB；并非通用加速。一次长有效分段样本有退化，另七次复测未见持续显著回退。该轮常规离线 **153项**，含固定CTS与九套独立holdout，四目标各 **2668/2668**。公开 API 声明不变。
- 修复真实合法可互操作的长指数抵消：SDK 对指数过早钳位可能误读数学值恰为1的超长小数。精确规整科学十进制后交原SDK舍入；常规整数首次扫描直接累积精确Int64，保持索引/切片范围、负零、符号、非互操作 Double 策略及公开API不变。新11项公开回归、323独立Python组，父版首8项四端各6/8，独立组各320/323；候选全部通过。真实独立consumer新增准确数值回归，父JS失败、候选四端通过。特定25,000宽整数union JS release 25,077.77→17,161.52µs、峰RSS212,964→138,508KiB；实际收益/波动见文档，不是通用速度承诺。该轮常规离线 **164项**，含固定CTS及十套独立holdout，四目标各 **3002/3002**。
- I-Regexp 宽类保留原 AST 和匹配语言，私有区间并集/密集位集、Unicode17 分类分页与每步一次标量分类、流式量词数字扫描。独立 DP oracle 的180模式11,520断言、全部1,112,064合法标量分类及18组动态JSONPath，未改父版已通过新278组，故本轮为真实性能/资源改进。该轮同输入JS release 对3000项宽类未命中20.25×、末端命中8.72×（另七次25.79×）、混合类别5.08×、真实Unicode JSONPath筛选1.44×；普通短匹配与单次编译存在波动/代价，参见完整数据与失败分支。该轮常规离线 **174项**，固定CTS及十一套独立holdout完整四端各 **3290/3290**，真实外部 consumer 和原CLI 四端验证通过，公共接口不变。
- 新增独立实用 `cmd/query` 与真正外部日志/配置审计 consumer，四目标实际命令行进程验收 **240/240**（JS56、Wasm65、Wasm-GC56、Native63），含真实文件/stdin、16MiB边界、4000层深输入/输出、Unicode与错误通道/非零状态。8项CLI package常规回归，原b15独立分支四端各3010/3010；在已公开Unicode正则谓词索引版本a2ed204上集成后，既有固定CTS、十一套生成holdout及原消费接口/demo全部保留，该轮常规离线 **182项**、四目标各 **3298/3298**。新外部审计应用独立 check/build/run/report 四端通过，未改变库公开声明；本地验证不是赛方验收。
- 混合 filter 查询保留逐段全部真实回调，将纯段之间的临时路径消除、值入口不构造外层路径，首值和存在性只在最后 filter 屏障完成后早停；修复运行时 registry 不匹配实参数量的直接/深调度越界。120组独立有序节点/调用日志及8项固定宿主健壮性检查，当前常规离线 **190项**、完整四目标各 **3426/3426**；实际CLI 240进程与两个独立消费模块四端通过。真实深3200层和宽100,000输出的配对性能及普通短查询代价见 [有序回调屏障](docs/mixed-filter-barriers.md)。
- 宿主扩展类型防御进一步覆盖相同参数数量但类型不兼容、参数求值中同长度签名变化、声明返回类型与实际结果不一致。三组新增失败用例通过；当前完整四端 3429/3429，常规193项。明确性能与兼容边界见 [运行时类型契约](docs/runtime-type-contract.md)。
- [总体复现与既有验收](docs/validation.md)；[深层遍历](docs/deep-traversal.md)；[I-Regexp闭包和预算](docs/iregexp-robustness.md)；[正则深分组](docs/iregexp-nesting.md)；[JSONPath深逻辑/过滤/函数](docs/jsonpath-filter-depth.md)；[首值/存在性/纯值流](docs/value-stream.md)；[有界编译复用](docs/regex-cache.md)；[单轨迹路径设计](docs/path-stream.md)；[过滤器实参/存在归约](docs/filter-reduction.md)；[Unicode标量排序、结构比较与独立真实性能](docs/comparison.md)；[独立消费者、解析语法边界及长输入](docs/consumer-parser.md)；[数字语法、精确位移和整数快路径](docs/numeric-boundaries.md)；[Unicode正则谓词索引、独立语义证据](docs/iregexp-unicode-integrity.md)；[最新实用查询CLI与外部审计应用](docs/query-cli.md)。

---

## 开源许可 / License

项目代码采用 [Apache License 2.0](LICENSE)；Unicode 分类数据使用 [Unicode License v3](third_party/unicode/LICENSE.txt)，标准测试集遵循[上游 BSD-2 许可](third_party/jsonpath-cts/LICENSE)。原创新建项目，参考规范为 IETF [RFC 9535](https://www.rfc-editor.org/rfc/rfc9535) 与 [RFC 9485](https://www.rfc-editor.org/rfc/rfc9485)。
