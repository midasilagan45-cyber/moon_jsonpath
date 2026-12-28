# JSONPath 浏览器实验台

[打开实验台](https://midasilagan45-cyber.github.io/moon_jsonpath/) · [对照本地 CLI 原始结果](worked-examples.md) · [I-Regexp 示例](../examples/iregexp/main.mbt)

浏览器在独立 Web Worker 中执行由 MoonBit 编译的 JS 引擎。编辑的文档和查询保留在本页，不经服务器执行。切换示例、重置或重新载入页面会丢弃当前编辑。请用合成数据演示。

## 三分钟试用

| 操作 | 观察结果 |
| --- | --- |
| 选择「商品筛选」，分别点击两个“素描本”下的路径 | 原始下标是 0 和 3。每条路径都可作为查询重新执行。点击「返回上次查询」还原原来的筛选 |
| 选择「支付排障」，切换「原始输出」 | 三个请求逐行命中 1、0、2 个 span，第二行仍有输出。把 `match` 改成 `search`，观察 `repay-api` 是否出现 |
| 支付示例中切换到节点，点击第三行的路径 | 查询切换到该行的原始 JSON 并定位一个节点。返回时还原完整 JSONL 及原查询 |
| 选择「配置审计」，把 `false` 改成 `"false"` 再执行 | 原来选中两个关闭 TLS 的对象，修改后只选中一个写成字符串的配置 |
| 输入 `$["😀"]#`，执行后点击「定位错误」 | 选中非法字符 `#`。查询偏移按 Unicode 标量计，选区已换算为浏览器使用的 UTF-16 单位 |

输出模式支持节点、值、路径、首值、存在性和语法检查。按 Ctrl 或 ⌘ 加 Enter 执行。修改文档或表达式会取消旧查询并清空旧结果。语法检查只验证查询。更多示例保留图书价格、字段缺失与 null、正则筛选及重复索引。

## 用支付示例读对照表

[打开支付排障](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)先看三份输入的命中结果。展开「四端性能对照」或[直达支付报告](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments&view=bench)，切换直接查询、预编译后复用和逐份编译再查。每行有两轮数据。以 JS 直接查询为例，第一轮的 2.091× 表示十组中 MoonJSON 耗时除以本库耗时的中位数，10/10 表示十组均由本库用时更短。第二轮用旧版 `3cbf8d6` 的同一程序做两次对照，配对中位比为 1.173，超出预定范围，因此保留测量波动提示。

- 查询区的毫秒数是浏览器刚运行的结果。表内的数字来自 [Git 2972e2f 的固定实验](prepared-field.md)，使用同一批预设输入及表达式，比较只返回值的库调用。商品和配置默认展示节点，表内不计生成路径的成本。每张表内两轮用同一刻度，切换样本或调用方式时以标明的满格数值为准。
- 选择上方三个主示例会同步对照样本。单独切换表格、改写表达式或输入不会让本地实测数据变成对新查询的测量。逐份编译的支付案例只有 Wasm-GC 达到领先门槛。
- 直达链接仅在打开页面时识别 `#example=locations`、`#example=payments`、`#example=endpoints` 及各自追加的 `&view=bench`。直达报告时焦点落在报告标题，按 Tab 即可选择样本。无效片段回到商品示例。页面不从链接填入自定义查询或文档，不把编辑内容写回 URL，也不会在页面已打开后因片段变化覆盖草稿。

## 数据、输出与边界

- 构建脚本从 `examples/` 读取三份原始输入，与命令行演示共用查询表达式。网页资产不包含这些用例的标准答案。
- JSONL 预览按 LF 或 CRLF 划分物理行。非空输入中的空白行、行首 BOM 和无效 JSON 会报告首个出错行。本页一次性显示整批结果。处理流式输入、保留首个错误前的成功输出请用 [CLI](query-cli.md)。
- 预览使用引擎返回的 JSON。若再次序列化可能改变数字或成员顺序，则直接显示并复制引擎原文。数值比较采用库的 binary64 语义。此保护不会还原引擎在解析时已规范化的数字。单文档首值模式的无匹配结果带有 `"found":false` 和 `"value":null`，判定时请检查 `found`。
- 文档最多 65,536 个 UTF-16 单位，查询最多 1,024 个。批量最多 256 条，每个文档最多 5,000 个 JSON 节点。结果估算过大时提前拒绝。单次响应和批量输出均设有 262,144 单位的限制。大于 100 个匹配、100 行或 32,768 单位的结果只显示文本。缩进可能超预算时使用紧凑 JSON。`first` 和 `exists` 只显示是否命中，批量模式统计命中的行数。
- 引擎加载超时 20 秒，加载完成后执行超时 3 秒。计时只涵盖 Worker 的本次运算及结果转换。浏览器预览耗时不应用于比较其他库的查询速度。

## 在本地构建

安装 MoonBit SDK、Node.js、Python 3.10+ 和 Bash，在仓库根目录运行下列命令。

```sh
bash tools/build_browser_demo.sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory web
```

打开 `http://127.0.0.1:4173/`。构建生成 `web/engine.mjs` 和 `web/samples.mjs`，执行[引擎契约](../tools/test_browser_demo.mjs)、[示例与 JSONL](../tools/test_browser_examples.mjs)、[直达链接与对照表](../tools/test_browser_launch.mjs)及 [Worker 生命周期](../tools/test_browser_worker_lifecycle.mjs)测试。浏览器模块需要 HTTP(S) 服务。

运行 `bash tools/stage_browser_demo.sh /path/to/new-output` 可在新目录暂存静态资产和许可证声明。SDK 不在默认目录时，可指定 `MOONBIT_CORE_DIR`。
