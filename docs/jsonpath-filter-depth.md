# JSONPath 深逻辑、嵌套过滤与函数 / Deep JSONPath filters

本页是 f15a723 的历史验证；后续纯值流、最新1546项矩阵和当前性能边界见 [value-stream.md](value-stream.md)。

本轮直接基于 c980455，此前 I-Regexp 深分组/编译与 JSONPath 树遍历、结构相等的全部结果保留。此次目标是 **JSONPath 自身**的语法和求值，而非正则解析。先在未改父版上复现多条互相独立的调用栈故障，才选择新实现。

## 实现 / Design

### 逻辑语法与类型验证

普通分组与带否定分组使用显式 LogicalParseFrame。帧保存尚未结束的 conjunction 与已完成的 disjunction；按需分配多项数组，保留 && 高于 ||、分组实际 AST、Not 的原始嵌套。裸 ! 仍只能修饰 test expression，不能借本次改造接受非法的连续裸 ! 或直接比较。遇当前组结束时恢复父帧，逻辑型函数参数的括号/逗号仍留给调用方。原有比较、奇异查询限制、参数类型、函数名/数量及 Unicode 标量错误位置继续由已有逻辑验证。

深嵌套过滤选择器和函数调用是另一条互递归链。它们的语法依赖总在当前 token 之后。检测括号/方括号深度达到64且存在相应语法时，用从右向左的解析结果缓存复用子表达式，而不是递归地重复进入；包括合法调用的返回类型与结束 token。预分析的错误暂存，只有原从左向右解析实际到达对应 selector 或 function call 时才重放，**不抢先报告右侧错误**。调用上下文的静态类型要求依然在原位置检查。64 是选择解析策略的内部阈值，不是合法深度上限。

### 求值与短路

普通逻辑表达式由显式续帧迭代。对一串 Not 只记奇偶位，And/Or 保存待处理分支索引，只有当前分支未短路才调度下一项；最后一个子表达式可以直接继承父结果的否定。简单叶子不创建逻辑续帧。

跨 filter query、逻辑、函数参数和比较的求值仍需保存上下文。本次保留小型直接调用快速路径，私有递归层计数达到32后对可能继续互递归的子查询/函数切换到 **FilterSession 显式续帧工作队列**，不拒绝有效输入。它以明确的延续调度节点、过滤谓词、比较、函数参数，保持左到右调用、短路与函数类型转换。任何回调结果先放回队列，避免由完成回调再次形成深宿主调用链。直接前缀的32是策略阈值（仍有固定的若干叶函数调用），而非输入资源或深度配额。

过滤段及 descendant 段保持原 JSONPath nodelist 语义：数组顺序、已有对象迭代顺序、同一节点内 selector 顺序和重复结果均不删减；深 descendant 的当前路径直到本节点全部选择器处理完成才回退，仅输出命中时快照。普通非过滤选择器和匹配/正则子包仍复用既有实现。根与当前节点上下文分别保持，比较中的 Nothing 与 JSON null 不混淆。

公开 Query、LogicalExpr、AST、FuncRegistry、错误类型、函数签名与既有接口声明没有变更。参考 [RFC 9535 §2.3.5](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.5) 和 [§2.4](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4) 的逻辑与函数类型。函数调用轨迹只为测试既有短路行为而记录，并非鼓励扩展函数依赖副作用。

## 先冻结故障再验收

同一冻结公开/白盒文件先在 c980455 的 JS debug 实跑：
- 7个公开逻辑用例旧2/7，直接构造逻辑AST的3个白盒旧1/3。失败7项均真实 RangeError；包括4000层括号、有语法意义的4000/4001层否定、嵌套AND/OR、函数逻辑参数和静态错误位置。8000项平铺逻辑及48层有效过滤路径等原本通过。
- 实际2000层过滤路径、1200层嵌套count参数、2000层内层静态错误及直接构造过滤AST旧0/4；仅修普通逻辑后仍0/4。底向上缓存解析后静态诊断先恢复；显式续帧调度后4/4全部解决。
- 2000层 Value/Logical/NodesType 深函数和内层类型错，直接构造4000层函数AST旧0/4；同一 AST/类型要求新4/4。
- 4项混合 descendant/union 重复路径、函数参数类型、Nothing、先到错误优先级对照，另3项以80层合法 identity 扩展强制走调度器，旧新均7/7。

**25项原始/专项测试旧10/25（15项真实栈故障）、新25/25**。直接程序构造 AST 的测试确保 parser 不遮蔽 evaluator 的独立失败。

独立 `tools/make_filter_holdout.py` 固定种子构造120个语法/逻辑样本，其中30个另外外包80层真实 LogicalType identity 调用（越过双方内部阈值）。每例独立计算公开 AST、匹配路径、短路调用轨迹，含相对/绝对上下文、Nothing、值比较、length/count、嵌套过滤及 typed functions。150×3=450断言，另外72个精确诊断断言，共522断言、156测试组；同一旧新JS均156/156。独立 oracle 不从旧或新引擎读取期望值，且不等于所有输入的形式化证明。

| 后端 | 前轮全部 | 新冻结/专项 | 独立新 holdout | 合计 |
|---|---:|---:|---:|---:|
| JS | 1074 | 25 | 156 | 1255/1255 |
| Wasm | 1074 | 25 | 156 | 1255/1255 |
| Wasm-GC | 1074 | 25 | 156 | 1255/1255 |
| Native | 1074 | 25 | 156 | 1255/1255 |

原1074含固定753 CTS和此前两套生成holdout。所有四个生成数据文件不生成时常规测试84项。严格检查、格式、公开接口无变更及原 demo 实跑均通过。以上仅为本地实测验证，不是赛方评级。

## 资源边界 / Scope

4000层真实逻辑AST、2000层嵌套过滤/各种函数、1200层 count 嵌套和4000层直接函数AST是已经实测的范围，不是无限深/长的承诺。缓存只减少内部递归并保存解析结果，仍然需要 token、AST、缓存与结果占用空间；大型无效输入预分析也可能消耗资源。续帧取代深调用栈但仍需活跃上下文、节点列表及输出路径。JSON 输入解析、公开 AST 派生 Eq/Debug/序列化/宿主析构、宿主内存/时间配额及扩展函数自身发起的外部递归是独立工程限制。此前 I-Regexp 状态预算仍有效，远非整个引擎的全局资源配额。

## 复现 / Reproduce

```sh
# 先参照 validation.md 生成固定753项 CTS。
python3 tools/make_regex_holdout.py
python3 tools/make_nesting_holdout.py
python3 tools/make_filter_holdout.py
moon fmt
moon check --deny-warn
for target in js wasm wasm-gc native; do moon test --target "$target" || break; done
# 全部生成数据存在1255/1255；均不生成时84/84。
moon run cmd/main
```

生成文件不入库；固定生成器、正式测试、性能入口随源码。

## 同机 JS release A/B

同一 Linux x86_64、Node 24.24、MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9，分别构建完全相同的 `cmd/filter_bench` 和 `cmd/filter_nested_bench` 源于父版与最终候选，交替运行每负载每版5个独立进程。表按成功样本中位数；进程RSS不是算法净堆。输入构造、进程启动、warmup不计，标注「预编译」的仅求值，其余计入解析+求值。每次验证完整预期路径和成功总数。失败不伪造耗时。

| 负载 | 旧成功/5 | 新成功/5 | 旧 µs/次 | 新 µs/次 | 旧RSS KiB | 新RSS KiB |
|---|---:|---:|---:|---:|---:|---:|
| 普通混合逻辑（解析+求值） | 5/5 | 5/5 | 5.48 | 5.44 | 62,880 | 64,564 |
| 简单比较（预编译） | 5/5 | 5/5 | 0.43 | 0.51 | 54,348 | 59,076 |
| 混合逻辑（预编译） | 5/5 | 5/5 | 1.06 | 1.51 | 57,372 | 60,188 |
| 300层纯分组 | 5/5 | 5/5 | 70.56 | 59.32 | 56,988 | 59,696 |
| 300层否定 | 5/5 | 5/5 | 79.23 | 73.51 | 56,516 | 58,272 |
| 4000层纯分组 | 0/5 | 5/5 | 失败 | 476.55 | — | 56,724 |
| 4000层否定 | 0/5 | 5/5 | 失败 | 847.75 | — | 60,152 |
| 4000层实际嵌套AND | 0/5 | 5/5 | 失败 | 5,381.59 | — | 117,668 |
| 4000平铺AND | 5/5 | 5/5 | 2,350.65 | 2,348.32 | 96,152 | 95,740 |
| 8层实际过滤路径 | 5/5 | 5/5 | 11.97 | 11.39 | 63,700 | 63,924 |
| 48层实际过滤路径 | 5/5 | 5/5 | 67.78 | 89.86 | 63,324 | 65,976 |
| 48层过滤路径（预编译） | 5/5 | 5/5 | 24.27 | 40.59 | 55,572 | 58,744 |
| 2000层实际过滤路径 | 0/5 | 5/5 | 失败 | 13,297.78 | — | 129,384 |
| 1200层嵌套count | 0/5 | 5/5 | 失败 | 6,289.57 | — | 119,160 |
| 2000层ValueType函数 | 0/5 | 5/5 | 失败 | 3,163.82 | — | 71,704 |

候选75/75进程全部正确；父版30个深负载进程全部真实RangeError，另45个正常完成。普通解析+求值与平铺逻辑基本持平，8层嵌套基本持平；48层及预编译混合逻辑存在实测代价。此前全程调度原型8层约21.80µs/次，最后32层快速前缀实测11.39µs，独立批次噪声不可当成精确加速率。新能力以深输入真正能完成为首要，不宣称所有输入更快。

```sh
git worktree add --detach /tmp/moon-jsonpath-filter-base c980455
cp -R cmd/filter_bench cmd/filter_nested_bench /tmp/moon-jsonpath-filter-base/cmd/
(cd /tmp/moon-jsonpath-filter-base && moon build --target js --release)
moon build --target js --release
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-filter-base/_build/js/release/build/cmd/filter_bench/filter_bench.js \
  _build/js/release/build/cmd/filter_bench/filter_bench.js \
  --samples 5 --cases ordinary simple_compiled mixed_compiled moderate_groups moderate_not deep_groups deep_not deep_and flat_and
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-filter-base/_build/js/release/build/cmd/filter_nested_bench/filter_nested_bench.js \
  _build/js/release/build/cmd/filter_nested_bench/filter_nested_bench.js \
  --samples 5 --cases nested_8 nested_48 nested_compiled_48 nested_2000 count_1200 function_2000
```
