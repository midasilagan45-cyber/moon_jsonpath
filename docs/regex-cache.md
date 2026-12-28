# 默认正则函数的有界编译复用 / Bounded compiled regex reuse

本页保留 a293a1b 的第七轮验收；后续路径评估的最新1900项矩阵见 [path-stream.md](path-stream.md)。本轮直接基于64a85ce。旧默认 JSONPath registry 的 match/search 每次调用独立的 I-Regexp 一次性入口，因而为每个节点重新编译相同模式；I-Regexp 的 Regex 已提供可重复使用的匹配方法。本改动仅优化默认的两个包装闭包，不替换正则语言、错误政策或公开接口。

后续改动见[支付查询中的短正则](payment-match.md)。默认 `match` 会先尝试直接识别短字面量及可选的末尾 `.*`。其余模式和 `search` 继续使用下述缓存。

## 策略与边界

FuncRegistry::default 创建一个私有 RegexCache，由注册的默认 match 和 search 两个闭包捕获并共享。默认非字符串/缺值参数不会进入缓存。缓存只保存编译后的不可变 Regex 或确定的编译失败标记，**不保存匹配结果，匹配仍逐次使用真实输入字符串及独立 MatchScratch**。没有全局缓存或额外依赖，也不改变 FuncRegistry 的公开结构、I-Regexp 的公开类型/函数或生成的公开接口声明。

使用惰性分配的16槽有界 probation ring：第一个短模式只编译、记录出现；再次遇到仍在槽内的模式编译一次，并在合适时准入。以后命中已编译条目不再编译。唯一/高多样模式不为每个第一次出现额外解析 AST，不积累编译对象；槽覆盖会丢弃旧键，错失准入只影响速度。编译缓存采用插入顺序 FIFO 逐出，并在准入前满足所有限额。

| 私有保留政策 | 限额 |
|---|---:|
| 可记录模式长度（String.length 所报告的单位） | 512 |
| probation 键槽数 | 16 |
| 正/负编译缓存总条目 | 12 |
| 每个正条目的保守 NFA 状态记账上界 | 8,192 |
| 每个缓存正条目合计保守上界 | 32,768 |

负条目占一个条目，不保留 NFA。已准入模式从 probation 槽移除。过长模式（无效也一样）不保留任何键；有效但预计超单条状态预算的短模式只记录有限的 bypass 标记，解算用其临时编译结果，不保留它。这些限额属于**保留缓存的内部策略**，不会新增模式语法限制或拒绝合法匹配；旧编译器允许的单量词1000及最大200,000生成状态政策原样保留。

### 不暴露 Regex 内部状态计数而保证保留预算

Regex 对根包是不透明类型；为保持公开 API 不变，仅成功编译过的重复短模式通过已经公开的 I-Regexp Expr AST 做一次加权保守计数，不为每次唯一模式双重解析。

- 叶节点每份计2（Empty 实际只需1）。
- Seq 每份另计至少可涵盖空序列的一个额外状态，同时计所有子节点；Alt 每份计分支数+1，同时计子节点，覆盖 join 和 splits。
- 有限重复的复制数为上界，无限重复为下界+1；对子节点按所有祖先复制权重计数，并额外为每份复制预留2个转移及一个 wrapper 状态。这大于等于当前 builder 为必选/可选/无限循环所用额外转移；零复制只产生空状态，不计未访问子树。
- 采用显式栈、Int64 权重与8,192上限检查；若超过或不能估计，直接不留存，匹配仍由原 compiler 决定。入缓存前检查合计上界及条目数并逐出。

因此记账的是当前 Thompson 状态数的**保守上界**，而不是误把模式文本长度当作扩张状态数。独立 Python Thompson 图/组合计数对168个新生成模式核验该上界，白盒还实际验证合法恰好200,000状态的短模式两次编译可用却不留存。

缓存逻辑最多保留28个短键（16候选槽+12条目），编译上界合计至多32,768状态；这是对**缓存保留结构**的限制，不是精确字节、瞬间编译堆、字符串运行时对象或整个宿主 RSS 的上限。过大但合法的 NFA 仍可按既有200,000状态政策临时构造；输入、结果、匹配 scratch、GC和宿主资源仍单独计。长模式及超预算瞬间资源没有被缓存放大并永久持有。原 registry 与缓存均为可变单调用环境对象，不声称同一 registry 可以并发安全地共享；不同 default registry 各自创建缓存，宿主若保留许多 registry，其各自空间仍会累计。

### 保持调用行为

原包装层对 I-Regexp 编译错误（包括资源拒绝）返回 false；缓存只对成功编译对象或真实确定的编译错误记录，不改变这个 wrapper 语义。直接 I-Regexp compile/full_match/search 完全不变，仍可得到原错误诊断，不从本缓存读取。

默认 closure 只有当正常 registry 分派选择到它时才执行。用户 register 覆盖 match/search 后，调用现有新 FuncSpec；已热的缓存不会拦截重注册。解析 registry 与求值 registry 的区别也照常。所有 filter 节点、参数求值、短路和完整 nodelist 顺序由原 evaluator 决定。冻结测试覆盖变量模式回调、覆盖内置、恢复原 closure、不同 registry，以及在参数回调中重注册 match：当前调用仍按原 spec 查找时机，随后调用才使用新 spec。

## 验收 / Verification

9项语义回归先在未修改父版 JS 实跑并冻结哈希，旧新均9/9，涵盖固定/动态模式、两函数语义区别、Unicode、无效/资源/零复制、非字符串、Nothing、真实回调顺序及副作用、registry覆写/更换、静态错误。另8项新私有策略白盒覆盖惰性分配、两次准入、确定错误负缓存、唯一键 churn、条目与状态逐出、超源长度、短但展开大的模式不留存、200,000状态合法边界与512键长度边界。

独立 `tools/make_regex_cache_holdout.py` 使用新固定种子的120个共通语法模式、Python re 独立匹配期望（RFC dot CR/LF规则显式映射），动态交错多个模式与逐出，明确加入 Unicode、无效/资源及过大模式，并独立枚举热缓存后的 registry 覆写与短路轨迹。34个公开测试组、148个断言，旧新 JS 均34/34。另由独立 Thompson 图与结构计数生成168个状态上界核验，14个白盒组通过；这类私有政策测试仅对新版本运行，不把旧版不存在的缓存私有 API 误当成失败。

| 后端 | 前轮全部 | 冻结语义 | 新策略白盒 | 新公开 holdout | 新状态界 holdout | 合计 |
|---|---:|---:|---:|---:|---:|---:|
| JS | 1546 | 9 | 8 | 34 | 14 | 1611/1611 |
| Wasm | 1546 | 9 | 8 | 34 | 14 | 1611/1611 |
| Wasm-GC | 1546 | 9 | 8 | 34 | 14 | 1611/1611 |
| Native | 1546 | 9 | 8 | 34 | 14 | 1611/1611 |

未生成额外测试数据时常规116项。原1546及公开接口声明保持，严格 check/fmt/info、原 CLI demo 均实跑通过。选定独立 oracle 和界限的测试不代表所有语言输入的形式证明或赛事得分。

### 复现

```sh
# 先按 validation.md 生成固定753项 CTS。
python3 tools/make_regex_holdout.py
python3 tools/make_nesting_holdout.py
python3 tools/make_filter_holdout.py
python3 tools/make_first_match_holdout.py
python3 tools/make_regex_cache_holdout.py
moon fmt
moon check --deny-warn
for target in js wasm wasm-gc native; do moon test --target "$target" || break; done
# 全部生成数据存在1611/1611；均不生成116/116。
moon run cmd/main
```

新生成文件（公开语义与状态界两份）均忽略不入库；生成器、正式测试和基准附随源代码。

## 同机 JS release A/B

同一 Linux x86_64、Node 24.24、MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9；完全相同冻结源 `cmd/regex_cache_bench`，父版与最终候选单进程顺序交替，每负载每版本5个独立 Node 进程。计时不含输入生成、进程启动及预热；普通场景计解析和全部结果路径，fresh 模式每次使用新默认 registry，小复用场景复用已解析 Query 与 registry；custom callback 场景校验回调数。每次比较完整的真实预期结果路径，时间及整进程峰值RSS取中位数。

| 负载 | 旧 µs/次 | 新 µs/次 | 旧/新 | 旧RSS KiB | 新RSS KiB |
|---|---:|---:|---:|---:|---:|
| 4,000行固定literal match | 7,728.10 | 2,314.59 | 3.34× | 96,328 | 71,920 |
| 4,000行重复动态 search（4类） | 7,750.47 | 4,195.20 | 1.85× | 101,996 | 86,012 |
| 4,000行同模式 match/search | 13,061.27 | 6,208.26 | 2.10× | 104,080 | 97,376 |
| 3,000行唯一模式 | 5,078.86 | 5,737.66 | 0.89× | 77,068 | 77,800 |
| 4,000行48类循环模式 | 5,419.74 | 5,865.84 | 0.92× | 79,512 | 78,092 |
| 4,000行重复无效模式 | 1,977.33 | 1,588.95 | 1.24× | 61,200 | 59,424 |
| 3,000行重复资源拒绝 | 2,714.57 | 1,509.37 | 1.80× | 61,760 | 58,208 |
| 36行短源大展开合法模式（不retain） | 13,898.68 | 13,300.60 | 1.04× | 64,656 | 64,748 |
| 4,000行 Unicode 类别模式 | 8,073.66 | 3,028.93 | 2.67× | 96,496 | 73,660 |
| 4,000行非字符串参数 | 1,503.17 | 1,485.30 | 1.01× | 59,244 | 59,288 |
| 3行每次新registry | 7.64 | 8.21 | 0.93× | 73,288 | 80,972 |
| 3行复用Query和registry | 3.97 | 2.03 | 1.96× | 65,956 | 60,552 |
| 1,000行注册函数覆写 | 943.55 | 982.73 | 0.96× | 58,124 | 58,564 |

两个版本各65/65独立进程均验证正确完整路径与相关回调次数。特定重复模式明显减少编译开销，固定literal约3.34×、同pattern两函数2.10×、重复动态1.85×。唯一/多样模式实测约13%/8%额外时间，小fresh约7.5%代价及较高进程RSS；缓存避开了为唯一模式二次解析或保留NFA，并不意味着查找/准入本身无成本。大模式不保留的耗时和RSS接近原值，非字符串基本持平，覆写回调测得小幅波动。初版 Map probation 的唯一/多样开销较大，最终改用有界槽 ring 并重跑完全相同 A/B；不同批次的JIT/GC/宿主噪声影响中位值，不采用原型结果替代最终数据。RSS含输入和宿主运行时，不是净缓存大小。以上仅特定样本，不承诺所有模式更快。

```sh
git worktree add --detach /tmp/moon-jsonpath-regex-cache-base 64a85ce
cp -R cmd/regex_cache_bench /tmp/moon-jsonpath-regex-cache-base/cmd/
(cd /tmp/moon-jsonpath-regex-cache-base && moon build --target js --release -j 1)
moon build --target js --release -j 1
python3 tools/compare_traversal_benchmark.py \
  /tmp/moon-jsonpath-regex-cache-base/_build/js/release/build/cmd/regex_cache_bench/regex_cache_bench.js \
  _build/js/release/build/cmd/regex_cache_bench/regex_cache_bench.js \
  --samples 5 --cases fixed_literal dynamic_repeat shared_match_search unique diverse invalid resource large_bypass unicode non_string small_fresh small_reuse callback
```
