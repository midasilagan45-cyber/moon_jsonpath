# 过滤器的存在性与实参归约 / Filter-query presence and argument reduction

本页保留715356a第九轮验收；随后Unicode标量排序与结构比较修正（最新2488项矩阵）见 [comparison.md](comparison.md)。本轮直接基于 370520da665ecf4e747ffeb06cf07c09a7cc553b。此前 `TestExpr::FilterQuery` 总是完整生成 Node 数组再判断非空；`FunctionArg::FilterQuery` 也总先生成 Node，再根据实际函数签名转换成 NodesType、LogicalType 或 ValueType。这在 RFC 9535 结果上原本正确，但诸如 `$[?@.flag]`、`$[?length(@.name)>0]` 逐行重复创建无用路径，而 `$[?@.items[*].hit]` 即使第一项已证明存在也仍遍历整个纯子查询。本轮优化的是过滤器内部真正的消费需求，而不是再次改变公开路径表示或正则引擎。

## 语义依据 / Semantics

RFC 9535 §2.3.5.2 的查询存在测试与 §2.4 函数类型转换的关键是：
- 非空节点列表为 LogicalTrue，即使唯一节点值是 JSON null、false、0 或空容器。空列表才是假。
- 运行为 ValueType 时，原引擎恰好一个节点才转换为其实际 JSON 值，其余为 Nothing。两个相同路径/相同值的重复命中仍是两个节点，不去重。
- NodesType 的消费者必须收到完整真实 Node 数组（包含公开独立的 NormalizedPath），即使内置函数名称似乎只需要计数。函数名不是纯度承诺；注册表及签名可在解析后由用户覆盖。

`try_reduce_filter_query` 先直接尾走单一子 Name/Index 的确定前缀，逐步使用原索引归一化与对象查找，无路径数组也不分配一般阶段游标。该前缀每段最多一个节点。若出现缺失，原逐段求值同样立刻没有后续输入，哪怕之后语法含 filter 也不可能调用任何回调；可安全归约为空。若整个查询是确定路径（含零段根/当前值），直接归约所获真实 Json 引用。

遇到第一次非确定段时，仅检查**尚未访问后缀**是否含 Filter selector。任何可达的 filter 一律退回原逐段完整 evaluator；不依据谓词表面、默认函数名、静态签名或当前已有一/二个结果推定可早停。若后缀纯，复用第六轮既有保序 ValueQueryCursor。当后缀段数不超过已走前缀长度时，复制这个较短的 AST 段引用数组，从已选前缀值继续；否则重走较短的纯前缀，避免每行复制一个很长的 AST。无论哪种情况都不重复检查确定前缀的过滤形状；不改变既有 ValueQueryCursor 源码、热循环或公开接口。LogicalType 只需首项，ValueType 要验证是否存在第二项；只有一项时保留同一个 Json 值引用。空与多值均是 `Value(None)`，而 `Value(Some(Json::Null))` 是实际值。由于无 filter，查询内部没有用户回调、不能观察未访问的后继纯节点；早停不改变其他参数/外部逻辑分支的调用顺序。

直接 evaluator 与深层 FilterSession scheduler 均使用相同私有归约函数。scheduler 消费纯结果之后仍按原 deliver 机制恢复续帧。有可达 filter 或 NodesType 时继续旧完整路径求值，支持重复节点、完整副作用、原顺序、短路、参数值/路径隔离与后续真实文档修改；只有在前缀已确定没有输入的情况下才避免不可能发生的遍历。原静态 parser、函数查找与实际 `spec.param_types[i]` 读取时机未变；动态覆盖的 runtime 类型测试专门覆盖 NodesType→ValueType/LogicalType 及 ValueType→NodesType。未变更公开 AST/API、NormalizedPath、FuncRegistry 结构，无新运行时依赖或全局缓存。

English: A query test only needs non-emptiness, and a ValueType argument needs exactly one selection. Deterministic child prefixes are followed without constructing paths. Only a filter-free remaining suffix can use the existing ordered value cursor, stopping at the first or second result as appropriate. To avoid replaying a long prefix, copy only a suffix no longer than that prefix; otherwise replay the shorter pure prefix. The earlier value cursor source is unchanged. Reachable filters and all NodesType arguments still use the complete old evaluator, including user callbacks and mutable registry behavior. A missing deterministic prefix is empty before any later filter could run.

## 复杂度与边界

确定路径深度 D 的归约只需 O(D) 次查找、常数级局部当前值/索引，不构造中间或最终 Node 路径。纯非确定查询沿实际需要的阶段/后代游标走到第一或第二有效输出；若复制剩余 AST 段引用，其临时数组长度不超过已选前缀（也不超过原查询长度的一半），不复制 JSON、路径或 AST 子树。没有结果或恰一项时仍须走完必要的剩余搜索。遍历成本取决于真实输入/查询/重复选择；不是所有场景都提供早停加速。游标辅助空间沿用 [纯值流论证](value-stream.md)。可达过滤仍会完整执行且可能生成实际路径；NodesType 默认 count/value 亦不做隐式跳过，不假定内建未被覆写。有效有限、无环、查询内部无外部并发修改的 JSON 树属于正常范围；宿主资源、输入解析、模式限制及最终结果大小仍需正常外部配额。

## 独立验收 / Verification

冻结父版 1900 项（包括固定社区 CTS 753 及六套独立参考）JS 全通过，新增加 8 个公开回归父新均通过，覆盖：
- null / false / zero / empty / Nothing、绝对路径和相对路径、逆切片、宽负步长、同节点重复。
- 2,200 层分支回退用真实早/晚 descendant，3,400 层确定前缀再接 wildcard 或 filter；直接与80层强制 continuation。
- 运行时注册函数被重新注册为不同参数类型、逻辑短路、真实文档 mutation，以及 NodesType 独立路径可变数组。
- 引用 filters 的存在性及运行期 ValueType 多结果转换均保留全部真实 callback，不能在第一或第二命中后跳过后续。
- 另 1 项私有策略白盒确认 NodesType 永不归约、可达 filter 回退、无输入前缀空结果及重复基数。

独立新生成器 `tools/make_filter_reduction_holdout.py`，新固定种子 2026122509，以原独立 Python 保序列表 oracle 枚举纯路径、另外独立枚举每条含 filter 的 selector 及 callback 次序，不由候选输出定义期望。200组纯查询（包含绝对/相对、嵌套、重复、动态签名切换、Node 路径）及40组嵌套 filter（包含 union/filter重复、数组/对象、缺失、短路、真实调用/参数顺序），共1800条断言。同一冻结生成文件父版JS 240/240；候选四后端全通过。

| 后端 | 前轮 | 新公开 | 策略白盒 | 独立新组 | 合计 |
|---|---:|---:|---:|---:|---:|
| JS | 1900 | 8 | 1 | 240 | **2149/2149** |
| Wasm | 1900 | 8 | 1 | 240 | **2149/2149** |
| Wasm-GC | 1900 | 8 | 1 | 240 | **2149/2149** |
| Native | 1900 | 8 | 1 | 240 | **2149/2149** |


无额外生成数据时常规134项。旧测试未删减，严格 check/fmt、两份原公开声明、原 CLI demo 均通过。全部结果是本地工程验证，不是赛事评分、官方认证或所有输入的形式证明。

## 同源 JS release 实测 / Reproducible release measurements

同一 Linux x86_64 主机，MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9、Node 24.24；固定同一个 CPU，旧新每场景各5个独立进程、顺序交替，报告时间及进程峰值 RSS 中位数。主场景以编译好的真实 Query 执行，输入构造、解析、预热与进程启动不计，包含结果核验。先逐项核验完整路径，计时每次核验数量、首尾与实际回调次数/参数内容。RSS为整体进程，含运行时/GC/输入/结果，不是算法独占堆。

| 过滤器工作负载 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 普通存在（3行） | 0.72 | 0.56 | 1.29× | 56,364 | 55,680 |
| 20,000行简单存在 | 8,572.37 | 3,139.44 | 2.73× | 92,540 | 92,332 |
| 18,000行length实际值参数 | 13,521.17 | 5,256.54 | 2.57× | 126,036 | 92,508 |
| 100×1,000早存在 | 12,020.33 | 364.82 | 32.95× | 144,056 | 104,552 |
| 100×1,000晚存在 | 11,958.82 | 5,076.66 | 2.36× | 143,608 | 121,660 |
| 100×1,000无结果 | 11,491.87 | 5,105.06 | 2.25× | 143,532 | 121,532 |
| 80×1,000全部命中 | 19,919.07 | 289.21 | 68.87× | 139,888 | 100,444 |
| 4,000层后代早存在 | 462.48 | 32.28 | 14.33× | 62,140 | 43,412 |
| 100×1,000实际LogicalType | 30,456.08 | 632.07 | 48.18× | 144,388 | 104,616 |
| 100×1,000运行期ValueType多结果 | 10,987.47 | 546.46 | 20.11× | 144,028 | 103,920 |
| 80层调度LogicalType | 10,537.57 | 5,860.54 | 1.80× | 93,224 | 91,424 |
| 1,000×4嵌套过滤完整回调 | 3,176.92 | 1,702.33 | 1.87× | 67,876 | 68,116 |
| 300×30 NodesType完整路径（短测） | 3,164.72 | 3,922.55 | 0.81× | 68,628 | 69,012 |
| 3,500层确定过滤路径 | 196.40 | 145.43 | 1.35× | 59,232 | 59,152 |
| 3,500层前缀后单分支命中 | 252.40 | 139.18 | 1.81× | 58,556 | 58,172 |
| 3,500层前缀后2,000子项早命中 | 526.33 | 157.18 | 3.35× | 59,680 | 59,016 |
| 3,500层前缀后无命中 | 274.29 | 121.84 | 2.25× | 58,392 | 58,812 |
| 既有纯值深分支（编译后） | 169.96 | 145.32 | 1.17× | 59,080 | 58,072 |


宽早存在约32.95×、全命中约68.87×、运行期LogicalType约48.18×，只代表对应样本；晚命中和无结果仍需实际搜索，未虚构跳过。3500层后接分支的缺失场景由274.29降至121.84µs。外层含filter的遍历和所有真正回调仍完整执行；嵌套回调场景本轮改善，主要是其实际 ValueType 参数不再创建无用路径。

初版对长确定前缀重复读取，额外测出的深缺失样本214.54→258.15µs（约20%代价）。后缀续接原型曾抽出原值游标循环，长预热原纯单链样本63.02→85.79µs；私有起点索引原型仍有其他短场景波动。两者均未保留。最终采用有界 AST 引用后缀副本及更短前缀重走的策略，原 `eval_value_stream.mbt` **逐字节不变**。以下专门复核原纯API及NodesType长预热：

| 原纯API及回退守门 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 既有纯便利深首值（含解析） | 1,133.58 | 1,223.63 | 0.93× | 85,936 | 86,552 |
| 既有纯便利深exists（含解析） | 1,189.77 | 1,210.00 | 0.98× | 87,052 | 85,828 |
| 既有预编译纯深单链值 | 103.08 | 93.07 | 1.11× | 59,056 | 58,804 |
| 既有普通便利exists | 1.39 | 1.53 | 0.91× | 63,500 | 61,772 |
| 既有普通便利首值 | 1.51 | 1.57 | 0.96× | 61,860 | 63,364 |
| 既有纯30,000行早首值 | 62.52 | 65.34 | 0.96× | 63,512 | 63,240 |
| 既有纯30,000行完整值 | 2,170.52 | 1,941.73 | 1.12× | 81,676 | 81,628 |
| 300×30 NodesType长预热完整路径 | 2,694.32 | 2,540.83 | 1.06× | 85,104 | 85,136 |


最终全部26种负载，旧版和新版各130/130独立 release 进程完成实际结果检查。NodesType短测本轮约24%额外时间，之前原型同源短测接近原版；按相同输入做24次预热、240次计时的持续复核为2694.32→2540.83µs，未见持续退化，且完整路径/300次回调每次真实核验。原纯API便利方法的长预热计时包含真实解析和求值；普通exists约0.14µs额外时间、纯深便利首值本次有约8%波动，预编译深路径与完整纯值近似或改善。未修改先前已验证的纯值游标源码。不能断言每个小查询或每次GC均加速；主要实益来自过滤内部消除生成无用路径和对纯查询的安全早停。

## 复现 / Reproduce

按 [validation.md](validation.md) 生成固定753项社区CTS，再运行七套独立离线生成器：
```sh
python3 tools/make_regex_holdout.py
python3 tools/make_nesting_holdout.py
python3 tools/make_filter_holdout.py
python3 tools/make_first_match_holdout.py
python3 tools/make_regex_cache_holdout.py
python3 tools/make_path_stream_holdout.py
python3 tools/make_filter_reduction_holdout.py
moon fmt
moon check --deny-warn -j 1
for target in js wasm wasm-gc native; do
  moon test --target "$target" -j 1 || break
done
moon run cmd/main
```


性能基准使用同一冻结源，在父版和当前版各构建一次，按机器选择实际可用的固定CPU：

```sh
git worktree add --detach /tmp/moon-jsonpath-reduction-base 370520da665ecf4e747ffeb06cf07c09a7cc553b
for d in filter_reduction_bench filter_reduction_deep_bench filter_reduction_guard_bench filter_reduction_nodes_guard_bench; do
  cp -R "cmd/$d" /tmp/moon-jsonpath-reduction-base/cmd/
done
(cd /tmp/moon-jsonpath-reduction-base && moon build --target js --release -j 1)
moon build --target js --release -j 1
BASE=/tmp/moon-jsonpath-reduction-base/_build/js/release/build/cmd
NEW=_build/js/release/build/cmd
CPU=0  # replace with an available CPU on your machine
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/filter_reduction_bench/filter_reduction_bench.js" "$NEW/filter_reduction_bench/filter_reduction_bench.js" --samples 5 --cases ordinary simple_exists simple_value wide_early wide_late wide_absent wide_all desc_early logical_arg value_override forced nested_callbacks nodes_callback
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/filter_reduction_deep_bench/filter_reduction_deep_bench.js" "$NEW/filter_reduction_deep_bench/filter_reduction_deep_bench.js" --samples 5 --cases deep_singular deep_prefix_branch deep_prefix_many deep_prefix_absent pure_api_deep
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/filter_reduction_guard_bench/filter_reduction_guard_bench.js" "$NEW/filter_reduction_guard_bench/filter_reduction_guard_bench.js" --samples 5 --cases prior_deep_first prior_deep_exists prior_compiled_deep prior_ordinary_exists prior_ordinary_first
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/first_match_bench/first_match_bench.js" "$NEW/first_match_bench/first_match_bench.js" --samples 5 --cases wide_early wide_values
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/filter_reduction_nodes_guard_bench/filter_reduction_nodes_guard_bench.js" "$NEW/filter_reduction_nodes_guard_bench/filter_reduction_nodes_guard_bench.js" --samples 5 --cases nodes_sustained
```

未增加任何运行时外部依赖或声称任意规模/循环对象/并发变更安全。
