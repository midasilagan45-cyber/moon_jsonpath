# I-Regexp 深分组解析与编译 / Deep group parsing and compilation

本页保留 c980455 历史验收；后续 JSONPath 自身逻辑/过滤/函数与最新1255项矩阵见 [jsonpath-filter-depth.md](jsonpath-filter-depth.md)。

本轮在已通过四后端 953/953 的本地基线 3522c33 上，针对已独立复现的 **4,000 层合法括号导致 JS RangeError**。不仅修 parser，也区分并修复深 AST 编译的另一个调用栈问题。

## 算法与语义 / Design

**解析。** 旧 recursive descent 经由 parse_atom、parse_alternation、parse_sequence 与 parse_quantified 进入每层括号。新版按 token stream 保留显式 GroupFrame 栈：遇左括号保存当前帧及 Unicode 标量位置，遇右括号结束当前序列/交替分支，恢复父帧，再解析原位置最多一个量词。遇竖线提交本分支；收到输入尾部未闭合则报告最内层仍开放的分组位置。帧按需分配多元素 Seq 和分支数组，单元素和空序列直接返回对应表达式。**不扁平化 AST，不改已有 Seq/Alt/Repeat 的嵌套结构**。字符类、转义、数值范围继续使用原逻辑。输入长度 P、分组深度 D，活跃深度使用显式堆栈；输入字符、AST 与分组帧整体仍需 O(P) 空间（帧最多 O(D)）。

**编译。** 旧 builder 递归编译 AST，即使程序直接构造 AST 完全跳过 parser，4,000 层确切量词或序列仍失败。新版两层显式循环：下行访问一个子表达式、回退恢复序列/交替/重复的 continuation frame，处理未完成的兄弟或复制。帧只保存父表达式、当前索引、此前片段及所需出口；确切单次量词无额外 NFA 状态，直接尾循环进入子结构。不为每次访问额外分配 Visit/Yield action 对象。

Thompson 状态分配与链接遵循原有顺序，有限可选和无限尾部在编译子节点前建立出口；分支 join 先于分支建立。200,000实际状态预算、单量词数值1,000上限与错误诊断保持[前轮资源政策](iregexp-robustness.md)，不额外拒绝深合法分组。编译帧空间与活跃 AST 深度相关，自动机状态空间仍受预检限额；编译工作还取决于实际访问的 AST 与量词展开，不能保证所有输入固定耗时。

现有公开 AST、Regex、JSONPath API 与公开接口声明不变；未改上一轮 epoch、epsilon 闭包及字符类匹配实现。参考 [RFC 9485 §3](https://www.rfc-editor.org/rfc/rfc9485.html#section-3) 的括号、交替、序列、量词文法。

## 先冻结，后修复 / Before and after

在未修改的3522c33先实际运行三组冻结回归：
- 7 项公开正则 API：2/7 通过，5 项深层有效表达式或深 malformed 预期诊断实际 RangeError。
- 2 项程序直接构造 4,000 层 AST 的编译白盒：0/2，均真实编译器栈溢出，与 parser 无关。
- 1 项真实 JSONPath match/search 入口的4,000层 Unicode 正则：0/1，实际 RangeError。

同一冻结文件在最终实现10/10；额外两个后置压力测试覆盖 **20,000 层纯分组、8,000 层真实 Seq AST**，四后端均通过。

### 新独立 holdout

固定种子的 `tools/make_nesting_holdout.py`（Python 3.12 stdlib）生成100个正则，以独立语法组合给出 AST 结构，用单独的 Python Thompson 实现给出完整状态顺序、转移目标指纹，以 Python re 共通子集给出100×20×2 = 4,000个 full-match/search断言（dot的CR/LF规则显式修正）。另有100个 AST、100个状态指纹断言；构造90项**确切错误类型、消息和 Unicode 标量位置**断言。合计4,290断言、109测试组。同一旧版和最终新版JS均109/109，选定模式的 AST、状态图、匹配和诊断约定完全一致。这不是所有输入上形式化等价证明或官方认证。

| 后端 | 上一轮全部 | 新冻结回归 | 新压力 | 新 holdout | 合计 |
|---|---:|---:|---:|---:|---:|
| JS | 953 | 10 | 2 | 109 | 1074/1074 |
| Wasm | 953 | 10 | 2 | 109 | 1074/1074 |
| Wasm-GC | 953 | 10 | 2 | 109 | 1074/1074 |
| Native | 953 | 10 | 2 | 109 | 1074/1074 |

上一轮953已含固定CTS753及旧生成holdout153。三个生成数据文件都未生成时常规测试59项。严格 check、fmt、moon info（公开声明不变）、原演示入口实跑成功。

### 范围和限制

20,000层纯括号、8,000层真实AST是**实际测试范围**，不是无限深度保证。输入创建、AST 的外部派生 Eq/Debug/序列化/释放、宿主内存限制、超长字符类及表达式总资源、JSONPath 自己的语法与 JSON 文档解析是独立约束。深 AST 测试逐层访问公开 Expr，不用可能递归的外部派生 Debug/Eq。200,000状态预算仅防过大展开，不自动约束总括号长度、AST 或运行时间；不可信输入仍需应用资源配额。合法分组不因深度被本轮新增规则拒绝。JSONPath filter 自身括号文法不在本轮 I-Regexp 改动范围。

## 复现 / Reproduce

```sh
# 先参见 validation.md 生成钉住的753项 CTS。
python3 tools/make_regex_holdout.py
python3 tools/make_nesting_holdout.py
moon fmt
moon check --deny-warn
for target in js wasm wasm-gc native; do
  moon test --target "$target" || break
done
# 生成数据全部存在时1074/1074；不生成时59/59。
moon run cmd/main
```

生成测试不入库，源码、固定种子、独立 oracle 和正式回归随项目。

## 性能 / Performance

同一 Linux x86_64、Node 24.24、MoonBit 0.1.20261218 / moonc v1.0.0-rc3+59b6157b9 JS release。用完全相同的 benchmark 源分别构建父版本和最终候选、交替运行，每负载每版本5个独立进程。输入构造和进程启动不计，本轮 `cmd/nesting_bench` **计入模式解析、预算预检、编译及两次实际匹配**（一个应命中、一个应不命中），每次核验结果。时间和整进程峰值 RSS 均取成功样本中位数，失败进程不伪造计时。

| 工作负载（每进程次数） | 旧成功/总 | 新成功/总 | 旧 µs/次 | 新 µs/次 | 旧RSS KiB | 新RSS KiB |
|---|---:|---:|---:|---:|---:|---:|
| 普通复合模式（20,000次） | 5/5 | 5/5 | 2.97 | 4.12 | 58,084 | 59,252 |
| 600层纯分组（300次） | 5/5 | 5/5 | 76.32 | 52.35 | 49,768 | 50,288 |
| 300层实际Seq（200次） | 5/5 | 5/5 | 127.83 | 128.57 | 58,096 | 61,892 |
| 4,000层纯分组（50次） | 0/5 | 5/5 | 失败 | 297.12 | — | 53,684 |
| 4,000层实际Seq（15次） | 0/5 | 5/5 | 失败 | 2,060.79 | — | 64,428 |
| 4,000层确切重复（50次） | 0/5 | 5/5 | 失败 | 815.82 | — | 68,188 |
| 4,000层交替（30次） | 0/5 | 5/5 | 失败 | 2,425.09 | — | 87,620 |

四种4000层旧 release 20个进程全部 RangeError，新20/20完成计数核验；新的35/35编译+匹配进程通过。普通含编译样本每次增加约1.16 µs（约39%），600层纯组改善、300层深Seq基本持平。初版显式帧原型普通约5.07 µs，采用惰性 singleton 序列和双循环后约4.12 µs。不同独立批次会有 JIT/GC/宿主负载波动，不能将两个批次差异当作精确加速倍数。

### 上一轮 matcher 性能回归检查

保持原 `cmd/iregexp_bench` 编译不计入时间的5类入口，5个独立进程中位数：

| 负载 | 旧 µs/次 | 新 µs/次 | 旧RSS KiB | 新RSS KiB |
|---|---:|---:|---:|---:|
| 10,000字符稀疏匹配 | 1,355.26 | 1,497.16 | 48,396 | 50,924 |
| 6,000字符无命中 | 350.32 | 243.34 | 46,992 | 48,496 |
| 64段可空密集前沿 | 70.55 | 79.20 | 46,400 | 46,188 |
| 短标题 | 5.64 | 5.30 | 49,828 | 50,792 |
| Unicode | 4.11 | 4.17 | 50,316 | 51,028 |

50/50进程真实计数正确。matcher代码未改，独立图指纹证实选定模式状态布局一致。实测有正负波动：稀疏长序列和密集前沿中位数较旧版约10%/12%增加，search miss约31%减少，短样本基本相近。保留上一轮避免逐字符全状态清零的算法收益，不声称每次执行速度完全不变。

```sh
git worktree add --detach /tmp/moon-jsonpath-nesting-base 3522c33
cp -R cmd/nesting_bench /tmp/moon-jsonpath-nesting-base/cmd/
(cd /tmp/moon-jsonpath-nesting-base && moon build --target js --release)
moon build --target js --release
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-nesting-base/_build/js/release/build/cmd/nesting_bench/nesting_bench.js \
  _build/js/release/build/cmd/nesting_bench/nesting_bench.js \
  --samples 5 --cases ordinary moderate_groups moderate_seq deep_groups deep_seq deep_repeat deep_alt
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-nesting-base/_build/js/release/build/cmd/iregexp_bench/iregexp_bench.js \
  _build/js/release/build/cmd/iregexp_bench/iregexp_bench.js \
  --samples 5 --cases literal_sequence search_miss dense short_mixed unicode
```
