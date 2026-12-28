# 混合过滤查询的有序回调屏障 / Ordered filter barriers

## 宿主在回调中缩短数组

建议扩展函数保持纯函数语义。若宿主在执行过程中缩短了公开的逻辑分支数组，求值器恢复时没有下一个分支，就以刚求得的结果结束本组，并应用该组尚未处理的取反。若过滤器接受了一个数组元素，回调结束后该索引仍存在，则读取当前槽位（包括替换后的值）。若槽位已消失，就跳过它，不生成虚构的路径或值。

若回调截短正在求值的查询段数组，当前段仍处理完它的输入和剩余选择器。恢复时只执行仍存在的后续段。最后一个过滤段已被移除时，首值与存在性查询使用已完成部分的结果。

这些边界由[回归测试](../filter_mutation_wbtest.mbt)覆盖，包括浅层和深层调度、AND/OR、取反及五种查询结果。上述行为只描述这三种缩短操作，不保证任意结构修改、循环引用或无界追加的行为。

## 早期实验记录

本轮以 a2ed204b5df82e2827f2236e2b4bc48f5265fd45 为独立实验基线，最终和公开的 ffcd71b116124c7a2a069051e1757736c6e0fd85 实用 CLI 集成。保留过去所有固定测试，未引入运行时依赖或新的公开 API。

## 问题与算法 / Problem and algorithm

上一轮已经为纯查询提供值流和私有单轨迹路径流。但一个 filter 就会让整个混合查询回到完整的逐段 Node 物化：例如 3,200 层具体前缀加一个 filter，会累计复制二次量级的路径段；最后一个 filter 之后的纯宽后缀仍然需要被全部展开，即使调用者只需要首值或是否存在。

[RFC 9535 §2.3.5、§2.4.3、§2.5.1–2.5.2](https://www.rfc-editor.org/rfc/rfc9535.html) 定义有序 nodelist 的串接、后代访问顺序以及无副作用的函数扩展语义。本库也支持宿主注册函数，并保留已有可观察调用顺序及其对文档/registry 的修改。这些宿主行为并非 RFC 新增要求；不能以 RFC 的纯函数假设为由，悄悄删除应用原来执行的回调。

1. **带路径入口：有序屏障。** 把整个含 filter 的段（包括同一段内的非 filter 兄弟 selector）视为不可跨越的屏障。两个屏障之间的连续纯段可用已有单轨迹路径游标，从每个已完成输入的独立路径前缀开始；纯段输出完整物化后才执行下一屏障。有序串接可结合，每个最终 occurrence 仍生成独立规范化路径；重复节点不去重。单段/较浅宽结果仍保留直接选择循环。
2. **只需值的入口。** 顶层逐段传播 JSON 值，不分配不必要的 Node 或 NormalizedPath。数组 filter 在回调之后重新读取实际索引槽，与原带路径选择保持一致；对象及 descendant 延用原来顺序、迭代方式和短路语义。函数的 NodesType 实参仍走真正带路径的完整求值，不把路径替换为占位。
3. **首值与存在：最后屏障之后才能早停。** query_first 和 exists 先完整执行至最后一个 filter 段，包括它的全部输入和兄弟 selector。此时才用纯值游标在其后缀找到第一个完成的结果。后续回调修改早先选中的对象时，其纯后缀会看到修改后的值。显式 JSON null 仍是匹配，不等于 Nothing。
4. **深嵌套。** 原显式 FilterSession 调度器同样只在纯段中复用独立路径流。没有新增宿主递归深度，也不缩减任何实际过滤器调用。 调度器在接受数组元素后同样重读该索引槽：仅替换元素值、不改变数组长度的已注册宿主回调，不应因表达式深度不同而得到旧值。对象成员仍使用迭代器提供的值；不额外保证结构修改或任意副作用的安全性。
5. **运行时注册表健壮性。** 编译 Query 可由不同运行时 registry 求值。此前参数类型数组较短会发生真实 Array::at 越界（直接路径及80层显式调度器）；较长签名会错误调用宿主函数，并可能在其内部越界。现按不存在函数一样产生 Value(None)，不调用不匹配实参数量的函数。若先前参数的回调改变了类型数组长度，同样安全停止。这只修复参数个数防御，不是声称任意宿主回调或不兼容类型实现都不会抛异常。

路径段对每个输入节点生成有序列表。对于两个纯段，先为所有输入生成中间列表再遍历，或为每个输入把纯变换组合完成，两者都是保持原顺序的列表串接，最终列表相同。filter 的回调不可交换，所以本轮只在 filter 之间应用这个结合律。对象成员顺序仍是引擎原 map 迭代顺序，不承诺 RFC 为所有其他实现规定相同成员顺序。

路径流不再累计保存纯长链的全部中间路径副本；最终输出路径和屏障节点仍需真实存储。值入口去掉的是顶层路径材料化，不改变用户可见的 NodesType 实参或 JSON 序列。对于宽过滤屏障，须执行全部回调，时间下界仍是相应输入节点数；不要把只需首值的后缀优化解释成跳过过滤。

## 独立正确性证据 / Correctness evidence

- 固定 tools/make_mixed_barrier_oracle.py 使用 Python 标准库，独立实现 ordered-list、child/descendant、selector 并集、负/逆切片、相对/绝对函数实参、AND/OR/NOT 及注册函数日志。72组代表与48组独立种子案例，120组/1,200条断言，3,336个预期最终选中 occurrence、30,469个预期回调事件，每组核对五个公共结果入口及精确日志。未修改基线已经通过120组；它们用于保护优化语义，并非虚构修复数。
- 3个固定宿主修改/路径所有权测试：原版3/3和新版3/3，覆盖回调改写数组实际槽、后续回调修改之前选择的对象、重复外层路径及回调内 NodesType 路径数组独立。
- 5个固定运行时签名测试：冻结原版 JS 0/5（3个实际越界陷阱、2个错误调用结果）；新实现5/5，包含直接、80层显式调度器及参数求值期间修改签名数组。使用已合法编译的 Query 重新绑定 registry，不构造非法 JSONPath 文法。
- 四目标集成矩阵每个目标 **3,426/3,426**（先前3,298项＋8个常规＋120组独立测试）；所有旧生成语料 SHA-256 保持。常规项目 **190项**。完整独立 cmd/query CLI 240真实进程及两个外部消费模块 check/build/run 四端通过。公共库声明和 CLI 声明不变。
- 源码内的常规测试无需网络依赖；生成语料不提交大文件，生成器提交并冻结种子。这些测试和性能都是本地工程证据，非赛事评分、官方认证或获奖保证。

## 性能与峰值进程 RSS / Paired benchmark

MoonBit SDK 0.1.20261218，Linux，同一台主机、单CPU亲和、JS release/Node 与 Native release。相同文档、查询、注册表、返回序列和回调日志检查；编译时间不计入。每个表格为独立进程交替旧/新运行的中位数（旧/新各5次），每次执行均实际核对输出；RSS为进程峰值，不是算法独占堆。不同后端、分配器、JIT、深度和输出大小会有差异。

| JS 场景 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| ordinary_filter_values | 3.015 | 1.576 | 1.91× | 56,376 | 55,300 |
| ordinary_filter_paths | 3.284 | 2.658 | 1.24× | 56,848 | 56,608 |
| ordinary_filter_first | 6.348 | 5.068 | 1.25× | 62,956 | 61,136 |
| pure_values | 1.424 | 1.574 | 0.90× | 55,076 | 55,668 |
| pure_paths | 2.669 | 2.684 | 0.99× | 56,800 | 57,008 |
| deep_values_prefix | 38,044.116 | 870.294 | 43.71× | 86,796 | 59,648 |
| deep_paths_prefix | 36,503.153 | 1,260.445 | 28.96× | 87,224 | 60,636 |
| deep_values_suffix | 32,316.165 | 611.288 | 52.87× | 86,144 | 59,732 |
| deep_paths_suffix | 36,979.895 | 951.786 | 38.85× | 85,540 | 59,400 |
| wide_suffix_values | 28,974.143 | 5,133.358 | 5.64× | 251,916 | 73,544 |
| wide_suffix_first | 22,819.265 | 428.746 | 53.22× | 249,188 | 59,356 |
| wide_suffix_exists | 23,096.591 | 397.073 | 58.17× | 250,976 | 59,268 |
| late_suffix_first | 612.186 | 295.941 | 2.07× | 57,452 | 53,288 |
| multiple_barriers | 1,993.968 | 1,474.608 | 1.35× | 87,280 | 71,072 |
| descendant_values | 152,610.037 | 3,232.359 | 47.21× | 635,944 | 63,804 |
| nested_nodes_paths | 22,617.458 | 1,692.646 | 13.36× | 87,452 | 60,288 |

JS 普通短查询进一步8,000次预热及160,000次计时；同输入7次独立进程，另外增加短宽混合路径和直接宿主函数热点。

| JS 持续场景 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| ordinary_filter_values | 0.684 | 0.321 | 2.13× | 56,820 | 55,512 |
| ordinary_filter_paths | 0.876 | 0.821 | 1.07× | 56,712 | 56,788 |
| ordinary_filter_first | 2.326 | 1.425 | 1.63× | 59,944 | 60,972 |
| pure_values | 0.369 | 0.382 | 0.97× | 55,204 | 55,464 |
| pure_paths | 0.654 | 0.709 | 0.92× | 57,216 | 57,264 |
| shallow_filter_paths | 15,373.086 | 15,865.938 | 0.97× | 182,432 | 212,848 |
| pure_short_paths | 6,018.888 | 6,224.196 | 0.97× | 95,528 | 95,416 |
| host_func_values | 1,459.955 | 614.679 | 2.38× | 83,072 | 56,320 |

Native release 独立5次进程，同输入（普通案例同样使用长预热）。

| Native 场景 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| ordinary_filter_values | 0.666 | 0.273 | 2.44× | 11,008 | 11,008 |
| ordinary_filter_paths | 0.711 | 0.625 | 1.14× | 11,008 | 11,008 |
| ordinary_filter_first | 1.836 | 1.495 | 1.23× | 11,008 | 11,008 |
| pure_values | 0.336 | 0.328 | 1.02× | 11,008 | 11,008 |
| pure_paths | 0.952 | 0.932 | 1.02× | 11,008 | 11,008 |
| deep_values_prefix | 27,269.551 | 228.306 | 119.44× | 11,008 | 11,008 |
| deep_paths_prefix | 28,963.406 | 221.759 | 130.61× | 11,008 | 11,008 |
| deep_values_suffix | 28,410.903 | 222.381 | 127.76× | 11,008 | 11,008 |
| deep_paths_suffix | 28,313.385 | 175.277 | 161.53× | 11,008 | 11,008 |
| wide_suffix_values | 9,416.096 | 1,061.399 | 8.87× | 22,344 | 11,008 |
| wide_suffix_first | 10,397.295 | 85.312 | 121.87× | 21,476 | 11,008 |
| wide_suffix_exists | 8,581.602 | 164.142 | 52.28× | 21,512 | 11,008 |
| late_suffix_first | 129.821 | 24.698 | 5.26× | 11,008 | 11,008 |
| multiple_barriers | 1,861.250 | 1,069.087 | 1.74× | 11,008 | 11,008 |
| descendant_values | 47,632.744 | 733.451 | 64.94× | 114,460 | 11,008 |
| nested_nodes_paths | 12,549.833 | 176.818 | 70.98× | 11,008 | 11,008 |
| shallow_filter_paths | 8,255.594 | 7,758.732 | 1.06× | 11,104 | 11,216 |
| pure_short_paths | 4,930.653 | 5,013.269 | 0.98× | 11,008 | 11,008 |
| host_func_values | 1,314.596 | 909.063 | 1.45× | 11,008 | 11,008 |

不是所有查询都更快：短纯值/路径的早期 JS 数据有波动；持续预热复测约额外0.013/0.055µs，短宽混合路径的峰值 RSS 略有上升，Native的普通纯入口接近基线。主要收益来自真实深链路径、全值和最后屏障之后的宽后缀，并非所有输入的速度保证。对每一条已经选中的最终 Node，路径复制不可省略。无回调的纯路径游标仍使用原门限。方差/成本不能从最快单次样本外推。

### 额外原型取舍 / Rejected follow-on pilots

保留较稳的屏障实现而非仅追求深链最快样本。全单一 Name/Index 纯段专用游标原型相对当前候选的 JS 深值链约1.45–1.91×，Native 约2.89–3.18×；但 JS 普通纯路径0.524→0.732µs，宽短路径峰值215,956→221,264KiB。进一步只保留值链尾走、恢复路径实现的原型，在七次JS比较中深值链约2.41–2.61×、五次Native约1.64–2.92×；普通宿主函数值查询864→951µs，普通带过滤路径0.692→0.935µs（其路径源未更改，JIT/布局波动可能影响）。这些额外原型未进入交付，不据此抬高最终候选的性能倍数。此前宽短混合路径已有额外开销，继续优化应以实际同工作负载的权衡作决定。

### English summary

Mixed queries now materialize all filter-containing segments, preserving ordered callbacks, duplicates and the original Node paths delivered to function extensions. Only pure spans between barriers can reuse the existing streaming path cursor. Value-only evaluation propagates JSON values, and first/existence can short-circuit only after the last barrier. A runtime extension whose arity differs from the compiled call returns Nothing instead of trapping or calling a mismatched host function. The 120 group oracle is independent Python, not derived from engine output. The frozen old implementation passes its semantic oracle but fails five malformed runtime-registry tests; the new implementation passes all 3,426 tests on each of four targets and all 240 actual CLI processes. The paired local release benchmarks demonstrate a large deep/wide improvement with small-query variation; no claim of official certification is made.

## 复现 / Reproduction

在仓库根目录，先依 [validation.md](validation.md)、[iregexp-unicode-integrity.md](iregexp-unicode-integrity.md) 生成固定 CTS 和之前十一套独立语料；新增：

~~~sh
python3 tools/make_mixed_barrier_oracle.py
moon check --deny-warn --frozen
for target in js wasm wasm-gc native; do
  moon test --target "$target" --frozen -j 1 || exit
done
python3 tools/query_cli_smoke.py --library .
python3 tools/consumer_smoke.py --library . --workdir /tmp/jsonpath-abi-consumer
python3 tools/consumer_workflows.py --library . --workdir /tmp/jsonpath-audit-consumer
~~~

生成的 generated_mixed_barrier_oracle_test.mbt SHA-256 与种子可由运行脚本、sha256sum 独立再现。普通测试不需要下载任何额外资料。

在 Git 仓库另建原版工作树，复制同一个 benchmark 包，不修改原版库源码。原版/新版分别编译。以下使用独立进程核对结果并记录 JSONL（任选一个空闲 CPU，以下以 Linux core 2 为例）：

~~~sh
git worktree add --detach /tmp/jsonpath-before a2ed204b5df82e2827f2236e2b4bc48f5265fd45
cp -R cmd/mixed_barrier_bench /tmp/jsonpath-before/cmd/
for target in js native; do
  (cd /tmp/jsonpath-before && taskset -c 2 moon build --target "$target" --release --frozen -j 1 cmd/mixed_barrier_bench)
  taskset -c 2 moon build --target "$target" --release --frozen -j 1 cmd/mixed_barrier_bench
done
path=_build/js/release/build/cmd/mixed_barrier_bench/mixed_barrier_bench.js
taskset -c 2 python3 tools/compare_mixed_barrier.py "/tmp/jsonpath-before/$path" "$path" --samples 5
taskset -c 2 python3 tools/compare_mixed_barrier.py "/tmp/jsonpath-before/$path" "$path" --steady --samples 7 --cases ordinary_filter_values ordinary_filter_paths ordinary_filter_first pure_values pure_paths shallow_filter_paths pure_short_paths host_func_values
path=_build/native/release/build/cmd/mixed_barrier_bench/mixed_barrier_bench.exe
taskset -c 2 python3 tools/compare_mixed_barrier.py "/tmp/jsonpath-before/$path" "$path" --target native --steady --samples 5
~~~

原始case仍使用同一个构造的数据、期望路径和值、计时内正确性确认；长预热仅改变小case预热、重复次数。性能测试主要用于发现和复验资源热点，不属于赛事线上排行榜。
