# I-Regexp 闭包、资源与语法 / I-Regexp robustness

本页是3522c33历史验证。下述4,000层括号解析缺陷在后续版本修复，最新解析/编译、压力测试、完整1074项矩阵与当前边界见 [iregexp-nesting.md](iregexp-nesting.md)。

## 实证问题与修复

本改动在已通过四后端 789 项测试的本地基线 `49dd389` 上进行，未更改旧标准集或测试期望。

1. **显式 epsilon 闭包。** 一条含 12,001 个简单分支的 alternation 将旧 Thompson 构造连接为左结合 Split 树。旧 JS debug 运行时在非尾递归的 `add_state` 实际抛出 RangeError。新实现沿单条 epsilon 边循环、将未处理的分支存入显式 worklist，在访问标记去重后继续，保持接受语言，不再依赖宿主递归栈的深度。重复可空分支及 epsilon 环仍须标记去重。
2. **活动状态标记与列表复用。** 旧实现每消费一个 Unicode 标量都分配并清零整个编译状态数组，即使只有一个状态活跃。新版为每次匹配独立分配一个记代数的标记数组，并交换两个活动列表；在每一步只增加代数，无须全数组清零（代数回绕前显式清除）。布尔接受规则、子串边界重启、空串匹配和重复使用同一已编译 Regex 保持不变。令 (M) 为编译状态数，(A_t) 为第 (t) 步实际访问的状态数；除字符类自身检查外，新算法的初始化与求值开销为 (O(M+\sum_t A_t))，最坏的密集前沿仍可能是 (O(MN))。辅助空间 (O(M))，不同匹配调用各自管理 scratch。
3. **乘积型范围量词资源控制。** 基线限制每个数值不超过 1,000，却不限制组合展开，例如 `(a{500}){500}` 的语法合法，会实际展开 500,000 个状态。新版在分配自动机前按 AST 的复制权重计算状态数，验证不超过 **200,000**。单个状态数乘法采用 Int64 并在继续扩张前检测阈值；不实际展开重复子树作预估。`(...){0}` 只产生空匹配，不会为从未使用的内层分配状态。该限制属于 [RFC 9485 §8](https://www.rfc-editor.org/rfc/rfc9485.html#section-8) 允许的实现资源策略，不是额外的正则语法规则。
4. **字符类裸短横文法。** [RFC 9485 §3 的 Figure 1](https://www.rfc-editor.org/rfc/rfc9485.html#section-3) 中，裸 `-` 是首尾的特例或范围分隔符，而不是范围端点。旧版例如错误接受 `[a-b-c]`、`[\\p{L}-z]`。新版拒绝不合法的短横位置，同时保留 `[-a-z]`、`[a-z-]`、`[a\\-b]`、`[--]` 等合法形式；可以使用转义短横作为范围端点。

### 兼容的错误处理

直接 I-Regexp 的 `parse`、`compile`、`full_match`、`search` 及公开 AST、Regex API 未增加或修改签名/枚举。为避免破坏对 `RegexError` 的已有穷尽匹配，沿用 `InvalidQuantifier` 携带诊断的既有形式，资源拒绝的消息统一以 `implementation resource limit:` 开头。

- `parse("a{1001}")`：单量词已经存在的 1,000 上限，属于资源限制。
- `parse("(a{500}){500}")`：合法语法，解析成功；直接调用 `compile` 得到扩张 NFA 预算拒绝，而不是普通 non-match。扩张阶段无源位置，因此错误位置使用 0。
- `parse("a{9,2}")`：真正不成立的范围，诊断不带资源前缀。
- 预算边界经白盒实际验证恰好 200,000 状态仍可构建；超过则在分配自动机之前拒绝。

原有 JSONPath 内置 `match()` / `search()` 封装对 I-Regexp 错误统一返回 false，此次保持既有非抛错 API 的行为。若应用必须区分模式资源拒绝与普通匹配失败，应先用直接 I-Regexp 的 compile API 验证模式并处理错误；不能将包装层遇资源拒绝时的 false 理解为对有效模式语言的一般判定。

## 先冻结故障，再验收

`iregexp/robustness_test.mbt` 七项回归先在完全未修改的 `49dd389` JS debug 上运行，4/7 通过，三项失败（非尾递归长 alternation 的 RangeError、非法短横、未实施新资源预算）。最后一项是明确选择的工程防护政策，不是标准语法失败。另四项白盒测试验证精确 state 预算、重复组合状态数、错误类别区分、代数回绕清理。

独立 holdout 由 `tools/make_regex_holdout.py` 固定种子生成：120 个共通正则文法模式 × 28 个文本 × full/search 两种语义＝6,720 个匹配断言，使用 Python 标准库 re 作为外部独立判定（I-Regexp 点号的 CR/LF 规则显式变换）。另外对六种字符类 token 的长度 1..4 全组合，独立语法 DP 与范围顺序给出 1,554 个判断。共 153 个测试组；旧 JS 136/153，仅字符类部分有失败；新四后端全部通过。该合成 holdout 只覆盖选定语言子集，而非 RFC 9485 完整第三方认证。

| 后端 | 之前全部 | 新正式回归 | 独立 holdout | 合计 |
|---|---:|---:|---:|---:|
| JS | 789 | 11 | 153 | 953/953 |
| Wasm | 789 | 11 | 153 | 953/953 |
| Wasm-GC | 789 | 11 | 153 | 953/953 |
| Native | 789 | 11 | 153 | 953/953 |

不生成独立 CTS 与 holdout 时，正式常规测试为 47 项。生成文件不提交仓库；算法源码、固定生成器、测试和原有许可随项目分发。公开 API 声明由 `moon info` 复查无变更；严格编译、格式、原演示入口实跑通过。

### 未覆盖边界

不声称正则编译、查询/JSON 解析与求值全部实现无限深度安全：例如 **4,000 层纯圆括号嵌套的有效 I-Regexp**，旧版与这次候选的 JS debug 语法解析均真实 RangeError；这在本轮仍是另一个待解决的 parser 调用栈问题（后续版本已修复，见页首链接），与本次修复的宽 alternation epsilon 闭包不是同一故障。预算检查发生在 AST 产生之后，并不约束 AST 解析、输入文本长度、类项总数、表达式深度、JSONPath 包装层和其余总资源。因此对于不可信数据仍需宿主的长度、深度、时间与输出配额。不把通过的离线测试当成赛方分/完整安全保证。

## 复现方法

```sh
# 先按 validation.md 生成固定版本的 753 项 CTS，再生成独立 holdout。
python3 tools/make_regex_holdout.py
moon fmt
moon check --deny-warn
for target in js wasm wasm-gc native; do
  moon test --target "$target" || break
done
# 每个目标 953/953（没有生成 CTS/holdout 时为 47/47）
moon run cmd/main
```

## 同机 JS release 性能基准

同一确定性入口 `cmd/iregexp_bench/`，模式编译和输入生成不计入计时；每次验证匹配结果及成功总数。基线 `49dd389` 与候选交替运行，各工作负载每版本 5 个独立 Node 进程（Linux x86_64、Node 24.24、MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9）。表中时间与进程峰值 RSS 均取 5 个测量的中位数，不把整体 RSS 当作算法净堆内存。

| 工作负载（每进程次数） | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 10,000 字符唯一活跃路线（3次） | 449,177.71 | 877.95 | 511.62× | 51,940 | 47,584 |
| 6,000 字符无命中搜索（12次） | 7,869.35 | 178.76 | 44.02× | 47,404 | 45,548 |
| 64 段可空密集前沿（200次） | 88.80 | 56.38 | 1.57× | 47,300 | 45,276 |
| 普通标题未命中（10,000次） | 5.95 | 4.11 | 1.45× | 49,368 | 48,188 |
| Unicode 类别与 emoji（10,000次） | 2.68 | 2.09 | 1.29× | 50,152 | 49,836 |

所有 50 个进程结果计数均正确。最大差异来自原先每字符清零数万个状态的稀疏输入，并不是对全部正则或其他后端的通用预测；短输入和密集前沿改善更有限。编译预算检查耗时不在以上计时区间。

```sh
git worktree add --detach /tmp/moon-jsonpath-regex-base 49dd389
cp -R cmd/iregexp_bench /tmp/moon-jsonpath-regex-base/cmd/
(cd /tmp/moon-jsonpath-regex-base && moon build --target js --release)
moon build --target js --release
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-regex-base/_build/js/release/build/cmd/iregexp_bench/iregexp_bench.js \
  _build/js/release/build/cmd/iregexp_bench/iregexp_bench.js \
  --samples 5 --cases literal_sequence search_miss dense short_mixed unicode
```
