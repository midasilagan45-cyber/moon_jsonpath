# 验证记录 / Reproducing the December acceptance run

本页保留 1c7d113（原 28 项常规测试）的验证记录；后续深层求值 789 项矩阵见 [deep-traversal.md](deep-traversal.md)，I-Regexp闭包阶段953项见 [iregexp-robustness.md](iregexp-robustness.md)，正则解析/编译1074项见 [iregexp-nesting.md](iregexp-nesting.md)，JSONPath深逻辑/过滤/函数1255项见 [jsonpath-filter-depth.md](jsonpath-filter-depth.md)，首值与纯值流1546项见 [value-stream.md](value-stream.md)，编译复用1611项矩阵及常规116项见 [regex-cache.md](regex-cache.md)，路径输出1900项矩阵及常规125项见 [path-stream.md](path-stream.md)，过滤器存在/实参归约2149项矩阵及常规134项见 [filter-reduction.md](filter-reduction.md)，Unicode标量排序/结构比较2488项矩阵及常规145项见 [comparison.md](comparison.md)，外部消费者与解析语法边界2668项矩阵及常规153项见 [consumer-parser.md](consumer-parser.md)，数字语法及长指数位移3002项矩阵及常规164项见 [numeric-boundaries.md](numeric-boundaries.md)，Unicode正则谓词索引及独立语义验证3290项矩阵及常规174项见 [iregexp-unicode-integrity.md](iregexp-unicode-integrity.md)，实用CLI与外部审计应用集成3298项矩阵、常规182项及240进程验收见 [query-cli.md](query-cli.md)，混合filter有序回调屏障3426项矩阵及常规190项见 [mixed-filter-barriers.md](mixed-filter-barriers.md)，运行时类型契约3429项矩阵及常规193项见 [runtime-type-contract.md](runtime-type-contract.md)。

## 为什么改这三处？

1. **索引不是机器整数。** RFC 9535 允许的选择器整数是 −(2⁵³−1) 到 2⁵³−1，不是 Int32。例：对 `[10,20,30]` 执行 `$[::-9007199254740991]`，预期只选中 `$[2]`。解析、负值归一化、切片步进都保留 Int64，仅在证明实际位置落在数组内后转换为 Int32。不把越界值截断到数组首尾。公开 AST 的 `Selector::Index`、`Slice`、`SingularSegment::Index` 参数从 Int32 改为 Int64；仅直接构造或匹配 AST 的调用方需要检查整数类型。返回的实际路径索引仍为 Int32。
2. **空格由语法决定。** 一般存在性查询 `$[?@[ 'city' ]]` 可以在括号内留空格，用于比较的奇异查询则不行；也不能在函数名和左括号之间插空格。词法单元带上“前面有无空白”标志，解析器在相应语法产生式中判断，既不一律忽略也不一律禁止。
3. **多文字系统和子串搜索。** 在 `का` 中，首个字符是字母（Lo），第二个是附标（Mc）。手工列举范围容易漏掉文字系统。当时版本使用 Unicode 17.0.0 的全部 General_Category 区间（4,144 段，压紧后 16,576 字节；后续两级查找见 [Unicode 表去重](unicode-page-dedup.md)），二分定位后支持大类及子类。子串搜索在每一个字符边界，把“从此处开始”的 NFA 状态加入现有活动集并去重；匹配仅需布尔答案，因此不同起点带来的同一状态可安全合并。空模式在读入第一个字符前检查。

## 正确性：上游标准测试不是项目自测

固定使用 [jsonpath-standard/jsonpath-compliance-test-suite，修订 9c3681e](https://github.com/jsonpath-standard/jsonpath-compliance-test-suite/tree/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be)。这不是官方认证或获奖评分。每个有效用例同时比较**值序列和规范化路径序列**；有多种允许顺序时，仅接受一对配套的完整序列；每个无效选择器必须解析失败。输入文件由 SHA-256 钉住，不随上游 main 漂移；数据归属见 [NOTICE](../third_party/jsonpath-cts/NOTICE) 和 [BSD-2 许可](../third_party/jsonpath-cts/LICENSE)。

主线上的[生成器](../tools/make_cts_tests.py)保留每项的上游期望，同时校验默认 `query_values` 和 `prepare_values`。合法查询对照完整节点的值序列，非法查询对照解析器的错误类别、位置和消息。额外断言不增加 CTS 用例数。

另有[独立的差分测试](../field_filter_stress_wbtest.mbt)，固定种子生成 12,000 条普通字段过滤、12,000 条每次替换原文中一个 UTF-16 码元的变体和 12,000 条递归字段过滤查询。检查去重后的数量、紧凑解析识别，并将直接调用、预编译调用的结果或完整错误对象逐一与通用查询比较，四端使用同一份输入。

| 同一 753 例标准测试 | 通过 | 失败 |
|---|---:|---:|
| 原版本 e357704，JS | 722 | 31 |
| 本修订，JS / Wasm / Wasm-GC / Native（分别） | 753 | 0 |

31 项差异：14 项是宽整数索引/切片，17 项是空白的合法位置。另有 28 项仓库常规测试（原 23 项），包括将单遍子串搜索与短字符串的所有连续子串进行逐一比对（10 个模式 × 85 个字符串 = 850 组差分检查）。标准测试不替代所有输入上的正确性证明。

复现命令（从仓库根目录，在含 MoonBit、Python 3.10+、curl 的环境运行；验证时为 moon 0.1.20261218 / moonc v1.0.0-rc3+59b6157b9）：

```sh
moon check --deny-warn
moon test                              # 不下载任何额外数据，当时 28 项，当前最低数量见 tools/verify_acceptance.py
curl -fLsS https://raw.githubusercontent.com/jsonpath-standard/jsonpath-compliance-test-suite/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be/cts.json -o /tmp/moon-jsonpath-cts.json
python3 tools/make_cts_tests.py /tmp/moon-jsonpath-cts.json
for target in js wasm wasm-gc native; do moon test --target "$target" || break; done
# 当时每个目标为 781/781。仅生成 CTS 时，常规测试集增加 753 项。
# upstream_cts_test.mbt 已加入 .gitignore。将生成的测试文件移出工作目录即可恢复常规测试集。
```

Unicode 分类表已随代码分发，**运行时不联网**。要复现生成过程，下载 [Unicode 的原始分类表](https://www.unicode.org/Public/17.0.0/ucd/extracted/DerivedGeneralCategory.txt)，运行 `python3 tools/make_unicode_table.py /path/to/DerivedGeneralCategory.txt`。脚本验证输入 SHA-256、完整覆盖到 U+10FFFF、无重复或缺口。分类数据授权为 [Unicode License v3](../third_party/unicode/LICENSE.txt)；不匹配代理项类别名称 `Cs`，符合 RFC 9485 的文法。

## 性能：同一台机器、相同输入、编译不计入测量

`moon bench --target js iregexp/`；Node v24.24.0，Linux。基准编译一次模式后搜索 5 个固定文档标题，既有命中也有未命中。每行是三次独立运行的报告均值（µs/五个标题），最后一列取中位数。基线用原版本 e357704，仅加入相同的 benchmark 文件及测试导入。

| 实现 | 第一次 | 第二次 | 第三次 | 中位数 |
|---|---:|---:|---:|---:|
| 在每个起点重启 | 230.25 | 211.59 | 226.22 | 226.22 |
| 单遍状态集合并 | 15.26 | 16.46 | 15.58 | 15.58 |

这个样本约 **14.5×**；它不代表所有 JSONPath 查询或其他后端都能获得相同收益。真实开销仍取决于已编译的状态数、字符类和数据。即使测试全部通过，递归下降的输入嵌套深度、模式编译资源上限和生产系统配额仍是独立工程问题；本次没有证明或承诺完整安全性。
