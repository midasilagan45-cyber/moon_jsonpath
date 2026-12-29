# 一条支付规则，三种查询方式

**如果查询只执行一次，用 `query_values`。若规则固定、文档很多，调用一次 `prepare_values` 并复用。** 即使每份文档都重新准备，进入短字段计划的查询也只需解析一次，无需再运行通用解析器。这里测量的是已解析文档上的库调用。读 JSONL、解析 JSON、生成路径、写终端以及进程启动均不在图中的计时区间内。

[![支付示例的四端两轮对照，数据见下表](payment-comparison.svg)](prepare-once-evidence.zip)

[输入](../examples/payment-traces.jsonl)是三个合成请求。第二行出现了 `repay-api`，按 [RFC 9535 的整串匹配](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4.6)不应当命中。将 `match` 换成 [`search`](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4.7) 可观察子串匹配带来的差异。正式计时固定用下式，三份文档依次命中 1、0、2 个 span。

```text
$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]
```

## 先复核数据

在仓库根目录用 Python 3.10+ 执行第一条命令。它只读[已归档记录](prepare-once-evidence.zip)，校验摘要和输入，按顺序检查每个进程的标签、轮次、计数和汇总并重算结果。第二条命令需要完整 Git 历史，对照 [6329212](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/632921246ad7518af889e3f949dbe7615cd8c621) 及[测量版本 af22e95](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/af22e9500acea9e92f8261aec8e6147f930d732e)各 90 个 MoonBit 构建输入。

```sh
python3 tools/report_scenarios.py --once-study
python3 tools/report_scenarios.py --once-study --check-source af22e95
```

| 调用方式 | 本库 Git 版 | MoonJSON 0.8.0 | 每进程批次 |
|---|---|---|---:|
| 直接查询 | 每份文档 `query_values` | `select(doc, path[:])` | 2,500 |
| 逐份编译再查 | 每份文档 `prepare_values` 后 `eval_values` 一次 | `compile` 后 `select` 一次 | 2,500 |
| 预编译后复用 | 计时前准备一次，循环内 `eval_values` | 计时前编译一次，循环内 `select` | 25,000 |

四端均在本地 Linux x86-64（WSL2、逻辑 CPU 2）上串行测量。SDK 为 `moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`，JS 用 Node.js 26.12.1。两边都用 release 构建，使用相同的文档和查询。每进程先校验完整有序值，预热 10 批。计时中保留结果、累计命中总数，结束时再检查总数和末批有序值。[计时循环](../tools/bench_scenarios.mbt.in)与[调用适配](../tools/bench_scenarios.py)可直接审阅。这里的逐份编译在预热后的进程内进行。

每组交替启动四个进程，其中两次运行同一份 `6329212` 旧版二进制作为 A/A 对照，另两次运行候选和对手。**每轮先算同组对手耗时除以候选耗时，再取十个比值的中位数。** 两轮都达到 1.05 且各自严格快于对手至少 8/10 组才判领先。对手领先用反方向重新计算。其余记作未决。

## 实测结果与局限

| 后端 | 直接查询 | 逐份编译再查 | 预编译复用 | 逐份编译对两份旧版的中位比范围 | 同时快于两份旧版 |
|---|---:|---:|---:|---:|---:|
| JS | 2.163 / 2.098 | 1.648 / 1.736 | 4.901 / 5.212 † | 1.564–1.616 | 10 / 10 |
| Wasm | 1.781 / 1.883 | 1.460 / 1.528 | 8.216 / 7.925 | 1.436–1.558 | 9 / 10 |
| Wasm-GC | 2.318 / 2.231 † | 2.121 / 2.109 † | 3.848 / 4.164 | 1.811–1.926 | 10 / 9 |
| Native | 2.175 / 2.329 † | 1.932 / 1.547 | 9.023 / 8.785 | 1.430–1.703 | 10 / 10 |

支付 12 项的两轮胜组数均为 10/10、10/10，合计 240/240。† 表示同一旧版两次运行的配对中位比至少一轮超出 0.90–1.10。所有轮次都保留。直接查询与复用的求值路径未改动，不能把相对于 MoonJSON 的全部差距归因于这次优化。

### 波动有多大

再看每一组而非只看中位数。以两次对照中较慢的用时除以较快的用时，观察同组测量的波动。下表是一项补充核对，不用于筛除测量或推断统计显著性。

| 支付调用 | 80 组中最小的对手耗时比 | 大于 1.05 | 比值大于同组对照波动 | 对照波动大于 1.10 |
|---|---:|---:|---:|---:|
| 直接 | 1.284 | 80/80 | 80/80 | 38/80 |
| 逐份编译 | 1.089 | 80/80 | 77/80 | 43/80 |
| 复用 | 2.643 | 80/80 | 80/80 | 48/80 |

有 3 组逐份编译的优势小于或等于同组对照波动。机器和调度会影响绝对时间和相对比值，特别是小文档。公开归档中的 `raw.jsonl` 每个进程依次记录批次、总命中数、每批微秒、进程墙钟秒、CPU 秒和峰值 RSS（KiB）。后面三项包含进程启动。

### 其他工作负载

| 固定输入和调用方式 | 本库领先 | 对手领先 | 未决 | 本库更快的组数 | A/A 提示 |
|---|---:|---:|---:|---:|---:|
| 商品、支付、配置，直接与复用 | 24 | 0 | 0 | 480/480 | 10 |
| 同样三个场景，逐份编译 | 12 | 0 | 0 | 238/240 | 5 |
| Kubernetes OpenAPI 字段投影，逐份编译 | 12 | 1 | 3 | 266/320 | 5 |

独立输入取自[固定 Kubernetes 版本](https://github.com/kubernetes/kubernetes/blob/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json)的 1,062 项操作。递归筛选、带正则的存在性检查及逻辑或在四端均达门槛。固定索引 `$.api.operations[0].operationId` 在 Wasm 上为 0.881 / 0.889，胜组 0/10、1/10，对手领先。JS、Wasm-GC 和 Native 未决。不能把这一项和[先前的直接 API 测量](descendant-filter.md)或[预编译复用](prepared-field.md)混为一谈。这里没有测整份 OpenAPI 的解析时间。

**后续改进。** [短路径与下标复测](selector-performance.md)保留相同首项查询与对手版本。首项逐份编译的四个后端均达到门槛。原始数据留在本页，便于区分测试轮次。

### 一次准备的成本

先前的[字段复用](prepared-field.md)先构造通用查询树，再重读相同词元。现在，默认注册表下少于 64 个词元的短字段过滤器，若被[受限语法](../field_filter.mbt)完整识别，就从紧凑的类型化计划[构造等价的通用查询树](../prepared_values.mbt)，供运行时替换函数时使用。比较、存在性、`match`、`search` 和按次序的 `&&` 可以进入该路径。只要不完全符合，或调用方在准备时传入注册表，便从首个词元用通用语法处理。保留类型检查、回调顺序、短路、重入与错误位置。

- Native 逐份编译每批三份支付日志，由独立重链接的计数探针记录外部 `mi_malloc` 请求。每个版本三次结果一致，398 次降到 284 次，11,958 字节降到 8,130 字节。只计循环内外部请求，不能代替全部内存或 RSS。
- 仅使用预编译接口的最小程序，普通与正则输入的八个制品体积增长 0.04%–0.91%。只用直接查询的八个制品字节数不变，未要求二进制哈希相同。
- 独立生成的 36,000 条短查询包括 12,000 条递归过滤。合法查询对照通用求值，进入该计划时另比查询树结构。非法查询对照错误。另有[注册表覆盖与数字原文测试](../prepared_values_wbtest.mbt)。

## 重新测量

用含 `6329212` 的完整仓库，在 Linux 或 WSL2 运行。要求已安装 SDK、Node.js、Native 工具链、Python 3.10+ 和 Git。输出目录须为新的仓库外目录。默认下载并校验[固定版本](../tools/bench_support.py)的对照包。已有缓存可加 `--offline`，只测支付日志可加 `--payments`。去掉 `--target all` 只跑 JS。

```sh
python3 tools/bench_scenarios.py --git-control 6329212 --single-use --target all --out ../once-run
python3 tools/report_scenarios.py --run ../once-run
python3 tools/bench_scenarios.py --git-control 6329212 --target all --out ../direct-and-reuse
python3 tools/report_scenarios.py --run ../direct-and-reuse
```

独立样本和分配探针随归档附带。校验归档后可在仓库根目录执行以下命令。OpenAPI 探针读取固定公开文件。分配探针另需 GNU 链接工具和使用 mimalloc 的 Native 运行时。

```sh
python3 -m zipfile -e docs/prepare-once-evidence.zip ../once-evidence
python3 ../once-evidence/probe/probe-single.py --target all --out ../once-openapi
python3 tools/report_scenarios.py --run ../once-openapi
python3 ../once-evidence/probe/allocation-single.py ../once-counters ../once-run/native/stable ../once-run/native/candidate
```

`screen/` 留存换用正式脚本前的初测，文件内的 `direct-` 是旧输入名，实际使用逐份编译适配器。它的 960 个进程不计入三张正式表。正式记录共 4,160 个进程，来自同一个候选源码快照 `552f0bf`。它和初测的 `c8570ba` 是本地标识。归档 `library.json` 保存两版全部构建输入的文件名和 SHA-256，唯一变化为 `prepared_values.mbt`。正式发行的 Mooncakes 0.3.3 不含本次优化。
