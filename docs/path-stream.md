# 私有单轨迹的规范化路径求值 / Streaming normalized path production

本页保留 370520d 第八轮验收；此后混合 query 也可在严格完成 filter 屏障之后复用纯段路径流，见 [有序回调屏障](mixed-filter-barriers.md)。随后过滤器存在性/实际实参归约（最新2149项目矩阵）见 [filter-reduction.md](filter-reduction.md)。本轮直接基于 a293a1ba920c22b7b2bef155f4733e540da32454。此前的纯值流避免了不需要的路径，但 `Query::eval` 和 `eval_paths` 等真实带路径入口仍按段物化中间 Node，每一段借由 `NormalizedPath::push_name/push_index` 复制整个前缀。一个 4,000 层单链具有 1+2+…+4000 次累计段复制；中间 descendant 选出的完整路径也可能在后续段全部或大部分丢弃。旧版这些查询结果本来正确，本轮是可复现的性能与空间优化。

## 原理 / Algorithm

只对没有 Filter selector 的多段查询启用路径游标。与纯值流相同，各段分别产生保序有序列表；列表串接可结合，无回调、只读有限 JSON 树时，可以依次走完每个中间输出的剩余段，获得与逐段完整物化相同的最终有序多重集。对象成员仍用原迭代顺序，不新增 RFC 跨实现对象顺序承诺。

- 一个私有可变 `Array[PathSegment]` 表示当前轨迹。每个待恢复段只记 selector 位置、当前访问点和前缀长度，descendant 段另保留原显式 DFS 游标栈。没有递归调用栈依赖。
- 单一子 Name/Index 直接尾走，归一化负索引并追加实际键/索引，不复制既有前缀。多 selector 按原顺序逐一输出；Wildcard 与 Descendant 使用共享容器游标，Slice 使用原 Int64 slice plan。Descendant 仍先处理当前节点的所有 selector，再按原 DFS 顺序走其孩子。
- 一个段向下产出时，下一段以该结果轨迹为前缀。后续段只追加或回退自身增加的后缀；前面段尚未消费的访问点前缀不变。恢复前面段时，按其保存的 visit depth 截去后缀，再取下一子项。耗尽一个 descendant 的容器时回退一层，不越过它的 base depth。这是每次恢复的前缀不变式。
- 仅在最终输出时复制完整轨迹；若没有任何待恢复段，可以直接转移私有轨迹的所有权。每个公开 Node 的 `NormalizedPath.segments` 仍是独立数组，包括同路径的重复命中。公开 PathSegment、NormalizedPath、Node、所有方法及现有 Eq/Debug/Show 实现均未修改。

设最大轨迹容量为 T、活跃的可恢复段数为 A，每个活跃 descendant 游标栈的最大保留容量为 Dᵢ，最终匹配路径段数之和为 M。除文档/AST/结果外，辅助空间为 O(T + A + ΣDᵢ)，与历史中间结果数无关；动态数组可能暂时保留未覆盖槽，仍计入各自最大容量。选择所需的遍历、真实重复查询工作量以及最终 O(M) 路径输出不可消除。走单链、仅一个最终结果时，逐段复制的二次开销变为一次追加轨迹。不保证所有查询的访问量、结果数量或输出字符串成本受小常数限制。

## 保守启用与回调 / Conservative admission and callbacks

- 根、单段查询已有直接的最终路径生成，无需启用。任何含 filter 的查询自身继续按段完整求值，保留原调用顺序和短路行为。
- 实测浅层大扇出（双通配/逆切片）全量输出主要耗在最终结果，而游标会引入每次 selection 的递进开销。对 **不含 descendant、至多 8 段且最终不是单一 Name/Index** 的浅层 child-only 查询，保留原直接循环。这是保守的性能选择，不是语法限制，任何有效输入都仍正常求值。
- 过滤器中的纯多段子查询也可以复用路径流，但在直接 evaluator 和深层 continuation scheduler 都必须完整生成 Node 数组后，才调用/继续其消费者。短 child-only 参数（最多三段）保持原直接路径；单段甚至不调用策略扫描。其他候选仍经过相同的浅层密集门限与无 filter 检查。保留外部注册函数的查找顺序、参数次序、回调次数、真实路径数组、对象引用以及不同回调之间可观察的文档修改。未改变含过滤的逐段遍历，不将用户可能覆写的函数假定为纯函数，也不做首匹配提前退出。
- `eval_values` 的纯值快速路径、`query_first`、`exists` 及 I-Regexp 编译资源政策不变。

English summary: The pure path stream stores one private traversal trail, plus explicit cursors for unfinished stages; it snapshots the public path only for final nodes. Ordered flatMap composition preserves existing list order and duplicates. Shallow dense child-only fan-out, single segments, short child-only filter arguments, and filter-containing queries retain the original direct path. A pure filter argument is completely evaluated before the custom function sees it, including under the nested scheduler. There are no new runtime dependencies, shared global state, public representation changes, or additional resource claims.

## 独立验收 / Verification

冻结公开路径回归 6 项及后续纯子查询回归 2 项，真实父版与候选均 8/8：包含 4,000 层负索引实际路径、1,500 层分支失败回退、两 descendant/union/负切片组合、路径数组独立性和 Unicode 转义、直接及 80 层强制 continuation 回调中的绝对/相对路径与数组 mutation，回调之间真实文档修改。另 1 项私有策略白盒确认实际回退及加速路径门限。

`tools/make_path_stream_holdout.py` 使用既有独立 Python 有序列表 oracle、新固定种子 2026122508 和不同的随机深链、异构兄弟、多段 descendant/slice/union 数据，预先生成 280 组、5,287 实际匹配节点。每组逐一同时核对完整有序规范化路径、`eval_paths`、完整有序值、公开 PathSegment 数组，共 1,120 断言。相同冻结生成文件在父版 JS 280/280；候选在所有四后端全部通过。生成数据不入库。

| 后端 | 前轮 | 新公开回归 | 策略白盒 | 新独立组 | 合计 |
|---|---:|---:|---:|---:|---:|
| JS | 1611 | 8 | 1 | 280 | **1900/1900** |
| Wasm | 1611 | 8 | 1 | 280 | **1900/1900** |
| Wasm-GC | 1611 | 8 | 1 | 280 | **1900/1900** |
| Native | 1611 | 8 | 1 | 280 | **1900/1900** |


无额外生成数据时常规125项。原有测试未删减；严格 check/fmt、两份原公开接口文件、原 CLI 演示均通过。上述是本地工程验收而非赛事官方认证、得分或所有输入的证明。

## 同源 release 实测 / Same-source release measurements

Linux x86_64、MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9、Node 24.24，同一主机和同一固定 CPU（Linux taskset）执行同一冻结源，旧新每场景各5个独立进程，顺序交替。输入构造、AST 解析、进程启动和预热不计，计时包含实际求值与该场景的结果核验。完整路径列表先逐项核验；计时每次检查数量、首尾路径（普通路径场景实际生成路径字符串）；回调场景逐次检查调用次数、NodesType 实值和完整有序路径。RSS是进程整体峰值的中位数，非算法独占内存。

| 场景 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 普通具体路径 | 2.45 | 2.08 | 1.18× | 55,888 | 55,764 |
| 普通联合重复 | 3.39 | 3.16 | 1.07× | 55,764 | 57,068 |
| 普通 eval_paths | 3.03 | 3.24 | 0.94× | 55,728 | 56,448 |
| 4,000层具体路径 | 45,003.51 | 837.35 | 53.75× | 86,736 | 59,612 |
| 4,000层多段 descendant 稀疏 | 156,823.77 | 955.02 | 164.21× | 630,604 | 58,036 |
| 4,000层单 descendant（旧路径） | 520.38 | 855.60 | 0.61× | 57,440 | 57,232 |
| 5,000行 35层深宽全量 | 55,067.94 | 26,128.68 | 2.11× | 242,184 | 157,376 |
| 10,000行 20层深宽稀疏 | 85,164.54 | 29,375.79 | 2.90× | 358,440 | 142,024 |
| 30,000行宽全量 | 12,797.64 | 4,779.28 | 2.68× | 252,028 | 137,952 |
| 30,000行宽稀疏 | 5,475.10 | 1,416.38 | 3.87× | 161,256 | 89,204 |
| 多段 descendant/union | 35,148.97 | 13,985.85 | 2.51× | 245,372 | 145,724 |
| 1,000行自定义filter回退 | 1,037.35 | 1,029.89 | 1.01× | 57,908 | 57,256 |
| 3,500层纯回调参数 | 170,078.63 | 3,260.46 | 52.16× | 460,604 | 57,216 |
| 3,500层纯回调参数/80层强制调度 | 113,588.15 | 3,283.29 | 34.60× | 556,956 | 58,500 |
| 普通短纯回调参数（旧路径） | 4.59 | 4.73 | 0.97× | 59,548 | 59,376 |
| 密集双通配60,000输出（旧路径） | 9,931.05 | 9,700.11 | 1.02× | 318,460 | 289,720 |
| 密集逆切片60,000输出（旧路径） | 12,131.87 | 13,588.82 | 0.89× | 287,840 | 286,260 |
| 密集双descendant 40,000输出 | 20,721.95 | 12,974.26 | 1.60× | 345,308 | 292,720 |
| 1,200层深密descendant | 13,173.65 | 1,740.51 | 7.57× | 208,236 | 215,188 |


19场景双方各95/95进程均完成核验。固定CPU的 4,000 层具体路径约53.75×；4,000层多段稀疏 descendant 的此轮样本约164×（RSS约92%下降），此前未固定CPU的独立复测约72×；负载、JIT、GC及单机争用造成数值波动，不取最大倍数作为所有输入承诺。深宽、宽稀疏及纯深回调参数均有实质改善。密集完整输出仍保留全部最终路径。

初始不设密集门限的原型在双通配/逆切片短基准约24%/33%退化，短回调参数约20%退化；据此弃用该原型及无稳定收益的末段bulk原型，采用上述保守回退。固定CPU密集最终表使用12次预热与4倍计时次数的持续基准，完整检查在独立函数内完成，避免完整验收结果在计时作用域里存活。双通配近原；逆切片本轮约12%额外时间而上一同源持续复验约14%更快，原直接 evaluator 编译后的 JS 函数体逐字节相同，不声称短基准波动全部消失。单段 descendant 的短样本也有明显波动，进一步长预热复核如下。

| 持续复核（预热15次或20,000次） | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 普通 eval_paths | 1.06 | 1.20 | 0.88× | 56,280 | 56,804 |
| 4,000层单 descendant（旧路径） | 398.87 | 371.48 | 1.07× | 66,188 | 67,032 |
| 1,000行自定义filter回退 | 657.75 | 514.97 | 1.28× | 82,944 | 83,028 |
| 普通短纯回调参数（旧路径） | 1.45 | 1.21 | 1.20× | 57,672 | 58,224 |


持续复核双方各20/20通过实际核验，采用同一冻结生成文档与查询；过滤场景测完整路径字符串而非仅 Node，避免把不同输出成本误报为同一基准。单段 descendant、过滤回退及短纯回调参数未表现出持续退化；普通两结果路径字符串样本约0.15µs（14%）额外时间，不能承诺每个普通查询都更快。整体收益主要来自深或宽的中间路径消除，而不是为每一个小查询追求微小倍数。

## 复现 / Reproduce

固定753项社区CTS，详见 [validation.md](validation.md)。本轮无新外部运行时依赖。生成其余六套独立离线测试集：
```sh
python3 tools/make_regex_holdout.py
python3 tools/make_nesting_holdout.py
python3 tools/make_filter_holdout.py
python3 tools/make_first_match_holdout.py
python3 tools/make_regex_cache_holdout.py
python3 tools/make_path_stream_holdout.py
moon fmt
moon check --deny-warn -j 1
for target in js wasm wasm-gc native; do
  moon test --target "$target" -j 1 || break
done
moon run cmd/main
```


从同一冻结基准源构建父版与当前版；按主机实际 CPU 选择 taskset 核号（无 taskset 可省略，但与固定CPU数值不可直接比较）。早期短密集基准随仓库保留用于复查，最终表使用 sustained 入口：
```sh
git worktree add --detach /tmp/moon-jsonpath-path-base a293a1ba920c22b7b2bef155f4733e540da32454
for d in path_bench path_filter_bench path_density_bench path_density_sustained_bench path_short_sustained_bench; do
  cp -R "cmd/$d" /tmp/moon-jsonpath-path-base/cmd/
done
(cd /tmp/moon-jsonpath-path-base && moon build --target js --release -j 1)
moon build --target js --release -j 1
BASE=/tmp/moon-jsonpath-path-base/_build/js/release/build/cmd
NEW=_build/js/release/build/cmd
CPU=0  # replace with an available CPU on your machine
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py   "$BASE/path_bench/path_bench.js" "$NEW/path_bench/path_bench.js" --samples 5   --cases ordinary ordinary_union ordinary_paths deep_singular deep_desc_pruned deep_desc_single nested_wide nested_sparse wide_dense wide_sparse mixed_desc filtered
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py   "$BASE/path_filter_bench/path_filter_bench.js" "$NEW/path_filter_bench/path_filter_bench.js" --samples 5   --cases filter_arg_deep filter_arg_forced filter_arg_ordinary
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py   "$BASE/path_density_sustained_bench/path_density_sustained_bench.js" "$NEW/path_density_sustained_bench/path_density_sustained_bench.js" --samples 5   --cases dense_twostage dense_slice dense_desc dense_deep
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py   "$BASE/path_short_sustained_bench/path_short_sustained_bench.js" "$NEW/path_short_sustained_bench/path_short_sustained_bench.js" --samples 5   --cases ordinary_paths deep_desc_single filtered filter_arg_ordinary
```

合法有限无环的 JSON 树、正常只读求值范围内可使用；未知输入仍应由调用方设置深度、时间与输出配额，宿主循环对象、并发变更、极端 AST/结果/JSON 序列化不是本轮无限资源保证。
