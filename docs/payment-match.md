# 支付查询中的短正则

`$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]` 同时考察了逻辑短路和整串匹配。在三份[支付记录](../examples/payment-traces.jsonl)上分别返回 1、0、2 个 span。第二份中的 `repay-api` 不应命中。

本轮只改变默认 `match` 闭包处理短模式的方式。与[上一轮](scenario-timings.md)相同，每份文档调用一次 `query_values`，使用默认参数。**在逐份传入查询字符串时，旧版耗时为新版的 1.63–2.00 倍。与 MoonJSON 相比，四端都未达到两轮稳定领先。** 预编译模式在四端均达标。下面的数据只描述这一版实现。[下一轮](field-filter.md)保留了相同输入，单独测试紧凑过滤语法树。

## 实现与边界

- 在[默认闭包](../functions.mbt)真正收到两个字符串后，[私有检查](../regex_cache.mbt)识别不超过 64 个 UTF-16 单位的未转义字面量，末尾可以有一个 `.*`。先验证整个模式，即使输入第一个字符不符也不能过早拒绝 `other|ok` 中的 `ok`。不能识别的模式继续走原解析器、资源预算、Thompson NFA 和[有界缓存](regex-cache.md)。
- [RFC 9485 §3](https://www.rfc-editor.org/rfc/rfc9485.html#section-3) 的 `NormalChar` 包含 `^`、`$`。末尾 `.*` 可以消费空串，不能越过 CR 或 LF。字面量本身可以有换行。识别时逐对核实代理项，孤立代理项交给正常的错误处理。64 是本次内部调度的界限，较长模式仍然可用。
- 不跨查询保存文本、模式或结果。`search`、自定义注册表替换、非字符串参数与[独立正则子包](../iregexp/)保持原有行为。预先识别字面量的思路可参见 [Go 的 LiteralPrefix](https://go.dev/src/regexp/regexp.go) 和 [Rust regex 的说明](https://docs.rs/regex/latest/regex/#literals-might-accelerate-searches)。本实现用纯 MoonBit 直接核对受限模式，未引入其他引擎。
- [5 项新增回归](../literal_full_match_wbtest.mbt)用独立 NFA 核对短字面量、所有 ASCII 字符、补充平面字符、转义、空串、行尾和无效模式，并验证动态模式及函数替换。

## 两轮同机计时

每项交替启动四个 Release 进程。两个运行同一份旧版 [86ce61f](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/86ce61f92bd7022bbe99781b586b6c78f1d06eae)，另两个分别运行新实现与未修改的 [MoonJSON 0.8.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path)。旧版与改动前的 `8c53c3e` 库源码相同。保留[原测试设计](scenario-timings.md)的重复数、计时边界、调用接口、预热、独立有序预期和门槛。这次先跑支付，再跑另外两项。所有进程都重新执行，旧版与对照库复用上轮经过哈希核对的二进制。

每格先按组计算对照耗时除以新实现耗时，再取 10 组的中位数。大于 1 对新实现有利。旧版列汇总两轮、两个控制进程的四个比值范围，MoonJSON 列分别列出两轮，胜组数为本库严格更快的组数。双方都需两轮分别达到 1.05× 和 8/10 胜才计领先。

| 后端 | 直接查询 · 旧版 / 新版 | 直接查询 · MoonJSON / 新版 | 对 MoonJSON 胜组数 | 预编译 · 旧版 / 新版 | 预编译 · MoonJSON / 新版 |
|---|---:|---:|---:|---:|---:|
| JS | 1.695–1.856 | 1.005 / 1.068 | 5 / 8 | 1.529–1.598 | 2.462 / 2.560 |
| Wasm | 1.710–1.733 | 0.923 / 0.968 | 1 / 4 | 1.489–1.530 | 2.895 / 2.820 |
| Wasm-GC | 1.630–1.743 | 1.048 / 1.041 | 9 / 6 | 1.355–1.512 | 2.353 / 2.377 |
| Native | 1.956–1.998 | 1.025 / 1.003 | 6 / 5 | 1.566–1.640 | 3.273 / 3.202 |

四端直接支付的每轮均同时赢两个旧版进程 10/10 组。预编译支付相对 MoonJSON 的各轮为 10/10。全部三个场景共 24 项、1,920 个计时进程，Git 版领先 16 项，MoonJSON 领先 1 项（JS 逐份查询环境配置），7 项未分出稳定领先。3 项有同版对照偏离 1 超过 10% 的现象，完整记录里逐项可查。单次排序可能受运行环境影响。

## 在不同于支付日志的 OpenAPI 工作负载上检验

此前的[JS 实验](js-conjunction.md)也用过同一版 OpenAPI。本轮取固定 [Kubernetes OpenAPI](https://github.com/kubernetes/kubernetes/blob/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json) 的 1,062 个 `operationId` 字符串。对这个数组执行 `$[?match(@,'list.*')]`，预期得到 122 个值。另查完整名称 `listCoreV1ComponentStatus`，只命中一次。再用带字符类的 `[l]ist.*` 走通用引擎，命中同样的 122 个值。每次编译一次查询，预热 10 次，每个进程计 50 次完整求值。

| 后端 | 前缀 · 旧版 / 新版 | 完整名称 · 旧版 / 新版 | 字符类 · 旧版 / 新版 |
|---|---:|---:|---:|
| JS | 1.564–1.969 | 1.525–1.709 | 0.905–0.961 |
| Wasm | 1.985–2.087 | 1.539–1.781 | 0.957–1.049 |
| Wasm-GC | 1.694–2.525 | 1.555–1.632 | 0.890–1.084 |
| Native | 2.747–2.883 | 1.779–1.828 | 0.959–1.053 |

共 960 个计时进程。12 项中 4 项有同版波动超过 10%。JS 字符类两轮相对旧版均慢，Wasm-GC 字符类的一个比值低至 0.890。不能将短字面量的收益外推到任意模式。

## 分配和体积

另在 Linux Native 上用 GNU 链接器包装计时区间内对 `mi_malloc` 的外部调用。重新链接的副本仅作计数，每项独立执行三次，三次原始计数完全相同。每批仍是三份支付文档。

| 每批三份文档 | 旧版请求次数 | 新版请求次数 | 旧版请求字节 | 新版请求字节 |
|---|---:|---:|---:|---:|
| 直接传字符串 | 823 | 404 | 24,562 | 12,426 |
| 预编译 | 112 | 71 | 3,788 | 2,388 |

该方法不覆盖未通过上述链接符号的分配，也不测常驻内存或其他后端。普通与含正则的最小消费者各测四端。JS 增加 3,835 字节，Wasm 增加 627，Wasm-GC 增加 592，Native 两个文件大小未变。最大增幅 0.4771%。

## 复查

运行 `python3 tools/report_scenarios.py --payment-study` 可离线核对短正则版本的 24 项记录。`86ce61f / Git` 为两轮、两个旧版对照的四个配对中位数范围，`Wins vs both` 为每轮同时快于两份旧版的组数。

2026-12-28，Intel Core Ultra 7 155H，WSL2 Linux x86-64，逻辑 CPU 2。MoonBit 0.1.20261218，moonc v1.0.0-rc3+59b6157b9，Node 26.12.1。使用同一份[固定输入和依赖](scenario-timings.md#复核与复跑)。在完整 Git 克隆中用当前已提交代码重测支付，去掉 `--payments` 可测全部三场景。

```sh
python3 tools/bench_scenarios.py --git-control --payments --target all --out ../payments
python3 tools/report_scenarios.py --run ../payments
```

[原始记录和测量脚本](payment-match-evidence.zip)中的源码 ID 是本地验证快照，`library.json` 列出所有被测源文件摘要。归档保留最初的运行清单，复核清单单独注明实际脚本和依赖。先将压缩包解压到仓库外的 `../evidence`。下面前三条只核对归档和重算结果，最后两条是可选的独立构建与计数，要求 Linux、GNU 工具链、同一布局的 SDK 和上面生成的 Native 程序。

```sh
(cd ../evidence && sha256sum -c SHA256SUMS)
python3 tools/report_scenarios.py --run ../evidence/scenarios
python3 ../evidence/probe/paychecks.py ../evidence/openapi
python3 ../evidence/probe/holdout-literals.py --out ../openapi-run --cpu 2
python3 ../evidence/probe/allocation.py ../allocation-run ../payments/native/stable ../payments/native/candidate
```

原始记录使用 `[批次数, 累计命中数, 每批微秒, 进程墙钟秒, 进程 CPU 秒, 峰值 RSS KiB]`。`probe/paychecks.py` 可分别读取 `../evidence/scenarios` 和 `../evidence/openapi`，列出相对旧版的比值及回退检查。
