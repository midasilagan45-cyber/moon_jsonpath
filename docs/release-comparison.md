# 两个已发布 JSONPath 包的四端对照

2026-12-28 在同一环境安装 [midasilagan45-cyber/jsonpath 0.3.3](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3) 与 [moonbitstack/moonjson 0.8.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path)。比较两边公开 API 返回的**值和规范化路径**，以及对非法查询的拒绝行为。两边均能按位置返回结果。本次测试不评估 MoonJSON 的其他模块。

| 测试内容 | moon_jsonpath 0.3.3 | MoonJSON 0.8.0 |
|---|---:|---:|
| 合法查询的值、位置与内部接口一致性 | 483/483 | 477/483 |
| 非法查询在解析期拒绝 | 270/270 | 268/270 |
| 上游 CTS 合计 | **753/753** | **745/753** |
| 三个应用场景，另计 | 5/5 | 5/5 |

表里是**每个后端**的结果。JS、线性 Wasm、Wasm-GC、Native 均一致。商品和配置各一份 JSON，支付链路三份 JSON 逐份查询。这里比较库查询，JSONL 流式读取、行号和错误退出由[独立 CLI 检查](../tools/query_jsonl_smoke.py)验证。有限测试集通过数无法代表所有输入、资源上限或比赛评分。

## 先复查原始输出

在仓库根目录，使用 Python 3.10+ 运行下面的命令。无需网络、MoonBit SDK 和第三方 Python 包。

```sh
python3 tools/compare_releases.py --replay
```

这条命令读取[四端原始观测和报告](release-comparison-data.zip)，重算每一条再与已存报告核对。它不会执行归档内的程序。每份 JSONL 的前 753 行对应零基编号 0–752，其余五行单独统计。可以在 `report.json` 的 `exceptions` 里逐条查看选择器、允许结果和实际输出。

## 从公开包重新执行

在 Linux 或 WSL2 上安装 MoonBit SDK、Node.js 和 Native 编译工具，仍在仓库根目录执行。输出目录必须是仓库外的新目录。

```sh
python3 tools/compare_releases.py --target all --match-archive --out ../release-check
```

默认只跑 JS，`--target` 也可指定 `wasm`、`wasm-gc` 或 `native`。首次需要下载公共包，有完整索引和缓存后可加 `--offline`。脚本只在独立项目内安装对照依赖。结果目录提供每端的 JSONL 和合并报告。若命令中断，请以实际退出状态和完整报告为准。

`--match-archive` 还会把所选后端的原始字节摘要和双方判定与已保存结果比较，任一差异都会导致非零退出。它比 CTS 更严格，合法的对象成员顺序变化或序列化格式变化也会触发。跨机器复查时先看 `targets` 和输入摘要，再看 SDK 等环境信息。不加这个选项时，程序失败、无效输出或本库未全部通过会导致非零退出，对照库差异记录在报告内。

## 八个差异

下面是此次安装的两个版本在[固定的上游测试](https://github.com/jsonpath-standard/jsonpath-compliance-test-suite/blob/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be/cts.json)上的实际返回值或解析结果。完整路径见原始记录。

| CTS 编号 | 选择器 | 0.3.3 | 0.8.0 |
|---:|---|---|---|
| 543 | `$[?match(@, '^ab.*')]` | `["^abc","^ab"]` | `["abc","ab"]` |
| 544 | `$[?match(@, '.*bc$')]` | `["abc$","xbc$"]` | `["abc"]` |
| 545 | `$[?match(@, 'a^b')]` | `["a^b"]` | `[]` |
| 546 | `$[?match(@, 'a$b')]` | `["a$b"]` | `[]` |
| 571 | `$[?search(@, '^b')]` | `["a^bc"]` | `["bc"]` |
| 572 | `$[?search(@, 'b$')]` | `["ab$c"]` | `["ab","b"]` |
| 599 | `$[?@[ 0 ] == 1]` | 拒绝 | 接受 |
| 600 | `$[?@['a' ] == 1]` | 拒绝 | 接受 |

[RFC 9485 §3](https://www.rfc-editor.org/rfc/rfc9485.html#section-3) 的正则语法中，以上模式中的 `^` 和 `$` 按普通字符匹配。[RFC 9535 §2.3.5.1](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.5.1) 对比较操作数使用的单值查询单独规定了方括号内的语法。这一限制不能推广到普通选择器。

## 可复核的边界

- 实测为 Linux x86-64、WSL2、`moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9` 和 Node 26.12.1。校验两份直接依赖和三份传递依赖的版本、索引和压缩包哈希，见[版本清单](../tools/bench_support.py)。运行 `moon build --release --frozen --deny-warn`。
- [MoonBit 调用程序](../tools/compare_cases.mbt.in)分别解析两份独立文档。0.3.3 用 `parse`、`eval`、`eval_values`，并交叉核对 `prepare_values` 和 `query_values`。0.8.0 用 `compile`、`select_located` 和 `select`，并交叉核对直接调用的 `select`。对非法选择器只调用两边的解析入口。
- [计分脚本](../tools/compare_releases.py)只把查询、输入和是否仅测试解析传给两个库。由 Python 按 JSON 类型独立判断，布尔值与数字分开。9 个允许多种输出顺序的测试中，值和路径必须成对满足同一个允许顺序。另做一致性检查，要求同一库的不同调用保持同序。它比 CTS 对对象成员的顺序要求更严格。本次全部合法观测的 `consistent` 均为 `true`，该附加要求没有影响任一成绩。缺行、重复编号、字段错误或截断输出都使检查失败。
- [上游 CTS](https://github.com/jsonpath-standard/jsonpath-compliance-test-suite/tree/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be) 采用 BSD-2-Clause。仅从[既有复现资料](full-rfc9535-comparison-repro.zip)读取原始 `cts.json`，SHA-256 为 `9041d15d892e65c6ded600581abed3c2fa988c3987e4dff91db90e5a2eede858`。许可和声明随原始观测一并保留。
- 4 份原始 JSONL 各 758 条，SHA-256 均为 `ce4dfa20e150b25994b58faa1fef19140055748321ed118a58dd109674909487`。这些是固定发行包的结果，主线的后续修正及[性能实验](js-conjunction.md)另计。
