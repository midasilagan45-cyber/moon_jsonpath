# 逐份处理支付日志时，过滤器做了哪些工作？

本文记录 `f1441bb` 的历史实验。后续[递归成员过滤](descendant-filter.md)保留相同支付输入，另测配置审计与嵌套操作列表。可用 `python3 tools/report_scenarios.py --field-study --check-source f1441bb` 核对本版源码。

```jsonpath
$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]
```

对[三行日志](../examples/payment-traces.jsonl)逐行调用 `query_values(path, doc)`，预期分别为 **1、0、2** 个 span。第二行的 `repay-api` 在服务名中间含有 `pay-`，无法通过整串匹配。两边都在计时内接收查询字符串，每份文档都重新解析。这里测量的是 [Git 源码](../field_filter.mbt)的库调用。JSON 解码、进程启动、文件读取与 CLI 输出耗时另计。Mooncakes 0.3.3 尚不包含这项优化。

## 如何复核

已克隆仓库的读者运行第一条即可复算。使用 Python 3.10 或更高版本，无需联网、编译或解压。Windows 管道输出可用 `python -X utf8 tools/report_scenarios.py --field-study` 保留表格里的短横线。后两条在 Linux 或 WSL2 的完整克隆里构建当前 HEAD、[上一版 930de15](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/930de152a13bef801ae029055b4cd30048503228) 和 [MoonJSON 0.8.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path)，重新计时。新机器的数值会有差异。

```sh
python3 tools/report_scenarios.py --field-study
python3 tools/bench_scenarios.py --git-control 930de15 --payments --target all --out ../payment-replay
python3 tools/report_scenarios.py --run ../payment-replay
```

完整复跑时去掉 `--payments`。需要 MoonBit、Node.js、Native 工具链与可用的 Mooncakes 缓存或下载权限。可用 `--cpu 2` 指定已允许的逻辑 CPU。原始记录在 [field-filter-evidence.zip](field-filter-evidence.zip)。`library.json` 保存了新旧库的逐文件 SHA-256，可以把本地测量快照映射到 Git 中对应的源码。`scenarios/` 与 `openapi/` 两次实验的库文件相同，各自单独构建。`screen/` 保留初筛与未入选方案，未混入主表。

## 同机独立重建

2026-12-28，Intel Core Ultra 7 155H，WSL2 Linux x86-64，固定逻辑 CPU 2。MoonBit 0.1.20261218，moonc v1.0.0-rc3+59b6157b9，Node 26.12.1。保留[三场景原方案](scenario-timings.md)的输入摘要、输出检查、预热、调用方式和交替进程顺序。每进程直接查询 2,500 批，预编译 25,000 批，每批支付有三份文档。每组各启动四个 Release 进程，包括两次完全相同的旧版、一份新实现和一份对照库。计时前后都核对完整有序结果，另检查命中总数。

先在同一组内计算「对照耗时 ÷ 新实现耗时」，再取 10 组中位数。比值大于 1 表示本库更快。每个方向都要求两轮分别达到 1.05×，且每轮严格胜出至少 8/10 组，才记稳定领先。旧版列汇总两轮、两份旧版的四个中位数范围。下表的胜组数仅对 MoonJSON。原始报告中 `!` 标出两份相同旧版的比值偏离 1 超过 10% 的组合。

| 支付日志 | 直接查询 · 旧版 / 新版 | 直接查询 · MoonJSON / 新版 | 胜组数 | 预编译 · MoonJSON / 新版 |
|---|---:|---:|---:|---:|
| JS | 1.931–2.220 | 2.185 / 2.063 | 10 / 10 | 2.502 / 2.596 |
| Wasm | 2.035–2.098 | 1.881 / 1.882 | 10 / 10 | 2.695 / 2.750 |
| Wasm-GC | 2.303–2.354 | 2.447 / 2.415 | 10 / 10 | 2.369 / 2.384 |
| Native | 2.158–2.386 | 2.252 / 2.474 | 10 / 10 | 2.992 / 2.984 |

三个场景、两种调用方式、四端共 24 项，本库领先 22 项。直接查询环境配置时，MoonJSON 在 JS 上领先，线性 Wasm 未分出稳定领先。两项同版波动警告均来自 JS 商品查询，四项直接支付查询均无此警告。

与旧版相比，线性 Wasm 的预编译支付查询有退步。两轮对两份旧版的四个配对中位比为 0.913–0.962，分别有 8 组和 9 组同时慢于两份旧版。未触发[预设的 10% 回退门槛](../experiments.md)，但值得继续排查。同期对 MoonJSON 的预编译比值见上表。

## 为什么这类查询可以少做工作

- [词法器](../lexer.mbt)仍扫描完整输入。[解析器](../parser.mbt)仅在 `query_values` 省略注册表且查询较短时尝试构建[紧凑语法树](../field_filter.mbt)。它表示一条可选的点成员链、一个单层过滤器和一条可选的输出成员链。过滤器支持直接成员存在性、六种标量比较、`match` 和 `search`。多个条件只能用 `&&` 连接。比较左侧必须是相对单成员查询，右侧必须是 JSON 标量字面量。正则函数的两个参数须分别是单成员相对查询和字符串字面量。
- 每个节点在解析期确认类型和参数形状。只在消费完整输入后才访问文档。遇到其他语法，从原来的词元序列起点交给通用解析器。词元计数含 EOF，达到 64 个或没有 `?` 时不进行这次尝试。查询语言本身没有 64 个词元的限制。
- 复用原有的子节点遍历、单值路径、比较和[有界正则缓存](regex-cache.md)。缺失值与 JSON `null` 不同。`@.flag` 在字段存在且为 `null` 时成立，`@.flag != null` 在没有该字段时成立。显式传入任何函数表时保持通用路径，包括替换或删除标准函数。没有跨调用保留查询、文档或结果。
- [新增测试](../field_filter_wbtest.mbt)逐项与公开的 `parse` 和 `eval_values` 对照，涵盖 442 次单字符替换或删除对照（去重并排除原文后有 424 条不同查询）、对象顺序、错误对象、词元边界、正则回退及自定义函数。[CTS 生成器](../tools/make_cts_tests.py)在原 753 项内同时核验直接查询，483 个合法用例与普通查询逐值核对，270 个非法用例比较完整错误对象。

## 更换输入与不占优的场景

从[固定版 Kubernetes OpenAPI](https://github.com/kubernetes/kubernetes/blob/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json)按文件顺序取 1,062 个操作，保留 `operationId`、HTTP 方法和存在时的 `x-kubernetes-action`，最后一项映射为 `action`。数组置于 `api.operations`。此前实验也使用过同版 OpenAPI。这组三种工作负载不参与上面的三场景统计。

| 查询 | 核对值 | 每进程调用次数 |
|---|---:|---:|
| `$.api.operations[?match(@.operationId,'read.*') && @.action].operationId` | 124 个 ID | 100 |
| `$.api.operations[?@.method == 'put' \|\| @.method == 'patch'].operationId` | 257 个 ID | 100 |
| `$.api.operations[0].operationId` | 第一个 ID | 7,500 |

第一条对两份旧版的配对中位比范围为 JS 1.943–2.850、Wasm 4.000–4.757、Wasm-GC 1.311–1.570、Native 4.109–4.642，每轮至少同时赢 8/10 组。逻辑或与索引两条均回到通用路径。单独取第一个 ID 时，MoonJSON 在 JS、Wasm 和 Native 上领先，Wasm-GC 未分出稳定领先。合计 12 项中本库领先 8 项、对照库领先 3 项，另 1 项未分出。四端逻辑或查询中，JS、Wasm 和 Native 出现同版波动警告。不能把过滤收益套用到任意 JSONPath。

## 分配、产物与原始数据

Native 上另用 GNU 链接器包装计时段内对 `mi_malloc` 的外部请求。独立重新链接，每项重复三次，三次计数相同。直接支付每批从 404 次、12,426 字节降到 176 次、5,658 字节。预编译仍是 71 次、2,388 字节。未经过该链接符号的分配无法统计。峰值常驻内存和其他运行时的分配不能由此推断。

直接与预编译分别构建普通和正则两种最小程序，各四端。直接调用程序体积最大增幅为线性 Wasm 的 1.8842%，即 163,994 → 167,084 字节。预编译程序的 8 个产物均未增长。按旧版的绝对体积和相对体积同时约束，所有程序增量均低于 16 KiB 和 2%。原始数据包含完整输出的检查值和产物摘要。

完整复跑和下列额外检查都要求新输出目录。先将证据压缩包解压到仓库外的 `../evidence`，计数复用上面构建的两份 Native 程序。`probe` 中的计数依赖 GNU 工具链和同一 SDK 的链接布局。

```sh
(cd ../evidence && sha256sum -c SHA256SUMS)
python3 ../evidence/probe/probe-fields.py --out ../fields-run
python3 tools/report_scenarios.py --run ../fields-run
python3 ../evidence/probe/allocation.py ../field-memory ../payment-replay/native/stable ../payment-replay/native/candidate
git worktree add --detach ../before-fields 930de15
python3 ../evidence/probe/size-direct.py ../before-fields . ../size-direct
python3 ../evidence/probe/size-compact.py ../before-fields . ../size-prepared
```
