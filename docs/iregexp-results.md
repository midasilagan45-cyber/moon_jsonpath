# 𠮷 和 吉，在正则里是同一个字吗？

**两个字的码点不同。** 用 `𠮷` 匹配 `𠮷` 应当成功，匹配 `吉` 应当失败。前者是 U+20BB7，在 UTF-16 中占两个码元，但仍是一个 Unicode 标量。这个区别在姓名、地名等字段里会影响精确查询。

[在独立正则实验台试一下](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html#example=unicode)。先看「扩展汉字」命中哪些行，再切换「常用汉字」和「单个字符」。实验台在本地运行本库的 MoonBit 引擎。下表的两库比较在独立项目中完成，复现方式见下文。

## 先看最小例子

| 模式 | 文本 | 方式 | 预期 | jsonpath 0.3.3 | MoonJSON 0.8.0 |
|---|---|---|---|---|---|
| `吉` | `吉` | 整串 | 命中 | 命中 | 命中 |
| `𠮷` | `𠮷` | 整串 | 命中 | 命中 | 未命中 |
| `𠮷` | `!𠮷` | 子串 | 命中 | 命中 | 未命中 |
| `.` | `𠮷` | 整串 | 命中 | 命中 | 命中 |
| `🌐.+` | `🌐1` | 整串 | 命中 | 命中 | 未命中 |

**差异出现在模式本身带有补充平面字面量时。** 第四行用点号匹配同一个输入，两库都能按一个字符处理。[RFC 9485 §1.1](https://www.rfc-editor.org/rfc/rfc9485.html#section-1.1) 按 Unicode 标量定义模式，[§3](https://www.rfc-editor.org/rfc/rfc9485.html#section-3) 的 `NormalChar` 包含 U+E000 到 U+10FFFF。[§4](https://www.rfc-editor.org/rfc/rfc9485.html#section-4) 规定匹配语义。

可从 [MoonJSON 0.8.0 的模式读取](https://github.com/moonbitstack/moonjson/blob/8b4876ed5e39a789de41bdb61ef84c6051f8f129/src/path/irex.mbt#L11-L17)、[普通原子分支](https://github.com/moonbitstack/moonjson/blob/8b4876ed5e39a789de41bdb61ef84c6051f8f129/src/path/irex.mbt#L133-L169)和[文本匹配](https://github.com/moonbitstack/moonjson/blob/8b4876ed5e39a789de41bdb61ef84c6051f8f129/src/path/match.mbt#L37-L80)交叉检查。测试所用 SDK 的 `StringView::at` 返回单个 `UInt16`，模式读取每次前进一步。文本端 `StringView::to_array` 返回 `Array[Char]`，按完整字符比较。一个补充平面字面量在这两端被拆成了不同数量的单位。这里只报告指定版本与入口的行为。

## 九组既有输入逐条对照

取自[独立正则基准](../tools/bench_iregexp.py)原有的四组服务名和五组额外输入。每组 20 个布尔判断。保留重复服务名和空字符串。JS、Wasm、Wasm-GC、Native 四端得到相同的各行结果，表内按单端统计。以下是项目自测，和 [JSONPath CTS](release-comparison.md) 分开。

| 模式与操作 | 预期命中 | jsonpath 0.3.3 符合预期 | MoonJSON 0.8.0 符合预期 |
|---|---:|---:|---:|
| `pay-.*` 整串 | 12 | 20 | 20 |
| `pay-.*` 子串 | 16 | 20 | 20 |
| `pay-\p{L}+` 整串 | 8 | 20 | 20 |
| `pay-\p{L}+` 子串 | 12 | 20 | 20 |
| `id:\p{Nd}+` 整串 | 8 | 20 | 20 |
| `aa\P{L}+` 子串 | 9 | 20 | 20 |
| `🌐.+` 整串 | 11 | 20 | 9 |
| `(red\|blue)-[0-9]+` 子串 | 9 | 20 | 20 |
| `[a-z]{1,3}:[a-z]+` 整串 | 3 | 20 | 20 |
| **合计** | | **180 / 180** | **169 / 180** |

- 11 条差异集中在 `🌐.+` 的 11 个预期命中，其余 9 个预期未命中两库均正确。这一整组不参与跨库速度比较。不能将这个分数外推到其他正则或所有 Unicode 文本。
- 发现差异后，另取 `a`、`吉`、`𠮷`、`🌐`、`𐐀` 五个字符。每个字符用 6 条文本分别检查字面量整串、字面量子串、点号和字面量加 `.+`，合计 120 项定位实验。两库对点号整串均给出预期结果。其余对照中，三个补充平面字面量各有 6 个不同结果。定位实验不计入上表，不属于独立抽样。
- 本库的注册表版和[含短模式优化的 Git 版](../iregexp/run_plan.mbt)分别测试逐次传入模式、编译后复用，两种方式都符合全部预期。公开发行版结果使用真正的 0.3.3 包。

## 工单编号的最少位数

规则 `ID:[0-9]{2,}/[a-z]{2,4}` 要求编号至少两位，后面跟两到四个小写字母。按整串校验，`ID:10/ok` 和 `ID:001/abc` 合格，`ID:0/en` 位数不够。开发者需要区分两种情况。编号不合格可以提示用户修改，规则本身无法执行则要先检查校验器。

[RFC 9485 第 3 节](https://www.rfc-editor.org/rfc/rfc9485.html#section-3)允许在逗号后省略上界。在独立正则入口对照时，MoonJSON 0.8.0 对 `a{2,}` 返回错误，对 `a{2}`、`a{2,4}` 和 `aa+` 给出布尔结果。将工单规则的数字部分改写成 `[0-9][0-9]+` 后，两库对这 20 条输入的判断都与预期相同。改写只用来定位差异，保留原规则的测试结果。

| 样本 | 本库 0.3.3 与 Git 版各自符合预期 | MoonJSON 0.8.0 符合预期 |
|---|---:|---:|
| 上述九组 | 180/180 | 169/180 |
| 颜色标签中的编号和后缀，子串搜索 | 20/20 | 20/20 |
| HTTP 路由里的版本号，子串搜索 | 20/20 | 20/20 |
| 工单编号与后缀，整串匹配 | 20/20 | 0/20，均返回错误 |
| 允许省略数字的批次号，整串匹配 | 20/20 | 20/20 |
| **合计，每个后端** | **260/260** | **229/260** |

这是项目自选的 13 组样本，JS、Wasm、Wasm-GC、Native 逐项结果一致。31 处差异来自两组规则。另有 172 项定位检查，包含原先的 120 项、四种写法各 8 项，以及改写后的 20 项。定位检查单独报告。新增四组只核对结果，[速度表](iregexp-runs.md)仍使用原来双方结果一致的八组。

四组新增规则只使用与 Python `re.ASCII` 语义一致的子集。预期值由测试脚本独立计算。三个外部项目分别使用本库发行包、Git 源码和 MoonJSON 发行包。传入被测程序的只有模式、匹配方式与文本。[扩展记录](iregexp-extended-results.json)用 `1` 表示匹配、`0` 表示未匹配、`E` 表示调用返回错误，错误不计作正确的未命中。程序执行失败会中止本次检查。

在仓库根目录运行第一条命令即可离线复核。第二条按同一批输入重新构建三个外部项目，需要下节所列工具。

```sh
python3 tools/compare_iregexp.py --extended --replay --details
python3 tools/compare_iregexp.py --extended --target all --out ../regexp-extended
```

## 怎么核对原始九组

在仓库根目录运行。第一条命令只需要 Python 3.10+，第二条需要 MoonBit SDK、Node.js 和 Native 构建环境。先用 `--target js` 可只运行一个后端。输出目录须为仓库外不存在的新目录。

```sh
python3 tools/compare_iregexp.py --replay --details
python3 tools/compare_iregexp.py --target all --out ../regexp-results
```

[逐项原始记录](iregexp-results.json)以字符串保留每次调用的真假结果，`1` 代表命中。`order` 给出组别顺序，每组字符顺序与[输入构造函数](../tools/bench_iregexp.py)及[补充实验](../tools/compare_iregexp.py)一致。`--details` 列出不一致的模式、文本、预期和实际值。Windows 管道若无法显示补充平面字符，会保留反斜杠转义。对应本次记录的源码可再加 `--check-source HEAD` 检查 Git 源码指纹。记录同时包含测试程序、输入、库源码和安装包指纹。

- 2026-12-29 至 30 日使用 `moon 0.1.20261218` 和 Node.js 26.12.1，构建三个独立调用项目，使用 [jsonpath/iregexp 0.3.3](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3/iregexp)、Git 的同一子包、[MoonJSON/path 0.8.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path)。本库调用 `full_match` 与 `search`，对方调用 `matches` 与 `finds`。
- [依赖锁](../tools/bench_support.py)核对版本和 ZIP 的 SHA-256。若包和注册表索引已缓存，可加 `--offline`。重新实测 Git 版本会用当前提交，工作区内改动过的库或基准文件需要先处理。
- 传给 MoonBit 的数据只含模式、调用方式和文本。独立预期由 Python 的直接相等、包含、字符分类和针对固定模式的判定生成。点号显式排除 CR 和 LF。它们只覆盖这批输入，不能当作通用的 I-Regexp 参考实现。


## 哪些规则还值得优化

**以下是优化前的记录。** [当前 Git 版的同输入复测](iregexp-runs.md)包含分支和限定长度两组，也列出了不能走短模式扫描的例子。

在上面的五组额外输入中，整组排除结果不一致的 `🌐.+`，余下四组和 MoonJSON 0.8.0 做逐次传入模式的计时。使用 [Git a6de5ec](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/a6de5ec6d47d266db5845b2c73ff5e824b33a947) 的子包，其[当时的正确性报告](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/1654612685f769f1b4cd184a9a448ddc779f014f/docs/iregexp-results.json)与本轮各项判断一致，库源码指纹不同。每格为两轮的配对中位数，计算方式是 MoonJSON 用时除以本库用时。大于 1 表示本库更快。

| 任务 | JS | Wasm | Wasm-GC | Native | 本库用时更短 |
|---|---:|---:|---:|---:|---:|
| Unicode 十进制数字整串 | 2.137 / 1.993 † | 2.568 / 2.354 | 2.751 / 2.560 | 5.471 / 5.437 | 80/80 |
| 重叠前缀子串搜索 | 2.540 / 2.753 | 2.639 / 2.455 | 2.365 / 2.321 | 6.496 / 5.846 | 80/80 |
| 颜色分支加数字子串搜索 | 0.414 / 0.398 † | 0.399 / 0.420 | 0.546 / 0.534 | 0.398 / 0.419 | 0/80 |
| 限定长度的字段整串 | 0.472 / 0.440 | 0.330 / 0.328 | 0.578 / 0.564 | 0.303 / 0.310 | 0/80 |

每轮 10 组，进程内预热后重复 4,000 批，每批 20 条，固定 CPU 2。每组包括本库直接调用、相同程序的重复对照、本库编译后复用和 MoonJSON。共 1,280 个进程。判定和[服务名对照](iregexp-comparison.md)一致。两轮中位比都达到 1.05，且每轮不少于 8 组用时更短才记为领先，反向采用同样标准。四端 16 项各有 8 项本库领先、8 项对方领先。† 表示本库同一程序间至少一轮比值落在 0.90–1.10 之外。

例如在 Native，颜色规则的每批用时中位数为本库 58.990 µs、MoonJSON 24.399 µs。本库在循环外编译一次再复用为 7.466 µs。复用改变了调用方式，所以跨库比较仍使用前两个数字。

```sh
python3 tools/bench_iregexp.py --replay docs/iregexp-extra.json.gz --check-source a6de5ec
python3 tools/bench_iregexp.py --extra --target all --out ../regexp-extra
```

第一条命令从[配对原始数据](iregexp-extra.json.gz)复算并核验源码，需要 Git 历史。浅克隆可去掉 `--check-source a6de5ec` 仅复算。第二条在 Linux 上重新计时，用当前已提交的 Git 源码。请先检查各项输出是否仍然一致。基准开始和结束时检查每一条结果，测量中累计总命中数，不符合预期会中止。
