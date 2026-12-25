# 首值、存在性与纯值流 / First match, existence and value-only traversal

本页保留64a85ce历史验收。混合 filter 查询的更新见 [有序回调屏障](mixed-filter-barriers.md)：现在完整执行每个 filter 屏障，但可省去顶层路径并仅在最后屏障之后的纯后缀早停。原本的“任何 filter 全部回退”仅描述该历史修订。后续默认正则函数有界编译复用与最新1611项矩阵见 [regex-cache.md](regex-cache.md)。

该轮直接基于 f15a723。此前 query_first 与 exists 总是先运行完整 Query::eval、构造全部 Node 和规范化路径，再取首值或判断非空；eval_values 也先物化这些路径。它们在合法输入上的结果本来正确，本轮是**按真实基准驱动的优化**，不是修改 RFC 语义或替换公开 API。

## 受限快速路径及顺序依据

先完整解析和静态类型检查。仅当生成的 Query 的任何段内都没有 Selector::Filter，才启用纯值游标。JSONPath 的函数调用只能发生在 filter 表达式中；纯 Name/Wildcard/Index/Slice 与 Child/Descendant 段仅查看文档，不调用 registry。即使调用方注册了自定义函数，纯查询也不调用它们。

对于一个段，原求值把每个输入节点的有序选择结果依次串接。多个段就是这些有序列表变换的组合。**有序串接可结合**：先完整物化中间段再处理下一段，与按当前段的每一个输出依次走完剩余段，得到相同的最终值序列。该转换仅在没有 filter/用户回调、对有效有限 JSON 树的只读查询下使用。实现不改变每个段内部的 selector 顺序、数组顺序、对象的既有迭代顺序，以及 descendant 先访问当前节点再走孩子的顺序；重复的选中节点不去重。对象成员顺序仍是本引擎原有迭代顺序，不额外承诺 RFC 对所有实现定义同一对象成员顺序。

ValueStageCursor 保存当前访问点、下一 selector、未耗尽的数组/对象/切片游标和显式 descendant 栈。ValueQueryCursor 保存待恢复的段，按段惰性推进；单一 Name/Index 可直接尾走而不分配段游标。切片的 Int64 归一化和推进边界与完整 path 求值共享。整个快速路径不创建 Node 或 NormalizedPath，深段和深树不依赖宿主递归。

- query_first：遇到第一个最终匹配立即返回；显式 JSON null 是 Some(null)，无结果才是 None。
- exists：复用同一首值游标，判断是否 Some，不把 null 当作缺值。
- Query::eval_values / query_values：纯查询将同一个值流耗尽，顺序、重复和所有值均保留，不为只需值的 API 构造路径。
- Query::eval / query / Query::eval_paths / query_paths：完整带路径求值的入口和语义保留（只共享原切片归一化公式）。

### 为什么有 filter 一律不优化停机

原来的逐段物化可能先在全部第一段节点调用扩展函数，再进入第二段；改成惰性深走会改变跨段调用顺序，早停还会遗漏后续节点的调用。registry 可以覆写内置函数，不能凭函数名或表面模板推断纯度。

因此**任何 filter（包括看似简单、只含内置函数的 filter）都走原完整 evaluator**。这保留既有短路的单个逻辑表达式行为，又不提前停止整个 nodelist；函数调用顺序、次数、现有诊断和可观察副作用保持。测试专门包含后续注册函数调用修改先选中对象的情况：旧完整求值最后返回修改后的节点，新版亦然。这里记录副作用只是保护已有公共行为，并非倡导 RFC 函数扩展依赖副作用。

完全解析发生在任何早停/快速路径之前，即使根为空或第一分支不匹配也照常报告原语法或类型错误。

## 独立验收 / Verification

冻结15项公开回归（先跑12项，再补3项压力/观察行为）：旧、新JS均15/15。覆盖根与节点 JSON null、缺值、负切片/宽精确整数、对象顺序、子/descendant多段联合及重复、首个中间候选失败后的恢复、宽早/晚/无结果、2500层单链、1800层待恢复段、4000层失败子树、跨段回调次序、内置函数覆写、后续可观察修改和真实 eval registry；无数据时仍完整诊断无效查询。冻结源的哈希前后核对一致。

独立 `tools/make_first_match_holdout.py` 固定种子，纯 Python 树/选择器参考用独立的数据遍历和有序列表组合实现、Python slice 归一化（显式处理中 RFC 零步长为空）；生成240个混合查询，包括随机树、定向非空结果及多段 descendant/union。每例验证规范化路径、两条完整值 API、首值、存在性，共1200断言。另36组自定义函数 filter/union 查询，独立枚举逐段调用轨迹与结果，各检查5个 API 的结果及轨迹，共360断言。共1560断言、276测试组；同一旧新JS均276/276，无需根据候选调整答案。

| 后端 | 前轮全部 | 新回归 | 独立新 holdout | 合计 |
|---|---:|---:|---:|---:|
| JS | 1255 | 15 | 276 | 1546/1546 |
| Wasm | 1255 | 15 | 276 | 1546/1546 |
| Wasm-GC | 1255 | 15 | 276 | 1546/1546 |
| Native | 1255 | 15 | 276 | 1546/1546 |

未生成任何额外测试数据时常规99项。严格 check、fmt、moon info 公开声明不变及原 CLI demo 通过。旧、新公开 AST/API 不变、零新外部运行时依赖、此前全部测试未修改或删减。这是本地验收和选定子集的独立对照，不是赛方得分或形式证明。

## 资源与边界

首个成功值很靠前时避免物化剩余中间节点及路径，后期/无匹配仍须探索相关树与段；无匹配不能凭空跳过必要工作。值流只保留尚未耗尽的段/树游标，不保存逐段全部中间节点；多个 descendant 段和极深输入仍可能同时占用多个活跃栈。完整值 API 仍需存储其返回的全部值。输入文档、解析 AST、宿主内存和时间、极端输出尺寸都需正常配额；本优化针对有效有限、无环且求值期间不被外部修改的 JSON 树，不保证循环宿主对象或任意超大输入的安全性。过滤及带路径 API 不承诺该加速效果；原 I-Regexp 资源政策继续有效。

## 复现

```sh
# 按 validation.md 生成固定753项 CTS，再生成四套独立 holdout。
python3 tools/make_regex_holdout.py
python3 tools/make_nesting_holdout.py
python3 tools/make_filter_holdout.py
python3 tools/make_first_match_holdout.py
moon fmt
moon check --deny-warn
for target in js wasm wasm-gc native; do moon test --target "$target" || break; done
# 所有生成数据存在时1546/1546；全不生成时99/99。
moon run cmd/main
```

生成的测试数据不入库；固定种子、oracle、正式测试和基准程序随源码。

## 性能 A/B（同一机器 JS release）

同一 Linux x86_64、Node 24.24、MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9。完全相同冻结源 `cmd/first_match_bench`，分别构建父版/新版，单进程顺序交替，每场景每版五次独立 Node 进程，取时间和进程峰值 RSS 中位数。输入构造、进程启动和预热不计；计时含便利 API 的解析与求值。首值/存在性逐次核验具体预期，完整值列表计时前检查全部值顺序，计时每次核验长度与首尾；注册函数 fallback 每次检查全部1000调用。没有用不同输入、截断旧版或伪造耗时。

| 负载 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧RSS KiB | 新RSS KiB |
|---|---:|---:|---:|---:|---:|
| 普通子路径 first | 2.32 | 1.65 | 1.40× | 59,180 | 60,888 |
| 普通子路径 exists | 2.31 | 1.63 | 1.42× | 62,428 | 63,504 |
| 30,000行早 first（null） | 14,255.63 | 35.89 | 397.25× | 140,768 | 62,764 |
| 30,000行早 exists | 16,148.54 | 30.57 | 528.22× | 144,024 | 62,940 |
| 30,000行晚 first | 6,182.66 | 1,105.45 | 5.59× | 141,448 | 73,780 |
| 30,000行无匹配 exists | 3,954.81 | 747.69 | 5.29× | 140,436 | 73,856 |
| 宽树早 descendant first | 2,956.01 | 26.09 | 113.31× | 89,552 | 63,124 |
| 1,200层多段 descendant first | 9,728.05 | 387.16 | 25.13× | 137,648 | 48,572 |
| 2,500层单一子路径 first | 18,764.54 | 925.71 | 20.27× | 89,964 | 58,708 |
| 多段 descendant/union早 first | 8,833.61 | 47.84 | 184.64× | 137,668 | 52,572 |
| 30,000个完整纯值 | 12,171.08 | 1,232.12 | 9.88× | 232,208 | 82,164 |
| 1,000行内建 filter fallback | 288.58 | 298.01 | 0.97× | 55,724 | 56,920 |
| 1,000行注册函数 filter fallback | 500.70 | 530.68 | 0.94× | 57,980 | 58,236 |

各版本65/65进程逐场景实际验证正确。早 first 与 exists 在该特定宽输入约397× / 528×；晚匹配/无匹配仍明显减少路径开销，完整纯值约9.88×。RSS是整个运行时峰值，含输入构建及GC等，并非净算法堆。早停止基准的单进程时间很短，JIT/系统噪声会影响倍数，不是通用速度承诺。过滤 fallback 测得约3%/6%额外时间，刻意不改变其回调行为。

```sh
git worktree add --detach /tmp/moon-jsonpath-first-base f15a723
cp -R cmd/first_match_bench /tmp/moon-jsonpath-first-base/cmd/
(cd /tmp/moon-jsonpath-first-base && moon build --target js --release -j 1)
moon build --target js --release -j 1
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-first-base/_build/js/release/build/cmd/first_match_bench/first_match_bench.js \
  _build/js/release/build/cmd/first_match_bench/first_match_bench.js \
  --samples 5 --cases ordinary ordinary_exists wide_early wide_exists_early wide_late wide_absent descendant_early deep_multi deep_singular multi_union wide_values filter_fallback callback_fallback
```
