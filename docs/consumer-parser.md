# 外部消费者、解析语法边界与长输入 / Consumer integration and parser boundaries

本轮针对父版 `727db27`，测试真实独立项目导入、公开 API 与两处可复现的 RFC 语法缺口；同时减少 lexer 的长输入额外复制。无外部依赖、无新增公开 API、没有线上 registry 发布。

本页记录第十一轮 `158758a` 当时的验收。后续数字专项增加真实外部消费者数值回归、最新3002项矩阵及常规164项见 [numeric-boundaries.md](numeric-boundaries.md)。

## 1. Runnable external consumer

当前 MoonBit 0.1.20261218 / moonc 1.0.0-rc3+59b6157b9 的本地依赖使用 workspace member，而不是旧 `moon.mod.json` 或直接在 `moon.mod` import 内写 path 字段。独立模块 `moon.mod` 例：

```moonbit
name = "local/jsonpath-consumer-smoke"
version = "0.1.0"
import {
  "midasilagan45-cyber/jsonpath@0.2.0",
}
preferred_target = "wasm-gc"
```

可执行 package 的 `moon.pkg`：

```moonbit
import {
  "moonbitlang/core/json",
  "midasilagan45-cyber/jsonpath" @jsonpath,
  "midasilagan45-cyber/jsonpath/iregexp" @iregexp,
}
pkgtype(kind: "executable")
```

在独立 consumer 目录，使用仓库本地绝对路径：

```sh
moon work init . /absolute/path/to/moon-jsonpath
moon check --deny-warn --frozen .
moon run --target js --frozen .
```

也可直接执行仓库内完整、可复现的黑盒验收（给定一个**尚不存在的**独立目录，或省略 --workdir 使用临时目录；建议在干净库副本上执行）：

```sh
python3 tools/consumer_smoke.py --library . --workdir /tmp/jsonpath-consumer-smoke
```

运行真正独立的模块，四目标逐一严格 `check`、`build`、`run`，用公开声明访问 README 的 one-shot / compiled Query / normalized paths / 首值与存在性、Null 与缺值、自定义 typed registry、错误匹配、standalone I-Regexp，同时实跑库原始 CLI，并用 `moon info` 检验两份公开声明散列前后不变。父版和候选均四端通过，标记 `CONSUMER_SMOKE_OK`，本轮不是声称修复了本来已经正常的集成。依赖仅本地 workspace、所有编译运行采用 `--frozen`；不登录、不联网同步、不调用 publish。此结果不能证明代码已经在 MoonBit package registry 发布或远端安装成功。

## 2. Two reproduced RFC syntax defects

- [RFC 9535 §2.3.5.1](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.3.5.1) 的 singular-query 是语法概念，name/index bracket 内部没有 S；[§2.4.3](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4.3) 的 ValueType 参数可接收 singular-query。原实现仅判断语义形状，因此 `$[?length(@[ 'a' ])==1]` 等被误接受。修复后保留原 AST、原非singular形状 TypeError、比较中原 ParseError 和解析错误先后；形状单一但含内部空白时，在首个内部空白后的 token **Unicode scalar offset** 返回 TypeError。可用 `length(@['a'])` 或 `length(value(@[ 'a' ]))`。一般存在性、NodesType、LogicalType、segment 间合法空白继续有效。ValueType 只需静态形状验证，不构造随后被丢弃的 SingularQuery 数组。
- [RFC 9535 §2.4](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4) 的 function-name 为小写 ASCII 开头，后续小写 ASCII、数字或下划线：`[a-z][a-z0-9_]*`。原 registry 若注册 `Foo`、`_f` 或 `中文` 可以经查询调用。现在查询语法在名称 token 位置拒绝，合法但未注册的名称仍为 UnknownFunction。**兼容性提醒：** 原本容许的非 RFC 函数拼写现在必须改为合法名称才能通过 parser；公开 register/get、直接 AST 与求值接口不改。对象成员 shorthand 继续接受大写、下划线和 Unicode。

Frozen public tests include these cases, exact error positions, nested cached errors and priority, a 4,500-segment valid ValueType path, 7,000 repeated selectors, escaped supplementary names, and lexer malformed escape/number diagnostics. Parent all four targets **5/8**, candidate **8/8**; previously invalid syntax no longer accepted. An independent Python grammar oracle (seed 2026122511) generates 100 bracket-spacing + 72 function-name groups, 544 assertions. Frozen parent JS **37/172**, candidate **172/172**. The generated cases use Python Unicode scalar length and independent regular expression grammar, not new parser outputs. No old tests removed.

## Verification matrix

| Backend | Prior suite | Frozen public | Generated holdout | Total |
|---|---:|---:|---:|---:|
| JS | 2488 | 8 | 172 | **2668/2668** |
| Wasm | 2488 | 8 | 172 | **2668/2668** |
| Wasm-GC | 2488 | 8 | 172 | **2668/2668** |
| Native | 2488 | 8 | 172 | **2668/2668** |

不生成额外 CTS 与 holdout 时该轮常规 153 项。已实跑严格 check（零警告）、fmt、四目标独立消费者，原两份公开声明 SHA-256 不变。标准测试仍为固定独立 753 项；新生成器不入库生成结果，只入库 Python 参考生成器。运行时求值、正则及类型公开声明文件保持父版逐字不变。

## 3. Bounded lexer lookahead

原 Lexer::new 按完整输入预分配 Char 数组，即使在第2个字符已发现非法 token，也需要遍历后面全部文本。新私有 lexer 仅保留 SDK String::iter 的一个 Char lookahead 与原 scalar pos；不使用手写 UTF-16 指针，既有 token、字符串与数值语法、全部 lexer 错误消息保持原义。早期词法错误可在正确位置直接返回；**不是**把完整 parser 变为流式处理：有效输入仍构建完整 token 数组及 AST，资源开销随输入增长。此改变不承诺无限长度或任意恶意输入安全。

同一 Linux x86_64 主机、Node v24.24.0、JS release，固定冻结 benchmark entrypoint；每次相同输入并检查返回 AST 的预期形状/首选择器或预期错误，编译和输入构造、预热不计入。同一 CPU 6，旧新交替、每场景五次独立进程，50/50各通过。RSS 是进程峰值中位数（包含输入、运行时、GC等）。

| Case | Old µs | New µs | Old/new | Old RSS KiB | New RSS KiB |
|---|---:|---:|---:|---:|---:|
| ordinary | 5.65 | 4.64 | 1.22× | 60,132 | 61,252 |
| wide_union | 18,119.41 | 12,770.00 | 1.42× | 105,636 | 101,556 |
| long_name | 27,522.93 | 20,849.71 | 1.32× | 136,568 | 113,232 |
| long_escaped | 13,236.38 | 6,539.25 | 2.02× | 73,268 | 65,684 |
| long_segments | 20,480.73 | 27,658.32 | 0.74× | 110,312 | 105,940 |
| long_value_arg | 38,395.48 | 21,372.89 | 1.80× | 116,284 | 101,888 |
| early_invalid | 18,623.85 | 113.12 | 164.64× | 112,104 | 58,856 |
| late_invalid | 15,985.26 | 9,825.89 | 1.63× | 115,112 | 86,068 |
| long_number | 23,775.50 | 12,910.43 | 1.84× | 77,156 | 65,520 |
| deep_function | 9,501.43 | 8,459.74 | 1.12× | 63,692 | 62,016 |

`early_invalid` 为 `$#` 后附 300,000 emoji，旧新均须准确报 scalar offset 1 的 LexError。此特殊输入有明显时空收益，**不是正常查询通用加速**。第一轮长18,000分段中位数退化，且主机并行负载导致绝对时间显著波动；保留此负面测量，而不挑选丢弃。改用同机另一个固定 CPU 3、每组七次交替作为正常场景复测；21/21各成功：

| Case | Old µs | New µs | Old/new | Old RSS KiB | New RSS KiB |
|---|---:|---:|---:|---:|---:|
| long_segments | 13,605.97 | 10,471.49 | 1.30× | 107,892 | 104,700 |
| ordinary | 3.12 | 2.50 | 1.25× | 60,228 | 59,120 |
| wide_union | 15,456.76 | 5,946.85 | 2.60× | 104,820 | 101,376 |

复测中三类有效输入未见持续显著回退；原5次的长分段回退仍如实保留。其他平台的性能没有据此推断。没有更改原 benchmark 查询或为错误答案记加速。

## 4. Reproduce

保留 [前轮验证](comparison.md) 的固定 CTS、八个独立生成器，再生成第九独立语法 holdout：

```sh
# 先按 validation.md 生成固定 753 项社区 CTS
for generator in tools/make_*holdout.py; do python3 "$generator"; done
moon fmt
moon check --deny-warn -j 1
for target in js wasm wasm-gc native; do
  moon test --target "$target" -j 1 || break
done
moon info
python3 tools/consumer_smoke.py --library . --workdir /tmp/jsonpath-consumer-smoke
```

在父版独立 clone 和候选 clone 中复制相同 `cmd/parser_consumer_bench`，分别 `moon build --release --target js -j 1 cmd/parser_consumer_bench`。用库的同源比较器：

```sh
taskset -c 6 python3 tools/compare_traversal_benchmark.py /path/parent/parser_consumer_bench.js /path/candidate/parser_consumer_bench.js --samples 5 --cases ordinary wide_union long_name long_escaped long_segments long_value_arg early_invalid late_invalid long_number deep_function
taskset -c 3 python3 tools/compare_traversal_benchmark.py /path/parent/parser_consumer_bench.js /path/candidate/parser_consumer_bench.js --samples 7 --cases long_segments ordinary wide_union
```

全国/赛方评分没有参与本轮测量；这是工程正确性和离线运行验证。
