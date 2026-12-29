# 支付日志查询的准备成本与复用收益

一条规则要查多份日志时，调用一次 `prepare_values` 并多次使用返回的查询对象。本地四端测试中，预编译支付查询每批快于 MoonJSON 0.8.0 的组数为 **80/80**，相对旧版 `3cbf8d6` 的四端配对中位比范围是 **1.682–3.680×**。单次调用优先用 `query_values`。若每份文档都编译一次再执行，支付样本只有 Wasm-GC 满足领先门槛。

这是 Git 源码的本地实验。已发布的 Mooncakes 0.3.3 不含这次改动。发行版的正确性另见[逐项对照](release-comparison.md)。以下时间不包括读取日志、解析 JSON、生成规范化路径或写终端的成本。

## 先核对

```sh
python3 tools/report_scenarios.py --prepared-study
python3 tools/report_scenarios.py --prepared-study --check-source 2972e2f
```

第一条只需 Python 3.10+，校验[证据归档](prepared-field-evidence.zip)并复算 52 项。第二条需要完整的 Git 历史，将 [3cbf8d6](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/3cbf8d64821df61b8bf4e288e66f5112ed756318) 和本次提交的构建输入逐一对照 `library.json` 中的文件名和 SHA-256。主分支提交 [2972e2f](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/2972e2ff32e170f2e027de1c852054966f4f59cf) 对应本次测量的库源码，之后 CLI 构建输入有变化。表内的 `346ce6a` 和 `63d841b` 是本地构建快照标识，使用相同的库源码。

## 同一条支付查询，三种调用方法

[样本](../examples/payment-traces.jsonl)是三份带有 `spans` 的文档。查询 `$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]` 按输入顺序分别命中 1、0、2 项。

| 测试 | 本库 | MoonJSON 0.8.0 | 每进程批次 |
|---|---|---|---:|
| `direct-payments` | 每份文档 `query_values(path, doc)` | 每份文档 `select(doc, path[:])` | 2,500 |
| `prepared-payments` | 先 `prepare_values`，计时内 `eval_values` | 先 `compile`，计时内 `select` | 25,000 |
| `first-payments` | 每份文档重新 `prepare_values` 再 `eval_values` | 每份文档重新 `compile` 再 `select` | 2,500 |

`first-` 在已预热的进程里计入准备和一次执行的成本。两边都不跨文档复用查询。这组记录复用了 `direct-` 的输入、名称和批量，使用独立适配器。报告会核验脚本摘要并标为 `first-`，避免和直接 API 混淆。

| 后端 | 直接支付耗时比 | 胜组数 | 复用支付耗时比 | 胜组数 |
|---|---:|---:|---:|---:|
| JS | 2.091 / 2.134 | 10 / 10 | 4.646 / 4.806 | 10 / 10 |
| Wasm | 2.053 / 1.937 | 10 / 10 | 7.074 / 7.541 | 10 / 10 |
| Wasm-GC | 2.527 / 2.492 | 10 / 10 | 3.991 / 4.126 | 10 / 10 |
| Native | 2.348 / 2.124 | 10 / 10 | 10.250 / 10.699 | 10 / 10 |

每格为两轮结果。耗时比取每组 MoonJSON 耗时除以本库耗时，再对每轮十组取中位数。每个方向独立计算，仅在两轮都至少 1.05× 且每轮至少严格胜出 8/10 组时判定领先。

### 重复使用预编译结果

| 后端 | 本库 μs | MoonJSON μs | 两份旧版 / 本库 | 同时快于两份旧版 | 本库 RSS 中位数 KiB |
|---|---:|---:|---:|---:|---:|
| JS | 3.664 / 3.563 | 16.854 / 17.232 | 1.798–1.976 | 10 / 10 | 66568 / 66660 |
| Wasm | 4.080 / 3.313 | 29.618 / 25.074 | 2.707–2.850 | 10 / 10 | 31976 / 31976 |
| Wasm-GC | 1.970 / 1.903 | 7.850 / 8.110 | 1.682–1.763 | 10 / 10 | 31976 / 31976 |
| Native | 0.691 / 0.644 | 6.796 / 7.063 | 3.151–3.680 | 10 / 10 | 31976 / 31976 |

每批三份文档的耗时中位数以微秒计。表中 RSS 取 Linux wait4 报告的峰值，含启动和进程包装开销。三个后端的中位数相同，无法据此分辨小幅内存差异。两份旧版是同一份二进制分别运行，表中范围取两份对照、两轮共四个配对中位比。所有旧版比较直接使用独立进程的分组数据，不用两列耗时中位数相除。

### 每份文档重新准备后只执行一次

| 后端 | 支付耗时比 | 胜组数 | 配置耗时比 | 胜组数 |
|---|---:|---:|---:|---:|
| JS | 1.053 / 1.052 | 7 / 8 | 1.210 / 1.280 | 9 / 9 |
| Wasm | 1.032 / 1.034 | 7 / 8 | 1.507 / 1.543 | 10 / 10 |
| Wasm-GC | 1.098 / 1.151 | 9 / 10 | 1.504 / 1.342 | 10 / 10 |
| Native | 1.071 / 1.121 | 7 / 9 | 2.051 / 2.174 | 10 / 10 |

本库在 12 项里领先 8 项，赢得 218/240 组。4 项未决，分别是 JS 商品查询，以及 JS、Wasm、Native 的支付查询。三场景中没有一项两轮都比两份旧版慢 20% 以上且每轮至少 8 组同时更慢。

## 三场景与独立工作负载

[商品](../examples/catalog.json)取两个同名商品，[配置](../examples/environments.json)取两个明确关闭 TLS 的 endpoint。连同支付日志、直接查询与预编译复用的 24 项均达到领先门槛，本库合计赢得 479/480 组。唯一慢于对手的一组出现在 Native 直接商品查询。

| 后端 | 直接商品耗时比 | 胜组数 | 直接配置耗时比 | 胜组数 |
|---|---:|---:|---:|---:|
| JS | 1.570 / 1.753 | 10 / 10 | 1.759 / 1.764 | 10 / 10 |
| Wasm | 2.279 / 2.084 | 10 / 10 | 1.881 / 1.811 | 10 / 10 |
| Wasm-GC | 2.958 / 3.099 | 10 / 10 | 1.708 / 1.839 | 10 / 10 |
| Native | 2.771 / 2.930 | 9 / 10 | 3.505 / 3.314 | 10 / 10 |

| 后端 | 复用商品耗时比 | 胜组数 | 复用配置耗时比 | 胜组数 |
|---|---:|---:|---:|---:|
| JS | 2.541 / 2.484 | 10 / 10 | 2.590 / 2.601 | 10 / 10 |
| Wasm | 6.489 / 6.437 | 10 / 10 | 4.594 / 4.432 | 10 / 10 |
| Wasm-GC | 3.258 / 3.002 | 10 / 10 | 2.622 / 3.003 | 10 / 10 |
| Native | 9.831 / 10.104 | 10 / 10 | 6.559 / 5.922 | 10 / 10 |

独立投影从[固定的 Kubernetes OpenAPI 输入](../tools/bench_inputs.py)提取 1,062 个操作。对每条查询先编译，计时内反复执行。同样的四种查询在[上一轮直接调用](descendant-filter.md)只赢 12/16 项，单索引读取在 JS、Wasm 落后。本表仅衡量复用，不能推断该直接调用差距已解决。四端复用均达到领先门槛，共 320/320 组快于 MoonJSON。

| 后端 | 递归耗时比 | 胜组数 | 前缀正则耗时比 | 胜组数 |
|---|---:|---:|---:|---:|
| JS | 3.273 / 2.464 | 10 / 10 | 7.664 / 8.654 | 10 / 10 |
| Wasm | 7.891 / 7.098 | 10 / 10 | 14.204 / 13.814 | 10 / 10 |
| Wasm-GC | 2.643 / 2.957 | 10 / 10 | 5.193 / 5.377 | 10 / 10 |
| Native | 6.362 / 6.518 | 10 / 10 | 15.356 / 14.817 | 10 / 10 |

| 后端 | 逻辑或耗时比 | 胜组数 | 索引耗时比 | 胜组数 |
|---|---:|---:|---:|---:|
| JS | 1.886 / 2.130 | 10 / 10 | 3.821 / 3.398 | 10 / 10 |
| Wasm | 3.433 / 3.371 | 10 / 10 | 6.515 / 6.647 | 10 / 10 |
| Wasm-GC | 2.069 / 2.333 | 10 / 10 | 4.604 / 4.582 | 10 / 10 |
| Native | 3.152 / 3.359 | 10 / 10 | 7.081 / 7.490 | 10 / 10 |

- `walk` 取 128 个 PATCH 操作 ID，`read` 取 124 个名称以 `read` 开头且含 `action` 的操作，`either` 返回 257 个 PUT 或 PATCH 操作 ID。每进程分别执行 100 次。`index` 取第一个 ID，每进程 7,500 次。
- 相对双旧版，递归四端、前缀正则三端每轮均至少快 1.10× 且同时胜出至少 8/10 组。Wasm-GC 前缀正则只有 7/10、7/10。逻辑或与单索引没有使用新的过滤计划。

## 波动和代价

同一旧版两次运行的配对中位比有一轮超出 0.90–1.10 即标记，保留原始数据。主表 4 项（JS direct-payments、Wasm-GC prepared-catalog, direct-catalog、Native direct-catalog），独立 OpenAPI 7 项（JS walk, read, index、Wasm-GC walk, read, index、Native index），每次重新准备 0 项。

主表和独立 OpenAPI 对照中，满足以下任一条件就列出该轮。

1. 两份旧版与本库的配对中位比都低于 0.95。
2. 本库同时慢于两份旧版至少 7 组。
3. 至少 6 组的 RSS 超限，即比同组两份旧版中较大的峰值高出 10% 以上。

这两张表的淘汰条件为任一轮两个中位比都低于 1/1.10 且同时慢至少 8/10 组，或 RSS 超限至少 8/10 组。每份文档重新准备另行判断，须两轮的两个中位比都低于 1/1.20 且每轮至少 8/10 组同时更慢才淘汰。

- OpenAPI Wasm `index` 第 1 轮，两个旧版与本库的配对比为 0.921 / 0.778，本库同时慢于两者 5/10 组，没有组的 RSS 超出旧版较大值 10% 以上。
- OpenAPI Native `either` 第 1 轮，两个旧版与本库的配对比为 0.952 / 0.904，本库同时慢于两者 7/10 组，没有组的 RSS 超出旧版较大值 10% 以上。

- Native 外部分配单独重链接计数，三次结果一致。预编译支付每批从 71 次 `mi_malloc`、2,388 请求字节降到 14 次、384 字节。直接查询仍是 176 次、5,682 字节。计数不覆盖整个进程的所有内存开销。
- 直接调用的两种最小程序在 JS、Wasm、Wasm-GC 分别减少 11、8、3 字节。Native 增加 4,184 字节（0.52%）。单独链接预编译接口时会引入紧凑过滤计划，各端增加 1.65%–2.52%，最多 18,230 字节。双接口驱动的变化为 JS +935 字节（+0.11%）、Wasm +112 字节（+0.06%）、Wasm-GC +179 字节（+0.09%）、Native +168 字节（+0.02%）。
- 实验仅使用一个 SDK 版本和一台主机。不同编译器、机器、调用顺序与数据分布都可能改变结果。旧版和竞品分别与同组候选比较，性能数据与赛事评审分数无关。

## 计划与正确性

在本次测量的 `2972e2f` 中，`prepare_values` 先按通用语法构造并检查完整查询。后续版本的[单次准备实验](prepare-once.md)单独报告。省略注册表、词元总数小于 64 且整条查询能表示为[字段过滤计划](../field_filter.mbt)时，保留查询和紧凑计划。条件为当前项的单个字段是否存在、与常量比较或调用带常量模式的 `match`、`search`，可按顺序用 `&&` 组合。允许名称输入、输出和过滤前的一个递归成员段。每次都从当前文档取值，无跨文档结果缓存。

准备这类字段过滤时，显式提供注册表会使用通用求值器。单次运行时覆盖也会使用通用查询，保留回调及其副作用。默认计划的正则缓存由实例独占。[白盒测试](../prepared_values_wbtest.mbt)用不同文档分别触发第一次访问、第二次录入和后续复用，检查编译对象的身份、注册表变更、回调重入和 63/64 词元边界。固定 [753 项 CTS](../tools/make_cts_tests.py) 和 [36,000 条独立生成的输入](../field_filter_stress_wbtest.mbt)同时校验直接与预编译调用。错误比较涵盖类别、位置和消息。

## 重新计时

本次使用 Linux x86-64 上的 MoonBit `0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`、Node `26.12.1`，固定逻辑 CPU 2。每个进程先核对有序结果、预热 10 批，再计时循环内的调用。循环结束后检查命中总数与最终完整输出。[计时驱动](../tools/bench_scenarios.mbt.in)和[进程顺序](../tools/bench_filters.py)固定。每项 2 轮 × 10 组 × 4 进程，分别执行本库、MoonJSON 和两次同版对照。

请在 Linux 或 WSL2 上使用完整克隆，以下步骤在 `2972e2f` 的独立工作区运行。准备以上工具、Python 3.10+、Native 编译器和 GNU 链接工具。输出目录必须是新目录。若机器限制 CPU 亲和性，默认使用首个可用逻辑 CPU。已有校验过的包缓存时可在前三个计时命令加 `--offline`，独立投影还需 `--data` 指向含 `swagger.json` 的目录。

```sh
python3 -m zipfile -e docs/prepared-field-evidence.zip ../prepared-evidence
(cd ../prepared-evidence && sha256sum -c SHA256SUMS)
python3 tools/bench_scenarios.py --git-control 3cbf8d6 --target all --out ../prepared-run
python3 tools/report_scenarios.py --run ../prepared-run
python3 ../prepared-evidence/probe/probe-prepared.py --out ../prepared-openapi
python3 tools/report_scenarios.py --run ../prepared-openapi
python3 ../prepared-evidence/probe/first-prepared.py --out ../prepared-first
python3 tools/report_scenarios.py --run ../prepared-first
python3 ../prepared-evidence/probe/allocation.py ../prepared-alloc ../prepared-run/native/stable ../prepared-run/native/candidate
git worktree add --detach ../before-prepared 3cbf8d6
python3 ../prepared-evidence/probe/size-direct-walk.py ../before-prepared . ../size-direct
python3 ../prepared-evidence/probe/size-prepared.py ../before-prepared . ../size-prepared
```

正式三表分别保留 1,920、1,280、960 份进程观测。`screen/J/` 另存预编译初筛的 960 份观测，固定旧版和竞品的已构建产物，其余三表均重新构建。分配表来自单独重链接的初筛对象文件。归档不含竞品源码、第三方数据或可执行文件。
