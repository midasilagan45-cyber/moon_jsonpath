# 数字语法、精确位移与整数快路径 / Numeric boundaries and exact exponent cancellation

本轮直接基于 `158758a`。目标是修复可实测的**合法互操作数值错误**，保持既有二进制64策略、选择器范围校验及公开 API，避免把规范允许的非互操作数字行为误判为强制缺陷。

## 1. 指定范围与实际复现 / Normative scope and reproduced failure

[RFC 9535 §2.1](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.1) 与 [§2.3.3.1](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.3.1)、[§2.3.4.1](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.4.1) 对索引和切片参数规定精确整数范围 ±(2^53−1)；整数选择器不接受负零、浮点或指数拼写。[§2.3.5.1](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.5.1) 的过滤表达式数值文字则可含负零、小数与指数。原选择器检查、整数范围、切片 Int64 算术均保留。

[RFC 9535 §2.3.5.2.2](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.5.2.2) 要求互操作数值按数学相等和顺序比较；不预期互操作的数值可采用实现特定规则。[RFC 7493 §2.2](https://www.rfc-editor.org/rfc/rfc7493.html#section-2.2)、[RFC 8259 §6](https://www.rfc-editor.org/rfc/rfc8259.html#section-6) 指出 binary64 容量、精度和与超大数互操作的限制。因此具体超大正负指数返回 ±Infinity、下溢返回带符号零、超精度数舍入成 Double 是本库既有策略的实测，不声称这些是 RFC 强制结果；JSONPath 仍不接受 NaN/Infinity 等作为数字文字拼写。

真正失败的例子是将如下 **数学值恰好为 1** 的合法数值用作查询文字，文档值直接由公开 Json API 创建：

```moonbit
let doc = Json::array([Json::number(1), Json::number(0.1)])
let literal = "0." + "0".repeat(100000) + "1e100001"
let actual = @jsonpath.query_paths("$[?@==" + literal + "]", doc)
// Expected: ["$[0]"]
```

当前 SDK（core/json/lex_number.mbt，scan_json_number）的 JSON 数值扫描先将显式指数绝对量限制到 100000，再扣小数位数量；某些合法抵消变成错误的有限值。负数如 -1.25 同样复现。父版冻结8组测试**四后端各6/8**（两组真实失败）；新候选8/8。新独立 Python 323组（下文）父版四后端各320/323，三组真实失败皆为长指数抵消。修复只针对**查询文字转换**；库接收调用方提供的 Json 值，不修补 SDK 已经解析成错误 Double 的任意 JSON 文本或承诺任意精度。 后续 CLI 自有文档解析边界修订见 [document-number interoperability](cli-document-numbers.md)：它不会重解释调用方直接传入的 Json。

## 2. Decimal normalization and integer fast path

对完整词法校验后的 ASCII 数字：

1. 常规索引和整数文字在原词法扫描中直接累积精确 Int64，不创建随后重扫的临时字符串。每次更新前上一个值 ≤ 2^53−1，乘 10 并加一位仍在 Int64 内。超出精确范围后，完整保留原十进制整数部分与所有后续数字，保留后续合法指数抵消的可能。负零独立按原 NumLit(-0.0) 表示，所以 selector 仍拒绝。
2. 仅潜在长指数情形（指数位数≥64，或者指数位数≥5、全文长度≥32768）将数字等价规整为科学十进制写法。普通长度数值仍委托原 SDK JSON 数字解析；非常短的指数不足以到达实际 SDK 的过早指数钳制边界。规整识别去掉小数点后的首个和最后一个非零数字，保留全部有效尾数及符号，设显式指数为 `p`、小数点前数字数为 `b`、首非零数字的零基位号为 `f`，则科学指数 `E = p+b-f-1`。例如上述巨大前导零的例子规整至 `1e0`，再交 SDK 舍入。没有采用近似截断尾数；新增 tests 包括小数点跨位及远在800位后的 sticky bit。
3. 通过 token 长度约束指数的绝对量，可用 Int64 安全累积。超出 `len+1000` 的指数无法再被小数点位移抵消到 binary64 可表达范围。保留所有有效尾数时，十进制科学阶数 >308 或 <-324 的非零值分别必超出有限 Double 或舍入至符号零，用同 SDK 等价极端代表转换，不另创比较策略。无指数的310位以上整数也必超 Double，原选择器依旧不合法。对边界阶 308/-324 仍交 SDK 进行正确舍入。字符位置及计数由 token 长度的 Int32 上界保证；只把最终位移、显式指数升级 Int64，避免每字符装箱的 Int64 运算。
4. Lexer 仍完成原始全 token 语法检查、标量位置报告才转换；没有放过超长非法指数/分数或改变诊断。数组、比较、切片、回调、公开 AST 与 evaluator 均不改。整段有效输入仍需要 token/text/AST，不承诺常数内存或无限输入资源安全。

## 3. 独立验收 / Verification

新11项公开测试中，初8项父版四端各6/8、候选各8/8；再3项规整舍入边缘回归父版及候选均3/3，此三项专门约束不要在修复时破坏原正常的边界计算。覆盖：精确抵消±数值、100,000级指数、巨型整数抵消、符号零、非互操作 binary64 策略、精确选择器范围、步长、Unicode scalar 错位诊断、IEEE舍入边界、远尾 sticky digit。

独立 `tools/make_numeric_holdout.py` 固定种子2026122512。Python arbitrary-precision 整数/切片（step=0按RFC而非Python）、精确dyadic有理数比较、区分 bool/number/null/string、Python `struct` binary64 位参考。96索引和切片组（跨四API）、96精确数比较组、40非法语法组、24长抵消组、67 binary64 位策略组，共323组3027断言，父版四端均320/323（全部三组长抵消失败），候选323/323。位策略组含次正规数、舍入边界、负零和可选非互操作结果，明确与规范强制组区分。保留原固定CTS与九套旧生成器。

| Backend | Prior suite | New public | New holdout | Total |
|---|---:|---:|---:|---:|
| JS | 2668 | 11 | 323 | **3002/3002** |
| Wasm | 2668 | 11 | 323 | **3002/3002** |
| Wasm-GC | 2668 | 11 | 323 | **3002/3002** |
| Native | 2668 | 11 | 323 | **3002/3002** |

当轮无额外生成数据时常规164项。最新独立实用CLI、外部审计应用及集成3298项矩阵见 [query-cli.md](query-cli.md)。严格检查、fmt、公开声明、CLI、原求值/正则代码保持。真正独立本地 workspace consumer 的既有 README 与 I-Regexp 验收继续执行；新增10万位级准确抵消与I-JSON宽步长，父版实际 JS consumer 在 `long exact exponent cancellation` 断言失败，候选四目标 consumer 严格check/build/run/CLI、两根公开声明散列不变。此为真实本地外部模块集成，不是 registry 发布、远端安装或比赛评分。

## 4. Actual performance and limits

同机 Linux x86_64、MoonBit 0.1.20261218/moonc v1.0.0-rc3+59b6157b9、Node24.24、两份独立构建的相同 JS release entrypoint。每个进程只测同一固定场景，创建文档/输入、编译和预热不计；各次计时都真实检查路径（宽 union 含全部重复结果）或精确错误位置和消息。每一轮旧新均交替运行。RSS是整个进程的峰值中位数，含JS运行时、输入构造、GC及结果，不是算法独占堆；共享负载和JIT可能使短样本波动。

### Final JS release, CPU 4, five samples per version (45/45 each)

| Case | Old µs | New µs | Old/new | Old RSS KiB | New RSS KiB |
|---|---:|---:|---:|---:|---:|
| small_int | 3.66 | 3.87 | 0.95× | 67,024 | 59,784 |
| small_decimal | 4.03 | 4.53 | 0.89× | 63,704 | 62,632 |
| wide_union | 25,077.77 | 17,161.52 | 1.46× | 212,964 | 138,508 |
| long_shift_equal | 2,514.26 | 2,275.84 | 1.10× | 82,036 | 81,348 |
| long_exp_zeros | 2,420.53 | 1,904.05 | 1.27× | 84,384 | 67,744 |
| long_zero_exp | 2,880.27 | 1,643.97 | 1.75× | 68,024 | 66,440 |
| long_coefficient | 3,259.99 | 3,137.85 | 1.04× | 68,364 | 67,988 |
| large_invalid_index | 3,538.91 | 2,618.39 | 1.35× | 67,024 | 84,588 |
| long_underflow | 4,663.26 | 2,817.96 | 1.65× | 101,600 | 85,204 |

宽 union 为25,000个整数 selectors，含精确范围上界与重复小整数，结果保持原样。5次主基准的普通小数有约12%的时间成本，小整数约6%；特定巨型非法索引的峰RSS有增加（短样本67,024→84,588 KiB）。不忽略这些负面样本，另以长预热和更长计时复测常规及有效输入。

### Final sustained guard, CPU 5, seven samples per version (28/28 each)

| Case | Old µs | New µs | Old/new | Old RSS KiB | New RSS KiB |
|---|---:|---:|---:|---:|---:|
| small_int | 2.29 | 2.25 | 1.02× | 60,088 | 66,884 |
| small_decimal | 3.22 | 3.01 | 1.07× | 66,936 | 62,932 |
| wide_union | 18,522.07 | 12,179.17 | 1.52× | 238,820 | 232,000 |
| long_coefficient | 2,893.35 | 2,919.01 | 0.99× | 84,788 | 84,532 |

普通整数2.289→2.252µs、普通小数3.216→3.013µs，未见持续显著普通时间退化（小整数进程峰RSS有波动，如表）。宽 union18,522.07→12,179.17µs，长有效系数近乎持平（+0.9%）。不保证所有输入均提速。

### Final long-resource guard, CPU 5, five sustained samples/version (25/25 each)

| Case | Old µs | New µs | Old/new | Old RSS KiB | New RSS KiB |
|---|---:|---:|---:|---:|---:|
| long_shift_equal | 2,869.52 | 1,762.96 | 1.63× | 82,160 | 83,116 |
| long_exp_zeros | 3,870.13 | 3,105.54 | 1.25× | 117,944 | 84,544 |
| long_zero_exp | 3,713.03 | 2,699.15 | 1.38× | 84,732 | 84,396 |
| long_underflow | 6,165.43 | 3,670.87 | 1.68× | 184,244 | 118,384 |
| large_invalid_index | 4,547.56 | 2,412.58 | 1.88× | 84,304 | 85,084 |

早期候选每数字用Int64累计字符数，长位移守门的时间2,932.69→3,071.47µs、RSS82,812→116,016 KiB，实际观察到额外成本。最终利用ASCII token长度天然Int32界、仅最终位移使用Int64，并避免前导零的无意义指数乘法；再次同机守门的长位移2,869.52→1,762.96µs、RSS82,160→83,116 KiB。长指数前导零、下溢等样本也如表；这些是真实特定样本收益。巨型非法索引的长测RSS84,304→85,084 KiB，短测较高的结果仍保留。最终三组共两版各98/98独立进程完成正确性守门。没有把旧版真实错误的长位移反例计进性能比较。


## 5. Reproduce

固定上游CTS按 [validation.md](validation.md) 生成，然后生成十套独立测试：

```sh
for generator in tools/make_*holdout.py; do python3 "$generator"; done
moon fmt
moon check --deny-warn -j 1
for target in js wasm wasm-gc native; do
  moon test --target "$target" -j 1 || break
done
moon info --frozen
python3 tools/consumer_smoke.py --library . --workdir /tmp/jsonpath-numeric-consumer
```

基准在父版与候选独立 clone 中复制**相同** `cmd/numeric_bench`，分别 `moon build --release --target js -j 1 cmd/numeric_bench`；使用已有独立进程比较器、固定机器和同一CPU，交替顺序。通过环境变量启用长预热和更长计时：

```sh
taskset -c 4 python3 tools/compare_traversal_benchmark.py /path/base/numeric_bench.js /path/new/numeric_bench.js --samples 5 --cases small_int small_decimal wide_union long_shift_equal long_exp_zeros long_zero_exp long_coefficient large_invalid_index long_underflow
taskset -c 5 env JSONPATH_BENCH_SUSTAINED=1 python3 tools/compare_traversal_benchmark.py /path/base/numeric_bench.js /path/new/numeric_bench.js --samples 7 --cases small_int small_decimal wide_union long_coefficient
taskset -c 5 env JSONPATH_BENCH_SUSTAINED=1 python3 tools/compare_traversal_benchmark.py /path/base/numeric_bench.js /path/new/numeric_bench.js --samples 5 --cases long_shift_equal long_exp_zeros long_zero_exp long_underflow large_invalid_index
```

所有性能样本选择父版和候选原本都返回同样正确答案的输入；真正错误的100,000零指数抵消只测试正确性，不拿错误结果冒充同语义性能。
