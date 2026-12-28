# 同一条查询，编译一次和逐次传字符串相差多少？

在三个[完整示例](worked-examples.md)上，Git 版本 [86ce61f](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/86ce61f92bd7022bbe99781b586b6c78f1d06eae) 与 [MoonJSON 0.8.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path) 的**输出值、重复项和顺序一致**。每次处理一批预先解析好的文档，支付场景的一批含三份文档。两种调用方式的结果差别很大。

| 调用方式 | Git 达标 | MoonJSON 达标 | 未分出稳定领先 |
|---|---:|---:|---:|
| 编译一次，在同一批文档上多次求值 | 12 | 0 | 0 |
| 每份文档都传入查询字符串 | 4 | 4 | 4 |

明显的短板在第二行。**逐次传字符串时，支付场景四个后端均落后**。下表列出该场景第一轮每批的中位耗时，单位为微秒。每个数字来自 10 个独立进程，值越小越好。0.3.3 取第一份发布包对照进程。

| 后端 | 编译一次 · 0.3.3 | Git | MoonJSON | 逐次传入 · 0.3.3 | Git | MoonJSON |
|---|---:|---:|---:|---:|---:|---:|
| JS | 9.82 | 9.23 | 14.98 | 134.29 | 124.98 | 74.25 |
| Wasm | 14.75 | 14.40 | 28.30 | 162.16 | 158.16 | 88.42 |
| Wasm-GC | 6.16 | 6.20 | 10.10 | 69.42 | 71.48 | 43.21 |
| Native | 5.70 | 5.91 | 11.33 | 25.31 | 26.41 | 14.53 |

重复查询同一结构的日志时，可在循环外调用 `prepare_values(path)`，在循环内对每份文档调用 `eval_values(doc)`。这样会复用已解析的查询和该实例的注册表。逐次调用 `query_values(path, doc)` 会重新解析查询，默认还会建立新注册表，无法跨调用共用其正则缓存。两种方式都要检查 JSON 结果。小输入的结果不能推断长文档吞吐量，也不能分解各步骤的独立开销。

## 复核与复跑

只重算[原始数据](scenario-timings.zip)用 Python 3.10+ 即可。压缩包包含四端原始记录、环境和构建摘要、夹具、入口程序、适配器及 `SHA256SUMS`。复核过程不会执行包内代码。它校验压缩包摘要、输入、进程顺序、记录数、计数和数值，再从每条计时重算两轮汇总。

```sh
python3 tools/report_scenarios.py
```

实际计时使用包含上述 Git 版本的完整克隆、Linux 或 WSL2、MoonBit SDK、Node.js、Native 编译环境、Python 3.10+、GNU `timeout` 与 `taskset`。在仓库根目录执行，输出到仓库外的新目录。

```sh
python3 tools/bench_scenarios.py --target all --out ../scenario-run
python3 tools/report_scenarios.py --run ../scenario-run
```

- 默认只跑 JS。需要指定逻辑核可加 `--cpu 2`。已有完整且哈希匹配的 Mooncakes 索引和缓存时可加 `--offline`。代替固定的 Git 版本测试当前已提交源码可加 `--head`。不要将不同版本的结果混用。
- 生成的夹具固定了五份文档、查询、顺序、预期与循环次数。新脚本在构建和复核前额外检查夹具摘要。即使只在商品列表增加一项不会命中的记录，也会终止。归档中 `source/tools/` 保留测量时的六个工具文件，与 `environment.json` 中的摘要对应。测量后加入摘要检查的 `bench_scenarios.py` 与归档不同。
- 运行端在独立目录里编译三个 Release 程序。两个进程使用完全相同的 [0.3.3](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3) 产物作 A/A 对照，另两个分别运行 Git 版本和 MoonJSON。Git 版本经 `git archive` 读取，两个发布包及所需依赖按[固定版本和 SHA-256](../tools/bench_support.py)验证。运行时不修改项目依赖。
- 2026-12-28，Intel Core Ultra 7 155H，WSL2 Linux x86-64，逻辑 CPU 2，`moon 0.1.20261218`，`moonc v1.0.0-rc3+59b6157b9`，Node 26.12.1。串行运行，结果只适用于这次环境与输入。JS 计时可能包含 JIT 升级。

## 口径和完整记录

1. [夹具](../tools/bench_scenarios.py)复用三条查询和独立预期。`catalog` 的两个值相同，`payments` 三份文档依次返回 1、0、2 个值，`endpoints` 返回两个对象。与[发行包对照](release-comparison.md)不同，计时只做完整值查询。没有把位置计算、读取 JSONL、JSON 解码、CLI 启动或输出序列化算入循环。
2. `prepared` 在计时前分别执行 `prepare_values` 和 `compile`，计时循环调用 `eval_values` 和 `select`，共 25,000 批。`direct` 为每份文档调用 `query_values` 或包级 `select`，计 2,500 批。[计时程序](../tools/bench_scenarios.mbt.in)先核对每份输入的有序值，预热 10 批。循环内保留结果并累计个数，最后核对末批的各份值和总数。
3. 每种组合两轮，每轮 10 组。组内交替改变四个进程的次序。`raw.jsonl` 的每行包含一组，各进程依次记录批次数、累计匹配数、微秒/批、进程墙钟秒、进程 CPU 秒和 Linux `wait4` 报告的峰值 RSS（KiB）。RSS 含启动和运行环境，可能受父进程基线影响，不能换算成库的分配次数。
4. 下表斜线左、右分别是第一和第二轮。每轮先算同组的 MoonJSON 耗时除以 Git 耗时，再取中位数。数值大于 1 对 Git 有利。胜组数为 Git 耗时严格更小的组数，满数为 10。一方两轮分别达到配对比值 ≥ 1.05 且至少胜 8 组才记为领先。反方向独立计算每组倒数的中位数。`—` 表示双方均未达标。
5. A/A 为同一产物的两份进程记录之比的中位数。任一轮偏离 1 超过 10% 即标 `!`。全部 24 项都列出，其中 6 项有此标记。排除这 6 项后，Git 达标 12 项，MoonJSON 达标 4 项，另 2 项未分出稳定领先。达标是描述这组观测的预设门槛，不能替代统计显著性或比赛成绩。

| 后端 | 调用与场景 | MoonJSON / Git | Git 胜组数 | A/A | 领先方 |
|---|---|---|---|---|---|
| js | prepared-catalog | 1.598 / 1.496 | 10 / 10 | 1.027 / 0.908 | Git |
| js | prepared-payments | 1.700 / 1.688 | 10 / 9 | 0.990 / 0.965 | Git |
| js | prepared-endpoints | 1.318 / 1.490 | 9 / 10 | 0.987 / 1.093 | Git |
| js | direct-catalog | 0.995 / 1.016 | 5 / 6 | 0.992 / 0.828 ! | — |
| js | direct-payments | 0.598 / 0.548 | 0 / 0 | 1.015 / 1.014 | MoonJSON |
| js | direct-endpoints | 0.943 / 0.893 | 4 / 3 | 0.957 / 1.105 ! | — |
| wasm | prepared-catalog | 2.914 / 2.673 | 10 / 10 | 0.954 / 0.919 | Git |
| wasm | prepared-payments | 1.921 / 1.760 | 10 / 10 | 1.155 / 0.970 ! | Git |
| wasm | prepared-endpoints | 1.570 / 1.474 | 10 / 10 | 1.009 / 0.932 | Git |
| wasm | direct-catalog | 1.226 / 1.208 | 9 / 10 | 1.081 / 1.101 ! | Git |
| wasm | direct-payments | 0.564 / 0.534 | 0 / 0 | 0.989 / 0.987 | MoonJSON |
| wasm | direct-endpoints | 1.011 / 1.003 | 5 / 5 | 1.002 / 1.045 | — |
| wasm-gc | prepared-catalog | 2.078 / 2.018 | 10 / 10 | 0.990 / 0.889 ! | Git |
| wasm-gc | prepared-payments | 1.648 / 1.619 | 10 / 10 | 1.001 / 0.993 | Git |
| wasm-gc | prepared-endpoints | 1.634 / 1.557 | 10 / 10 | 0.950 / 1.020 | Git |
| wasm-gc | direct-catalog | 1.484 / 1.784 | 9 / 10 | 1.036 / 0.867 ! | Git |
| wasm-gc | direct-payments | 0.628 / 0.632 | 0 / 0 | 1.001 / 1.013 | MoonJSON |
| wasm-gc | direct-endpoints | 1.030 / 1.195 | 7 / 9 | 0.948 / 0.995 | — |
| native | prepared-catalog | 3.635 / 2.852 | 10 / 10 | 0.990 / 1.012 | Git |
| native | prepared-payments | 1.876 / 1.960 | 10 / 10 | 0.941 / 0.971 | Git |
| native | prepared-endpoints | 1.799 / 1.823 | 10 / 10 | 0.982 / 0.945 | Git |
| native | direct-catalog | 1.187 / 1.302 | 9 / 10 | 0.968 / 1.010 | Git |
| native | direct-payments | 0.519 / 0.543 | 0 / 0 | 0.968 / 1.032 | MoonJSON |
| native | direct-endpoints | 1.124 / 1.165 | 8 / 10 | 1.079 / 0.982 | Git |
