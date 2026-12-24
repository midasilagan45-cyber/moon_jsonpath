# 深层 JSON 遍历 / Traversing deep JSON documents

本页保留 49dd389 的专项实测。后续 I-Regexp、最新组合测试矩阵与当前限制见 [iregexp-robustness.md](iregexp-robustness.md)。

## 实现与边界 / Implementation and scope

旧版本先递归访问整个 descendant 子树，将每个访问点连同一份完整路径收集到数组，然后才应用选择器。对于一条深度为 (D) 的单链，即使最终没有命中，仍要保存 (1+2+\cdots+D=O(D^2)) 个路径段，还受调用栈深度限制。

新版本（相对于本地基线 **1c7d113**）采用显式 DFS 游标栈。每层只保存容器的下一处访问位置；路径数组在下行时 push、回退时 pop。访问当前节点后再按原来的数组顺序和对象迭代顺序访问孩子。每个节点内仍按选择器原顺序处理，保留重复结果，不进行排序或去重。只有命中时通过现有 `NormalizedPath::push_name/push_index` 快照路径。因此结果不会受之后路径回退的影响，公开结构、函数签名和调用方式均保持不变。

对于有限的、无环 JSON 树，设子树有 (V) 个访问点，遍历深度为 (D)，其起点路径长度为 (P)，选择器数为 (S)，产生的匹配路径长度之和为 (M)。不计选择器自身工作量，遍历为 (O(VS+M+P)) 时间及 (O(D+P)) 除结果外的辅助空间。选择器可能执行额外查询，结果仍按段物化；密集匹配时必须保留实际输出路径，无法消除 (M)。

JSON 结构相等比较也改为游标式迭代，数组按索引比较、对象按键查找而不依赖成员顺序，保持短路与 `Nothing` 规则。单元素容器无需悬挂兄弟节点，使用尾循环处理；多个子节点时保留尚未处理的游标，辅助空间不超过比较树深度。

The revised evaluator uses an explicit depth-first cursor stack and snapshots normalized paths only for selected nodes. This avoids storing all visited paths, preserves traversal and selector order (including duplicates), and keeps the existing public API. Structural equality also uses explicit frames with singleton tail-walking.

本改动仅覆盖**求值器 descendant 遍历与 JSON 结构比较**；不声称输入 JSON 解析器、查询文法分析、逻辑/函数嵌套、正则编译或最终结果序列化无限深度安全。无环、求值过程中不变更的 JSON 数据属于正常输入范围；通过可变宿主容器构造循环数据，或在自定义函数中修改被查询文档，不是 RFC JSON 树的正常工作负载，也未经支持。外部调用者应为未知/不可信的大文档与复杂查询设置自己的资源、深度及输出配额。

## 独立失败复现与验收 / Regression and compatibility

`deep_traversal_test.mbt` 从公开 API 构造输入，不依赖修改后的内部实现。将完全相同的八个测试复制到未修改的 1c7d113，运行 JS **debug** 时有两项真实失败（分别为 4,000 层稀疏 descendant 查询和 4,000 层结构相等比较，均为 RangeError: Maximum call stack size exceeded），另六项通过。新版本针对同一八项均通过。

新八项另覆盖 12,000 个元素的宽树、从非根起点执行 descendant、重复 selector 和多次 descendant、逆序切片、空容器、普通结构比较与键顺序。原有 28 项与固定 753 项独立标准集不变，结果如下：

| 后端 | 固定独立 CTS | 原有常规 | 新深层回归 | 总计 |
|---|---:|---:|---:|---:|
| JS | 753 | 28 | 8 | 789/789 |
| Wasm | 753 | 28 | 8 | 789/789 |
| Wasm-GC | 753 | 28 | 8 | 789/789 |
| Native | 753 | 28 | 8 | 789/789 |

`moon check --deny-warn`、`moon fmt --check`、`moon info`（原有公开接口文件不变）及原有 `moon run cmd/main` 演示入口通过。如何生成固定标准集参见 [validation.md](validation.md)。上述测试不是竞赛官方认证、得分或所有输入上的形式证明。

## Release 基准 / Reproducible release benchmark

同一 Linux x86_64 机器，MoonBit 0.1.20261218、moonc v1.0.0-rc3+59b6157b9，Node v24.24.0；同一基准程序、输入、查询次数与结果计数检查。用 JS release 构建，文档构造、解析查询和进程启动均不计入查询时间。每个版本每类独立启动 5 个 Node 进程，交替顺序；报告每次查询耗时的中位数，以及各进程**整体峰值 RSS**的中位数（含运行时、输入、结果和 GC，非算法独占堆大小）。未设置额外 JS 栈或堆参数。

特别说明：JS debug 确实复现栈溢出，而同一 4,000 层输入在此次 JS release 测量中旧版 5 次均可完成；两种运行模式不能混为一谈。

| 工作负载（每进程次数） | 旧版 µs/次 | 新版 µs/次 | 比值（旧/新） | 旧版 RSS KiB | 新版 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 中等混合树：100 条 30 层链（100 次） | 671.32 | 242.23 | 2.77× | 81,268 | 55,828 |
| 1,200 层链单命中（30 次） | 7,529.00 | 229.08 | 32.87× | 191,164 | 55,744 |
| 4,000 层链单命中（30 次） | 68,992.86 | 683.61 | 100.92× | 615,540 | 58,232 |
| 12,000 元素稀疏树（20 次） | 9,800.41 | 2,085.65 | 4.70× | 254,448 | 69,752 |
| 500 元素密集通配符（50 次） | 446.17 | 381.66 | 1.17× | 64,996 | 57,208 |
| 两条独立 1,000 层链结构相等（50 次） | 117.73 | 113.79 | 1.03× | 52,964 | 53,352 |

四千层链在此特定样本中约 100.9× 加速、整体峰值 RSS 降低约 90.5%；这是本次稀疏深层负载，不代表所有数据。密集匹配仍要保存真实输出路径。中等深度相等比较的耗时几乎不变、RSS 略有增加；这类小差异可能属于测量噪声，不宣称提速。全部 60 个 release 进程均通过各自结果计数检查。由于 JS JIT、GC、宿主噪声及其他后端差异，复现实测会有波动。

复现（在仓库内执行，需要 Git、MoonBit、Node 与 Linux Python3；把旧版放到新的空目录）：

```sh
git worktree add --detach /tmp/moon-jsonpath-traversal-base 1c7d113
cp -R cmd/traversal_bench /tmp/moon-jsonpath-traversal-base/cmd/
(cd /tmp/moon-jsonpath-traversal-base && moon build --target js --release)
moon build --target js --release
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-traversal-base/_build/js/release/build/cmd/traversal_bench/traversal_bench.js \
  _build/js/release/build/cmd/traversal_bench/traversal_bench.js --samples 5
```

如需单次试用 benchmark：`JSONPATH_BENCH_CASE=deep moon run --target js --release cmd/traversal_bench`。其 JSON 文档由程序直接构造，故不把 JSON 解析或文档生成性能误算成遍历性能。
