# 递归过滤与支付日志的四端对照

支付日志和配置审计的逐份查询都在四端达到领先门槛。这两项分别有 79/80 和 80/80 组快于 MoonJSON 0.8.0。商品、支付、配置各测直接调用和预编译调用，在四个后端共 24 项。每项两轮各 10 组，本库在 479/480 组用时更短。只适用于这里的版本、输入和计时方式。另测 Kubernetes OpenAPI，有两项落后、两项未决。本次改动尚未进入 Mooncakes 0.3.3。

## 核对原始记录

```sh
python3 tools/report_scenarios.py --walk-study
python3 tools/report_scenarios.py --walk-study --check-source HEAD
```

第一条用 Python 3.10+ 从[随附的原始记录](descendant-filter-evidence.zip)离线复算。Windows 可使用 `python -X utf8`。第二条需要完整 Git 历史，将 [f1441bb](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/f1441bbddf1c251d9a3b8523388f9f9a1f61f2e9) 和指定提交的 MoonBit 构建输入逐文件核对名称和 SHA-256。读取 Git 保存的原始字节，避免 Windows 自动转换换行符产生误报。HEAD 指已提交内容。后续库代码变化后，请将 HEAD 换成本次改动对应的提交。归档中的 `8b31dac` 和 `142aaa2` 是本地构建标识，二者使用了同一份库源码，清单见 `library.json`。

## 复现这两条查询

在[配置样本](../examples/environments.json)上，`$..endpoints[?@.tls == false]` 选出两个明确写着 `"tls": false` 的节点。缺失、`null` 和字符串 `"false"` 都不命中。要定位配置文件的原始字段请使用 [CLI 节点模式](worked-examples.md)。这里测量返回值，不包括文件读取、JSON 解析和路径构造。

[支付样本](../examples/payment-traces.jsonl)每批三份文档，`$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]` 分别命中 1、0、2 个 span。

| 后端 | 支付耗时比 | 支付胜组 | 配置耗时比 | 配置胜组 |
|---|---:|---:|---:|---:|
| JS | 2.140 / 2.137 | 10 / 10 | 1.764 / 1.947 | 10 / 10 |
| Wasm | 1.937 / 1.994 | 10 / 10 | 1.830 / 1.923 | 10 / 10 |
| Wasm-GC | 2.513 / 2.584 | 10 / 10 | 1.830 / 1.894 | 10 / 10 |
| Native | 2.219 / 2.222 | 9 / 10 | 3.053 / 4.470 | 10 / 10 |

比值为同组 MoonJSON 0.8.0 耗时除以本库 Git 源码耗时，越大表示本库越快。每轮分别取十组配对比的中位数，每个方向均须两轮各至少 1.05× 且严格快于对手的组数各至少 8/10 才算领先。直接模式每次调用 `query_values(path, doc)` 或 `select(doc, path[:])`，每进程重复 2,500 批。预编译模式事先调用一次 `prepare_values` 或 `compile`，每进程重复 25,000 批。[同一个驱动](../tools/bench_scenarios.mbt.in)在预热前和计时后核对完整有序输出，循环内累计命中总数。预热 10 批，单核串行，按[固定顺序](../tools/bench_filters.py)交替启动各程序。

下面单列配置查询。两份旧版对照分别启动相同的 f1441bb 二进制，旧版范围含两轮、两份对照的四个中位数。

| 后端 | 旧版 / 本版 | 同时赢两份旧版的组数 | MoonJSON / 本版 | 赢 MoonJSON 的组数 |
|---|---:|---:|---:|---:|
| JS | 1.857–2.362 | 10 / 10 | 1.764 / 1.947 | 10 / 10 |
| Wasm | 1.568–1.922 | 10 / 10 | 1.830 / 1.923 | 10 / 10 |
| Wasm-GC | 1.648–1.791 | 10 / 10 | 1.830 / 1.894 | 10 / 10 |
| Native | 2.483–3.334 | 10 / 10 | 3.053 / 4.470 | 10 / 10 |

## 保留波动和回退

- 两个相同旧版的比值在任一轮偏离 1 超过 10% 就标记 `!`。24 项里有 5 项出现警告，涉及JS `prepared-catalog`、JS `direct-catalog`、Wasm-GC `prepared-payments`、Wasm-GC `direct-endpoints`、Native `direct-endpoints`。全部轮次均保留，尤其应谨慎解读 Native 配置查询的倍数。
- 与 f1441bb 相比，Native 直接支付第一轮为 0.873–0.899，7 组同时变慢。第二轮为 0.995–1.041。两轮对 MoonJSON 仍达标。相对于旧版，不能声称支付又有提速。
- Wasm-GC 预编译商品第一轮约为 0.890，7 组同时变慢。第二轮为 1.114–1.193，方向相反。两轮均快于 MoonJSON。

## 为什么可以边遍历边过滤

[紧凑语法树](field-filter.md)现在允许在过滤器前有一个 `..name`。先读完整个查询，确认没有外部回调，才在访问各父节点时筛选该成员的子项。父节点先于后代，同一对象经两条路径出现时保留两组命中。前 16 层直接遍历对象和数组，之后将余下子树（含交接节点本身）交给[迭代游标](../eval_value_stream.mbt)。未识别的语法和显式注册表仍由通用解析器处理。

[边界测试](../field_filter_wbtest.mbt)覆盖 12,000 层嵌套、交接时的兄弟顺序、Unicode 成员、别名和函数覆盖。另有[固定种子的差分测试](../field_filter_stress_wbtest.mbt)，36,000 条不同查询包括 12,000 条非递归原文、12,000 条每次替换原文中一个 UTF-16 码元的变体和 12,000 条递归查询。逐项比较通用求值与默认直接调用的值序列或完整错误对象。各端使用同一组，按一个回归测试计，不增加上游 CTS 分母。

## 更换数据和字段

按 [Kubernetes OpenAPI 固定版本](https://github.com/kubernetes/kubernetes/blob/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json)原有路径顺序，将 1,062 条操作依路径分组放在 `api.paths` 数组下，每组包含 `ops` 数组。`$.api..ops[?@.method == 'patch'].operationId` 需返回 128 个有序 ID。每进程运行 100 次。

| 后端 | 旧版 / 本版 | 同时赢两份旧版的组数 | MoonJSON / 本版 | 赢 MoonJSON 的组数 |
|---|---:|---:|---:|---:|
| JS | 1.556–1.988 | 10 / 10 | 2.305 / 2.640 | 10 / 10 |
| Wasm | 2.870–3.025 | 10 / 10 | 7.090 / 7.115 | 10 / 10 |
| Wasm-GC | 1.596–1.822 | 10 / 9 | 3.057 / 2.803 | 10 / 10 |
| Native | 3.217–3.457 | 10 / 10 | 6.816 / 6.939 | 10 / 10 |

另三条沿用[原有对照](field-filter.md)的投影和查询，前缀正则与逻辑或各 100 次，单索引 7,500 次。独立 16 项中本库领先 12 项，MoonJSON 领先 2 项，未分出稳定领先 2 项。JS 与线性 Wasm 单索引落后，Wasm-GC 与 Native 单索引未决。7 项出现同版警告，涉及JS `walk`、JS `read`、JS `either`、Wasm-GC `either`、Wasm-GC `index`、Native `either`、Native `index`。

逻辑或仍走通用解析。JS 的两轮对双旧版比值为 0.869–0.897，分别有 4、6 组同时变慢。线性 Wasm 第一轮为 0.878–0.892，7 组同时变慢。都没有触发[回退门槛](../experiments.md)，仍需复查。

## 资源与重新计时

Native 另行重链接，三个独立进程的计数一致。每份配置的外部 `mi_malloc` 请求从 176 次、4,524 字节降到 45 次、1,328 字节。三份支付仍为 176 次，请求字节从 5,658 变为 5,682。商品仍为 59 次，字节从 1,964 变为 1,972。外部分配请求不代表存活对象或峰值内存。两种调用方式的 16 份最小消费者和四份正式驱动的最大增量按比例为 0.6218%，按字节为 4,414。两项最大值来自不同产物。

2026-12-28，Intel Core Ultra 7 155H，Linux x86-64（WSL2），逻辑 CPU 2，MoonBit 0.1.20261218、moonc v1.0.0-rc3+59b6157b9、Node 26.12.1。三场景有 1,920 个进程，进程墙钟合计 267.37 秒，CPU 合计 263.49 秒。单进程峰值 RSS 范围 34,664–76,176 KiB。独立对照有 1,280 个进程，进程墙钟合计 195.15 秒，CPU 合计 192.38 秒。单进程峰值 RSS 范围 48,024–89,540 KiB。这些进程统计包括运行时与启动，和查询循环耗时分开记录。

在 Linux 或 WSL2 中使用完整克隆、MoonBit、Python、Node、Native 编译器及 GNU 链接工具。选用新输出目录。计时所需的公开包可在线获取，已有校验过的缓存可加 `--offline`，OpenAPI 离线模式需另加 `--data` 指向含 `swagger.json` 的目录。复跑前请检出要测试的 Git 版本。

```sh
python3 tools/bench_scenarios.py --git-control f1441bb --target all --out ../walk-run
python3 tools/report_scenarios.py --run ../walk-run
python3 -m zipfile -e docs/descendant-filter-evidence.zip ../walk-evidence
(cd ../walk-evidence && sha256sum -c SHA256SUMS)
python3 ../walk-evidence/probe/probe-walk.py --out ../openapi-walk
python3 tools/report_scenarios.py --run ../openapi-walk
python3 ../walk-evidence/probe/allocation.py ../walk-memory ../walk-run/native/stable ../walk-run/native/candidate
git worktree add --detach ../before-walk f1441bb
python3 ../walk-evidence/probe/size-direct-walk.py ../before-walk . ../walk-direct
python3 ../walk-evidence/probe/size-compact-walk.py ../before-walk . ../walk-prepared
```

`screen/` 单列初筛记录，包含淘汰的两条路线。分配计数复用初筛对象文件，正式 24 项计时从头重建。归档不含竞品源代码或可执行文件。结果不代表其他机器、冷启动、浏览器或 CLI 全流程。
