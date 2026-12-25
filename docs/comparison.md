# RFC 9535 Unicode 比较修正与结构比较 / Unicode scalar ordering and structural comparison

本轮直接基于 cab6a9b6df11d8be77d0575b2c5eeca90549036b（此前已通过2149项）。在当前 MoonBit SDK 中 String 的 Compare 实现是**UTF-16 code unit 短词典序（shortlex，先长度后单元）**，普通 lexical_compare 也仍按 UTF-16 code units。RFC 9535 §2.3.5.2.2 要求的是 Unicode scalar values 的词典序。原 `cmp_lt` 使用 `a < b`，在普通 ASCII 都可能给错结果。

## 实际失败 / Actual failures

不是仅由规格推断。先冻结公开正常查询测试，再在真实父版 JS、Wasm、Wasm-GC、Native 分别运行：

| 公开反例 | RFC 预期 | 父版实测 |
|---|---|---|
| `"z" < "aa"` | false | 错误 |
| `"\u{E000}a" < "\u{10000}"`（同为2个UTF16单元） | true | 错误 |
| `"e\u{0301}" < "é"`（不做Unicode规范化） | true | 错误 |

四后端同一冻结9项分别6通过3失败。先前只用一个 U+E000 和一个 U+10000 的测试碰巧因短词典序长度1/2得到正确答案，不能证明同UTF16长度或反长度的词典序正确。新独立 Python Unicode scalar/JSON oracle 328组父版JS仅143通过、185失败；185个失败全部属于Unicode排序组，120个混合结构比较组原来均通过。两个后续长前缀边界冻结组父版JS也分别失败。原 length 的标量计数、原有 3,600 层递归结构比较、Nothing/Null/数字和回调顺序在早期冻结测试中原本正确。本轮不把这些正确实现冒称修复bug。

## 标量词典序的实现 / Scalar lexicographic proof

合法 Unicode scalar 的 UTF-16 编码唯一。先找两个字符串的第一个不同 code unit（无差别则按实际前缀结束位置决定较短者）。对于**合法**UTF-16：

- 若不同处都是普通 BMP 单元，原始单元顺序与标量顺序一致；
- 若都是两对不同的前导代理项，或前一前导代理项相同而低位代理项不同，单元顺序也与对应补充标量顺序一致；
- 若只有一方是有效的前导+尾随代理对，另一方是 BMP 标量，代理对代表不小于 U+10000 的标量，应大于每个 BMP 标量（包括 U+E000…U+FFFF），不按其前导单元的数值误排；
- 共有前缀结束时，合法短字符串必然在标量边界。保持原词典序的前缀规则，不规范化 Unicode、不按语言区域、不按字素/字符显示宽度排序。

`scalar_string_compare` 的前8个单元和最终不等块直接比较，首差仅加载一次。长的等前缀使用512个单元的安全相等块跳过，并提供长短前缀的整体相等检查。Native/Wasm/Wasm-GC 使用 SDK `range_equal` 无复制单元比较；JS 在 `get_view` 确认双方均位于合法标量边界时，利用宿主 substring/字符串相等。边界落在代理对内则使用 SDK 单元 range_equal，**不构造非法 StringView**。一次早期原型误用 exact_view 截断代理对，新冻结测试真实panic；原型被正式弃用并保留失败证据。最终还覆盖短字符串长度正好切到另一字符串代理对的边界。

某些 JS 宿主 substring 可能分配临时字符串：块比较每个 view 最多512单元；全短前缀检查可能有一个不超过较短输入的临时字符串，无全局/跨查询保留，也不复制JSON或路径。Native等非JS实现使用相等范围，不构造该临时子串。合法序比较需要检查真实前缀，旧错误的长度优先原可直接结束，不能要求所有恰巧符合旧顺序的长前缀都保持旧的错误捷径成本。非法宿主UTF-16非RFC输入，代码不冒称其标量语义；有效前导代理对才按补充标量重排，以避免把裸代理项假定为合法标量。

`<=` / `>=` 现在对同类型数值或字符串只一次序比较，不先比较再走第二次相等。数值仍用原 IEEE Double 比较，等价于小于或相等的原行为；对非可序类型（包括 Missing/Nothing、Null、布尔、数组、对象）仍严格按照相等规则决定。操作数的求值先后与真实用户回调逻辑无改动。

## 结构相等与 length / Measured optimization, not a new semantic change

顶层 `cmp_eq` 直接匹配相同类型标量，不需要创建 pending DFS 数组；`scalar_json_equal` 用于容器标量兄弟。宽数组/对象的悬挂游标成批比较连续标量兄弟，仅当遇到真正嵌套的对应容器时将该对交回既有显式 DFS；仍按原数组索引及对象键查找，任意不等立即返回。单链容器仍尾走；没有共享引用恒等捷径、hash近似或缓存，数值、相等/不等和对象键顺序原义不变。辅助栈仍只随真实嵌套深度，不因宽容器创建全部待比较对子。

原 length 遍历 Char，合法输入本来正确。JS保留原直接 Char 循环（候选 SDK 路径的某次长 ASCII 测量有回退）；其他后端复用 SDK `char_length()`，仍计 Unicode 标量（不是 UTF16单元、UTF8字节、字素或显示宽度）。SDK 在当前native/wasm有长输入优化（包含 SIMD 实现）；实际性能仅报告本轮同源JS/native测量。null/非字符串等、对象/数组 length、默认函数覆盖与运行期签名不改。

English: Use the first unequal UTF-16 unit and valid surrogate-pair status to determine the first unequal Unicode scalar; an exact shared unit prefix may be skipped safely, even if a block boundary cuts a surrogate pair. The JS fast path uses a checked StringView only when both boundaries are legal, otherwise compares raw units. No normalization or locale ordering. Scalar equality and runs of scalar children avoid unnecessary DFS transitions; no identity, hashing or approximate equality shortcut is used. Public Node, registry, parser, value stream, filter reduction, and regex implementations remain unchanged.

## 独立验收 / Verification

冻结11项公开测试（初9项四旧后端各6/9；后2项旧JS各0/1），覆盖反长度ASCII、等UTF16长度BMP/补充平面、同高/不同高代理对、U+10FFFF/非字符、控制/NUL、组合/ZWJ/emoji、6个比较运算、数字/Null/Nothing/非序类型、3,600层深等、宽结构晚不等及真实操作数回调顺序。后续长块内代理对与长短前缀边界各专门回归。

独立新 `tools/make_comparison_holdout.py` 固定种子2026122510：Python str按code point词典序，排除非法surrogate code points；对JSON结构显式区分bool与number、Nothing与null、数组有序、对象键集合及内容。208个新Unicode组、120个混合JSON组，全部六算子与Unicode scalar length共2,176条断言；父版143/328，候选全部通过。生成文件不入库；原2149项及固定CTS未改/删。

| 后端 | 前轮 | 新公开 | 新独立组 | 合计 |
|---|---:|---:|---:|---:|
| JS | 2149 | 11 | 328 | **2488/2488** |
| Wasm | 2149 | 11 | 328 | **2488/2488** |
| Wasm-GC | 2149 | 11 | 328 | **2488/2488** |
| Native | 2149 | 11 | 328 | **2488/2488** |


无额外生成数据时常规145项。严格 check、fmt、moon info 原两份公开声明及原 CLI 演示均通过，原纯值游标/过滤归约源码逐字不变。以上是本地工程验收，不是赛方评分或全输入证明。

## 同源 release 性能 / Reproducible release measurements

同一Linux x86_64主机、MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9、Node 24.24、固定同一个CPU，旧新每场景各5个独立进程，交替顺序。主15种负载是同输入上**父版和候选结果本来相同**的合法场景；错误值排序反例只计真实正确性，不把错误答案的耗时冒充同语义优化。每次使用预编译真实Query，输入构造、解析、启动与预热不计；初次完整路径核验，计时每次检查数量/首尾。RSS为整体进程峰值中位数，含运行时、输入、GC、结果，不是算法独占堆；native的RSS受执行器约11MiB测量地板影响，不据此声称内存倍数。

### JS release

| 场景 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 普通ASCII（4行） | 0.83 | 1.02 | 0.82× | 57,572 | 57,380 |
| 20,000行ASCII < | 1,727.04 | 2,285.25 | 0.76× | 90,300 | 90,268 |
| 18,000行ASCII <= | 3,646.21 | 3,101.59 | 1.18× | 98,152 | 94,768 |
| 20,000行ASCII == | 2,425.25 | 2,485.92 | 0.98× | 91,840 | 94,532 |
| 20,000行数字 <= | 2,770.72 | 1,974.89 | 1.40× | 92,128 | 90,272 |
| 长公共ASCII前缀 <= | 5,121.53 | 1,672.69 | 3.06× | 51,192 | 57,184 |
| 长不同长度真前缀 < | 445.15 | 498.78 | 0.89× | 50,844 | 51,992 |
| 长Unicode共同前缀 >= | 4,898.41 | 4,016.69 | 1.22× | 51,272 | 53,780 |
| 长ASCII length | 11,531.19 | 11,744.03 | 0.98× | 55,068 | 54,360 |
| 长Unicode length | 8,984.16 | 9,203.37 | 0.98× | 54,564 | 54,332 |
| 宽标量数组等价 | 4,001.04 | 1,548.54 | 2.58× | 56,952 | 50,336 |
| 宽标量数组晚不等 | 5,115.95 | 2,089.42 | 2.45× | 56,032 | 49,200 |
| 宽对象等价 | 9,487.19 | 7,657.12 | 1.24× | 58,872 | 56,988 |
| 宽混合数组 >= | 8,231.31 | 1,924.67 | 4.28× | 57,800 | 53,252 |
| 3500层深单链等价 | 1,124.31 | 1,345.96 | 0.84× | 49,748 | 49,920 |

### Native release

| 场景 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| 普通ASCII（4行） | 1.04 | 1.04 | 1.01× | 11,008 | 11,008 |
| 20,000行ASCII < | 1,884.53 | 1,986.30 | 0.95× | 11,008 | 11,008 |
| 18,000行ASCII <= | 2,291.73 | 2,064.64 | 1.11× | 11,008 | 11,008 |
| 20,000行ASCII == | 2,387.13 | 1,952.20 | 1.22× | 11,008 | 11,008 |
| 20,000行数字 <= | 2,023.48 | 1,801.02 | 1.12× | 11,008 | 11,008 |
| 长公共ASCII前缀 <= | 1,087.28 | 295.89 | 3.67× | 11,008 | 11,008 |
| 长不同长度真前缀 < | 36.66 | 74.85 | 0.49× | 11,008 | 11,008 |
| 长Unicode共同前缀 >= | 1,137.85 | 242.74 | 4.69× | 11,008 | 11,008 |
| 长ASCII length | 5,141.82 | 831.08 | 6.19× | 11,008 | 11,008 |
| 长Unicode length | 2,454.67 | 1,213.24 | 2.02× | 11,008 | 11,008 |
| 宽标量数组等价 | 6,411.73 | 2,099.87 | 3.05× | 11,008 | 11,008 |
| 宽标量数组晚不等 | 5,307.29 | 2,083.62 | 2.55× | 11,008 | 11,008 |
| 宽对象等价 | 7,817.51 | 6,710.66 | 1.16× | 11,008 | 11,008 |
| 宽混合数组 >= | 4,336.15 | 1,641.96 | 2.64× | 11,008 | 11,008 |
| 3500层深单链等价 | 911.71 | 860.00 | 1.06× | 11,008 | 11,008 |



JS长公共ASCII前缀约3.06×，混合宽数组约4.28×；Native长Unicode前缀约4.69×、长ASCII length约6.19×、宽标量等价约3.05×。JS substring块有一定临时内存代价，长前缀场景RSS上升如表。长不同长度真前缀是旧短词典序捷径恰好选对的特殊情况；正确词典序必须核验前缀，Native本次36.66→74.85µs，不以牺牲语义省去必要工作。JS仍用原直接Char计数。早期JS长Unicode块原型曾真实测得3961→6037µs，加入有边界检查的JS宿主相等块后获得上述真实改善；有跨代理对panic的exact_view原型已淘汰。

普通ASCII排序短基准、原深单链短基准存在部分波动，另专门做长预热/更长计时同源复核：

| 守门 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧 RSS KiB | 新 RSS KiB |
|---|---:|---:|---:|---:|---:|
| JS 20,000行ASCII == | 1,574.08 | 1,614.02 | 0.98× | 90,288 | 93,216 |
| JS 长ASCII length | 7,497.42 | 6,782.53 | 1.11× | 55,776 | 55,588 |
| JS 3500层深单链等价 | 836.36 | 825.32 | 1.01× | 53,264 | 53,584 |
| Native 3500层深单链等价 | 775.74 | 836.91 | 0.93× | 11,008 | 11,008 |
| Native 20,000行ASCII == | 1,926.18 | 1,204.65 | 1.60× | 11,008 | 11,008 |
| Native 长ASCII length | 4,918.92 | 794.16 | 6.19× | 11,008 | 11,008 |
| JS长预热 普通ASCII（4行） | 0.84 | 0.77 | 1.10× | 57,364 | 58,196 |
| JS长预热 20,000行ASCII < | 1,905.54 | 1,870.36 | 1.02× | 89,076 | 89,200 |


最终JS/native主30场景加8个长预热门卫，旧新各190/190独立release进程完成核验。JS普通排序长预热0.839→0.766µs，20,000行ASCII < 长预热1905.54→1870.36；JS等价1574→1614、深等836→825、长ASCII length7497→6783。Native深单链守门775.74→836.91µs（约8%额外时间；主样本略改善），未见稳定的重大退化。仍保留上述短样本波动和正确前缀比较成本，并不承诺所有输入/后端/机器一律提速。

## 复现 / Reproduce

按 [validation.md](validation.md) 生成固定753项社区CTS，再生成八套独立离线参考：
```sh
python3 tools/make_regex_holdout.py
python3 tools/make_nesting_holdout.py
python3 tools/make_filter_holdout.py
python3 tools/make_first_match_holdout.py
python3 tools/make_regex_cache_holdout.py
python3 tools/make_path_stream_holdout.py
python3 tools/make_filter_reduction_holdout.py
python3 tools/make_comparison_holdout.py
moon fmt
moon check --deny-warn -j 1
for target in js wasm wasm-gc native; do
  moon test --target "$target" -j 1 || break
done
moon run cmd/main
```

同一冻结源构建父版与新版，对应JS及Native release。按机器选择实际可用的固定CPU：
```sh
git worktree add --detach /tmp/moon-jsonpath-comparison-base cab6a9b6df11d8be77d0575b2c5eeca90549036b
for d in comparison_bench comparison_guard_bench comparison_ascii_guard_bench; do
  cp -R "cmd/$d" /tmp/moon-jsonpath-comparison-base/cmd/
done
(cd /tmp/moon-jsonpath-comparison-base && moon build --target js --release -j 1 && moon build --target native --release -j 1 cmd/comparison_bench cmd/comparison_guard_bench)
moon build --target js --release -j 1
moon build --target native --release -j 1 cmd/comparison_bench cmd/comparison_guard_bench
CPU=0
CASES="ordinary ascii_lt ascii_le ascii_eq numeric_le long_common_le long_prefix_length long_unicode length_ascii length_unicode flat_array_eq flat_array_mismatch flat_object_eq mixed_array_eq deep_equal"
BASE=/tmp/moon-jsonpath-comparison-base/_build/js/release/build/cmd
NEW=_build/js/release/build/cmd
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/comparison_bench/comparison_bench.js" "$NEW/comparison_bench/comparison_bench.js" --samples 5 --cases $CASES
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/comparison_guard_bench/comparison_guard_bench.js" "$NEW/comparison_guard_bench/comparison_guard_bench.js" --samples 5 --cases ascii_eq length_ascii deep_equal
taskset -c "$CPU" python3 tools/compare_traversal_benchmark.py "$BASE/comparison_ascii_guard_bench/comparison_ascii_guard_bench.js" "$NEW/comparison_ascii_guard_bench/comparison_ascii_guard_bench.js" --samples 5 --cases ordinary ascii_lt
BASE=/tmp/moon-jsonpath-comparison-base/_build/native/release/build/cmd
NEW=_build/native/release/build/cmd
taskset -c "$CPU" python3 tools/compare_native_comparison.py "$BASE/comparison_bench/comparison_bench.exe" "$NEW/comparison_bench/comparison_bench.exe" --samples 5 --cases $CASES
taskset -c "$CPU" python3 tools/compare_native_comparison.py "$BASE/comparison_guard_bench/comparison_guard_bench.exe" "$NEW/comparison_guard_bench/comparison_guard_bench.exe" --samples 5 --cases deep_equal ascii_eq length_ascii
```

没有新运行时外部依赖。合法有限无环JSON、正常只读查询范围内，保留既有资源边界；未知和极端输入仍需调用方设置相应时间/内存/输出配额。
