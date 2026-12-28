# Unicode 字符谓词索引与 RFC 正则完整性 / Unicode predicate integrity

本轮基于公开父版 158758a 独立研发，最后将已验源码移植到数字边界父版 b15e34d。参考 [RFC 9485 §3–4、§8](https://www.rfc-editor.org/rfc/rfc9485.html)、[RFC 9535 §2.4.6–7](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4.6) 与 [Unicode 17.0.0 分类数据](https://www.unicode.org/Public/17.0.0/ucd/extracted/DerivedGeneralCategory.txt)，保留 Unicode License v3。测试为本地工程证据，不是赛方验收或形式证明。

## 1. Independent semantic evidence

未修改实现前，原父版 2668/2668 历史回归先通过 JS。新冻结工具 tools/make_iregexp_unicode_oracle.py 使用独立 Python 语义解释器：对 AST 和给定文本各标量位置求可达结束位置集合，重复闭包在有限文本边界上求可达性。不使用 MoonBit 解析器/NFA、Python re 或宿主 Unicode 分类作为匹配 oracle；官方原表独立填入直接码点分类数组。

- 180 个复杂正则 × 32 文本 × full/search = 11,520 Boolean 断言，覆盖类别互补、整个类否定、代理区间跨界、空串、嵌套可空重复和补充平面。
- 所有 1,112,064 个合法 Unicode scalar 按原表分别验证精确类别及一级类别；6,152 原始区间边界另验证 36 个允许类别谓词及互补。原始数据固定 SHA-256 d62e5bab70ca74f099343f71224fa051cb1fdd61a1ab45c0488c44cfc0b6102e。
- 独立 ASCII 单字符/转义语法、裸短横、非法范围及类别名；18 组动态 JSONPath 数据验证 match/search、否定、非法/缺失/非字符串 LogicalFalse 以及组合。
- 278 新测试组。在未修改的 158758a 上已全部通过，历史与新组合计 2946/2946；没有在此样本中证明新规范错误，因此本轮为真实性能和资源改进，不虚称语法修复。

## 2. Prepared character predicates, without changing the AST

公开 AST 的项目、范围和原始顺序未改；原 Thompson 图、状态数预算、生成图指纹和标量推进顺序保持。宽字符类在编译阶段得到私有计划：

- 小类原样扫描。类别位掩码做并集，正/负类别项与 whole-class negation 分别处理。每一步标量分类按原 NFA epoch 延迟共享，epoch 回绕同时清除。
- 窄密集类可用相对最低标量的位集，范围边缘用掩码设置，整字置位；跨度最多 65,536、每原始项最多两个分配字，构建工作的保守估计不超过每项八字加位集长度。其他范围排序并合并相交/相邻闭区间，二分查询。二者对应同一个集合，和类别 OR 后仍按原 whole-class negation。
- Builder 中最多32项按原数组物理身份关联，重复 AST 共享已准备的计划。每编译最多200,000个原始项的准备额度，达到后回退原扫描语义，不拒绝合法模式、不改变 old 200,000 NFA states 和单量词1000 的既有策略。缓存只在编译使用，匹配 scratch 独立，不引入共享可变 matcher。额度仅限制新增准备结构，不替代应用的总体资源配额。
- 本页历史版本的 Unicode 17 原4,144 packed runs（16,576B）保持，增加128个ASCII直接分类字节与4,353个两字节的256-scalar page索引（8,706B）。原始固定摘要 Unicode 文件重新生成与仓库逐字节相同，运行时无网络。后续表布局的改进见 [Unicode 表去重](unicode-page-dedup.md)。
- 数字量词直接累积已读取的十进制位，超过原单量词上限立即返回原 InvalidQuantifier 位置与诊断，保留任意合法前导零；不再创建数值子串。Parser仍先构造标量数组，不承诺无限输入长度安全。

## 3. Actual four-backend and external-consumer verification

原 3002 项来自 b15e34d（含数字边界、固定753 CTS与十套holdout）。新增10常规测试、278独立组：

| Backend | 原有 | 新常规 | 独立生成 | 完整 |
|---|---:|---:|---:|---:|
| JS | 3002 | 10 | 278 | **3290/3290** |
| Wasm | 3002 | 10 | 278 | **3290/3290** |
| Wasm-GC | 3002 | 10 | 278 | **3290/3290** |
| Native | 3002 | 10 | 278 | **3290/3290** |

常规无生成 JS 174/174，严格 check 和格式检查通过。独立外部 MoonBit module 真实通过两个公开包 API 检查混合 Unicode 类、search/full_match 及动态 JSONPath，继承数字边界测试；四端各实际 check/build/run、原 CLI 演示均通过，两个既有公开 .mbti 声明摘要不变。所有历史生成语料及新冻结生成文件 SHA 不变。

## 4. Same-input performance and failed alternatives

最新父版 b15e34d 与已合并、实际通过相同测试的 ca8c2fd 代码，同机 Linux x86_64、MoonBit 0.1.20261218、固定CPU3、Node JS release、独立进程交替。同一个已格式化 cmd/iregexp_integrity_bench 源码摘要一致，13负载各版本5个进程，总计130/130结果验证通过。compile_* 包括编译，其他直接模式在计时前编译，pipeline 为实际 JSONPath 运行；RSS 为进程峰值中位数，不是净算法堆。

| Case | Parent µs | Candidate µs | Parent/new | Parent RSS KiB | Candidate RSS KiB |
|---|---:|---:|---:|---:|---:|
| wide_class_miss | 7,784.92 | 384.39 | 20.25× | 49,844 | 51,488 |
| wide_class_late_hit | 7,487.38 | 858.22 | 8.72× | 50,056 | 50,908 |
| mixed_categories_miss | 3,476.44 | 684.49 | 5.08× | 50,440 | 49,792 |
| dense_categories | 1,204.32 | 860.87 | 1.40× | 55,532 | 55,988 |
| unicode_run | 732.37 | 690.91 | 1.06× | 49,796 | 50,124 |
| ascii_short | 1.89 | 1.96 | 0.97× | 56,096 | 56,420 |
| literal_short | 0.86 | 0.83 | 1.04× | 56,096 | 56,940 |
| short_mixed | 10.48 | 11.10 | 0.94× | 56,772 | 57,116 |
| compile_short | 4.64 | 5.54 | 0.84× | 59,388 | 60,164 |
| compile_wide | 200.43 | 296.43 | 0.68× | 56,064 | 58,572 |
| compile_zero_prefix | 4,882.98 | 2,316.53 | 2.11× | 85,808 | 56,728 |
| compile_overflow | 4,095.36 | 1,341.36 | 3.05× | 85,536 | 56,404 |
| pipeline | 6,428.00 | 4,477.03 | 1.44× | 68,376 | 69,440 |

宽类为3000个互异私用区标量与2000长文本，mixed为多一般类别谓词，dense为64个可空分支；不是任意文本提速承诺。第一次普通短匹配基本同量级，普通单次编译0.84×、宽类单次编译0.68×，是真实准备代价。

同版本固定CPU另对8类各7次（112/112）独立复测守门，保留首轮完整数据：

| Case | Parent µs | Candidate µs | Parent/new | Parent RSS KiB | Candidate RSS KiB |
|---|---:|---:|---:|---:|---:|
| wide_class_late_hit | 7,245.00 | 280.96 | 25.79× | 49,764 | 51,136 |
| unicode_run | 568.62 | 562.64 | 1.01× | 49,772 | 49,860 |
| ascii_short | 1.91 | 1.92 | 0.99× | 56,220 | 56,284 |
| literal_short | 0.79 | 0.83 | 0.94× | 56,004 | 56,372 |
| short_mixed | 10.09 | 10.16 | 0.99× | 56,804 | 56,432 |
| compile_short | 5.49 | 5.84 | 0.94× | 59,616 | 60,828 |
| compile_wide | 260.99 | 293.57 | 0.89× | 56,320 | 57,020 |
| pipeline | 6,286.38 | 3,737.51 | 1.68× | 68,820 | 69,368 |

复测短普通匹配约0.94–0.99×，普通编译0.94×、宽类编译0.89×；仍有小成本。宽类末端命中首轮8.72×、复测25.79×，不挑选一个作为普遍承诺。首次纯 interval 原型宽类单次编译约3.23倍变慢，采用密集位集后改善到上述同量级。另实验小ASCII固定字/内联分派/局部分类变量，普通短模式实测回退均不采用。完整初测、失败分支及复测保留于独立工程证据；不以失效原型数据冒充最终版本。

## 5. Reproduction

旧十套 make_*holdout.py 的 glob 不变；新 UCD oracle 使用单独名称，避免旧复现命令突然需要新参数。先按 docs/validation.md 下载固定 CTS，再执行：

    for generator in tools/make_*holdout.py; do python3 "$generator"; done
    # Download pinned Unicode 17.0.0 DerivedGeneralCategory.txt from the official URL.
    python3 tools/make_iregexp_unicode_oracle.py /path/to/DerivedGeneralCategory.txt
    python3 tools/make_unicode_table.py /path/to/DerivedGeneralCategory.txt
    moon check --deny-warn --frozen -j 1
    for target in js wasm wasm-gc native; do
      moon test --target "$target" --frozen -j 1 || break
    done
    python3 tools/consumer_smoke.py --library . --workdir /tmp/jsonpath-rfc-consumer

父版与候选 checkout 中复制完全相同的 cmd/iregexp_integrity_bench，再分别构建和比较：

    moon build --target js --release --frozen -j 1 cmd/iregexp_integrity_bench
    python3 tools/compare_traversal_benchmark.py /path/parent/iregexp_integrity_bench.js /path/new/iregexp_integrity_bench.js --samples 5 --cases wide_class_miss wide_class_late_hit mixed_categories_miss dense_categories unicode_run ascii_short literal_short short_mixed compile_short compile_wide compile_zero_prefix compile_overflow pipeline

新增生成语料按规则忽略，生成器、正式回归、benchmark 和许可证随仓库分发。应用仍需要长度、时间和资源配额；不宣称赛方确认或获奖。
