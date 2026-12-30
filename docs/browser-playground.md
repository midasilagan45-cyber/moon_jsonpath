# JSONPath 与独立正则实验台

[打开实验台](https://midasilagan45-cyber.github.io/moon_jsonpath/) · [对照本地 CLI 原始结果](worked-examples.md) · [打开独立正则实验台](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html)

浏览器在独立 Web Worker 中执行由 MoonBit 编译的 JS 引擎。编辑的文档和查询保留在本页，不经服务器执行。切换示例、重置或重新载入页面会丢弃当前编辑。请用合成数据演示。

## 无需安装的离线演示

[下载离线 ZIP](https://midasilagan45-cyber.github.io/moon_jsonpath/moon-jsonpath-offline.zip)，先完整解压，再用现代浏览器打开 `index.html` 或 `iregexp.html`。两页带有各自的 MoonBit 引擎，断开网络也能修改规则、查询数据、切换示例和回查路径。页内标明的 GitHub 文档、源码等外部链接需要联网。

在线和离线使用同一份编译结果。离线页嵌入样例、样式及引擎，在本页创建独立 Worker，无需本地 HTTP 服务器。脚本和样式都受内容摘要限制。若浏览器或管理策略阻止本地 Worker，请用在线版或下文的本地 HTTP 预览。两者使用相同的输入上限。

## 三分钟试用

| 操作 | 观察结果 |
| --- | --- |
| 点击首页第二行的 `repay-api` 或「回查第 2 行原文」 | 第二笔模拟请求的 `repay-api` 含有 `pay-`，但前面多了 `re`。按行号及路径 `$['spans'][0]` 回查，服务返回 `refused`。点击「返回上次查询」恢复三行输入 |
| 选择「商品筛选」，分别点击两个“素描本”下的路径，再试「只看价格」 | 原始下标是 0 和 3。每条路径都可作为查询重新执行。点击「返回上次查询」还原原来的筛选。去掉库存条件后，还会出现零库存的橡皮和未标库存的墨水 |
| 选择「支付排障」，点击「search 子串」 | 三行命中数从 1、0、2 变成 1、1、2。第二行变色，新增的是 `repay-api`。点击「match 整串」还原 |
| 选中「search 子串」，输出模式选「节点」，点击第二行路径 | 按 `$['spans'][0]` 回查第二笔请求的报错。返回时还原完整 JSONL 及原查询 |
| 选择「配置审计」，点击「字符串 "false"」 | 原来选中两个关闭 TLS 的对象，修改后只选中一个写成字符串的配置 |
| 输入 `$["😀"]#`，执行后点击「定位错误」 | 选中非法字符 `#`。查询偏移按 Unicode 标量计，选区已换算为浏览器使用的 UTF-16 单位 |

**只用键盘也能试。** 从「回查第 2 行原文」按 Tab 到 `repay-api`，按 Enter 查看原文。焦点会落到返回按钮，再按 Enter 恢复原查询和匹配方式。长结果可从「复制」按 Tab 进入明细区，再用 PageDown 翻页。

**首页的数字从哪里来？** 默认打开支付排障。在值、节点、路径三种模式下，Worker 用同一份模拟日志分别执行整串和子串查询，再逐行比对规范化路径，找出多报的节点。每行都是独立文档，相同的路径可能出现在不同的行。编辑区旁的耗时只计当前查询，额外两次对照不计入。编辑样本后，首页的结论会消失。

只有预设输入和对应的两条表达式可以切换对照。切换时会重新执行 MoonBit 查询，保留当前输出模式。连续两次查询均已完成，且输出为节点、值或路径时，箭头显示匹配数的前后变化。逐行输入还会标出数量发生变化的行。这个标记只比较数量，不比较内容。编辑或回查时切换按钮会隐藏，避免覆盖自己的输入。

输出模式支持节点、值、路径、首值、存在性和语法检查。按 Ctrl 或 ⌘ 加 Enter 执行。修改文档或表达式会取消旧查询并清空旧结果。语法检查只验证查询。更多示例保留图书价格、字段缺失与 null、正则筛选及重复索引。

## 直接试一个扩展汉字

[打开扩展汉字示例](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html#example=unicode)，也可以在离线正则页点「试试扩展汉字」。新标签页使用固定文本，原页的输入会保留。

| 规则 | 整串命中 | 子串命中 | 核对方法 |
|---|---:|---:|---|
| 扩展汉字 | 1 | 2 | 查找 `𠮷`，只有 U+20BB7 和以它开头的 `𠮷野` 能被搜到 |
| 常用汉字 | 1 | 2 | 查找 `吉`，命中换成 U+5409 和 `吉野`，数量不变 |
| 单个字符 | 4 | 6 | `.` 对两个单字和另外两个单字符都能整串命中，两个双字文本只有子串命中 |

结果中长度不超过 8 个 UTF-16 码元的非空文本会附上码点。可以直接核对系统字体无法显示的字。页面只运行本库。[公开包对照](iregexp-results.md)另列两个包的实测结果。输入 `𠮷[` 后点「定位到规则」可检查错误位置。

## 不用 JSON，直接校验一批服务名

从页首「正则子库」打开[独立正则实验台](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html)。切换规则会保留测试文本并重新运行。每一行同时给出 `full_match` 整串匹配和 `search` 子串搜索的结果。浅黄色行表示两者的判断有区别。

| 选择规则 | 整串命中 | 子串命中 | 为什么 |
|---|---|---|---|
| Unicode 字母 `pay-\p{L}+` | 2 | 4 | `pay-支付` 通过整串校验。`repay-api` 多了开头的 `re`，`pay-app2` 多了末尾的数字，只有子串命中 |
| 任意后缀 `pay-.*` | 5 | 6 | 与支付排障的服务名规则相同，允许 `pay-` 后为空。点号不匹配回车和换行 |
| 英文小写 `pay-[a-z]+` | 1 | 3 | 只接受 `a` 到 `z`，`pay-支付` 不再命中 |

输入 `🙂[` 后按 Enter，点击「定位到规则」，应选中没有闭合的 `[`。改完文本可按 Ctrl 或 ⌘ 加 Enter 再运行。点击「恢复示例」还原六行，展开「复制 MoonBit 函数」查看[实际编译的函数](../cmd/iregexp_demo/bridge.mbt)，再按[中文指南](../iregexp/README.md)接入子包。

[网页入口包](../cmd/iregexp_demo/moon.pkg)只导入 `/iregexp`。一批文本只编译一次模式。每次运行使用独立 Worker，输入不写入链接。按换行切分，空行也会校验。页面上限为 64 行，规则与原文分别最多 512 和 16,384 个 UTF-16 码元。加载与运行分别限时 20 秒和 3 秒。这些页面限制与[库的资源上限](../iregexp/README.md)分开。

## 用支付示例读对照表

[打开支付排障](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)先看三份输入的命中结果。点击页首「四端实测」或[直达支付报告](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments&view=bench)，切换直接查询、预编译后复用和逐份编译再查。每行有两轮数据。以 JS 直接查询为例，第一轮的 2.163× 表示十组中 MoonJSON 耗时除以本库耗时的中位数，10/10 表示十组均由本库用时更短。切换到「预编译后复用」，第二轮用旧版 `6329212` 的同一程序做两次对照，JS 配对中位比为 0.884，超出预定范围，因此保留测量波动提示。

- 查询区的毫秒数是浏览器刚运行的结果。表内的数字来自 [Git af22e95 的固定实验](prepare-once.md)，使用同一批预设输入及表达式，比较只返回值的库调用。商品和配置默认展示节点，表内不计生成路径的成本。每张表内两轮用同一刻度，切换样本或调用方式时以标明的满格数值为准。
- 选择上方三个主示例会同步对照样本。单独切换表格、改写表达式或输入不会让本地实测数据变成对新查询的测量。表内的支付查询固定使用 `match`。逐份编译的支付样本在[上一轮实验](prepared-field.md)中只有 Wasm-GC 达到领先门槛，本轮四端均达到门槛。
- 直达链接仅在打开页面时识别 `#example=locations`、`#example=payments`、`#example=endpoints` 及各自追加的 `&view=bench`。直达报告时焦点落在报告标题，按 Tab 即可选择样本。空片段默认打开支付排障，无法识别的非空片段回到商品示例。页面不从链接填入自定义查询或文档，不把编辑内容写回 URL，也不会在页面已打开后因片段变化覆盖草稿。

## 数据、输出与边界

- 构建脚本从 `examples/` 读取三份原始输入，与命令行演示共用查询表达式。网页资产不包含这些用例的标准答案。
- JSONL 预览按 LF 或 CRLF 划分物理行。非空输入中的空白行、行首 BOM 和无效 JSON 会报告首个出错行。本页一次性显示整批结果。处理流式输入、保留首个错误前的成功输出请用 [CLI](query-cli.md)。
- 短结果卡片用不同颜色区分键名、字符串和其他值。着色以已有的序列化文本为准，每次最多标出 512 处，超过 1,024 个 UTF-16 码元的单个预览保持纯文本。复制和原始输出不带颜色。
- 预览使用引擎返回的 JSON。若再次序列化可能改变数字或成员顺序，则直接显示并复制引擎原文。数值比较采用库的 binary64 语义。此保护不会还原引擎在解析时已规范化的数字。单文档首值模式的无匹配结果带有 `"found":false` 和 `"value":null`，判定时请检查 `found`。
- 文档最多 65,536 个 UTF-16 单位，查询最多 1,024 个。批量最多 256 条，每个文档最多 5,000 个 JSON 节点。结果估算过大时提前拒绝。单次响应和批量输出均设有 262,144 单位的限制。大于 100 个匹配、100 行或 32,768 单位的结果只显示文本。缩进可能超预算时使用紧凑 JSON。`first` 和 `exists` 只显示是否命中，批量模式统计命中的行数。
- 引擎加载超时 20 秒，加载完成后执行超时 3 秒。计时只涵盖 Worker 的本次运算及结果转换。浏览器预览耗时不应用于比较其他库的查询速度。

## 在本地构建

安装 MoonBit SDK、Node.js、Python 3.10+ 和 Bash，在仓库根目录运行下列命令。

```sh
bash tools/build_browser_demo.sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory web
```

打开 `http://127.0.0.1:4173/`。独立正则页位于 `http://127.0.0.1:4173/iregexp.html`。构建生成 `web/engine.mjs`、`web/iregexp-engine.mjs` 和 `web/samples.mjs`，执行[引擎契约](../tools/test_browser_demo.mjs)、[示例与 JSONL](../tools/test_browser_examples.mjs)、[直达链接与对照表](../tools/test_browser_launch.mjs)、[Worker 生命周期](../tools/test_browser_worker_lifecycle.mjs)及[独立子包与校验结果](../tools/test_browser_iregexp.mjs)测试。源码目录的模块化预览需要 HTTP(S) 服务，离线包可以直接从文件打开。

运行 `bash tools/stage_browser_demo.sh /path/to/new-output` 会在新目录生成静态网页、许可声明和 `moon-jsonpath-offline.zip`。[打包脚本](../tools/offline_demo.py)把在线演示生成为两份 HTML 及各自的 Worker。ZIP 内只包含两页、使用说明和许可文件。[离线测试](../tools/test_offline_workers.mjs)从生成的 ZIP 取出两个引擎，核对 3 个场景的 6 种模式、坏行提示、正则匹配及样式与脚本的 SHA-256。SDK 不在默认目录时，可指定 `MOONBIT_CORE_DIR`。

### 可选的浏览器回归

请先完成上节的构建，确保 `../preview` 和 `../preview-offline` 尚未创建。已装 Playwright 和匹配的 Chromium 时，在仓库根目录执行下面的命令。脚本需要 Node 能解析 `playwright-core`，供布局检查和下方的启动计时使用。构建 MoonBit 包和打开演示均不需要安装它。

```sh
bash tools/stage_browser_demo.sh ../preview
python3 -m zipfile -e ../preview/moon-jsonpath-offline.zip ../preview-offline
node tools/check_browser_layout.mjs ../preview
node tools/check_browser_layout.mjs ../preview-offline --offline
```

[检查脚本](../tools/check_browser_layout.mjs)分别读取本机静态文件和断网解压页。三种查询场景及两种正则示例各测 32 个视口宽度，另外用触控与键盘回查误报、恢复原查询、滚动长结果。测试使用 Chromium 的模拟视口，不覆盖所有真机、字体或浏览器。

### 从打开页面到首个结果

在线页把样式、示例和界面脚本放进 HTML。浏览器随后只需请求一个同源 Worker。支付页的首次请求数从 7 个减到 2 个，正则页从 6 个减到 2 个。两页分别使用各自的 MoonBit 引擎。每次查询仍启动独立 Worker，运行超时可以终止。离线包保留同一份 Worker 代码，把它放在本地文件里。

要复测，先在同一份源码上按上节构建并生成 `../preview`，避免混用其他版本的站点。然后运行 `node tools/bench_browser_startup.mjs ../preview`。需要与布局检查相同的 Playwright 环境。下表为 [Git `a2f8c2f`](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/a2f8c2f73c1c39fbf867a0ddced6025f46028aa6) 的[本地配对记录](browser-startup.json)中位数，单位为毫秒。更换引擎或界面后，构建文件摘要及实测耗时会改变。

| 页面 | 每次响应额外延迟 | 模块化预览出结果 | 打包站点出结果 | 打包更快 | 首次内容绘制，预览 → 打包 |
|---|---:|---:|---:|---:|---:|
| 支付排障 | 0 | 338.5 | 296 | 10/10 | 286 → 274 |
| 独立正则 | 0 | 224.5 | 205 | 7/10 | 196 → 200 |
| 支付排障 | 90 | 874 | 473.5 | 10/10 | 446 → 370 |
| 独立正则 | 90 | 601 | 296 | 10/10 | 384 → 286 |

[计时脚本](../tools/bench_browser_startup.mjs)在 Windows、Chromium 158.0.8127.18、Node.js 26.12.1 上使用本机 HTTP、预先 gzip 压缩的响应及 `no-store`。每组交替先后顺序，每次在新浏览上下文中导航，记录成功状态写入页面的时间，并单列首次内容绘制。脚本核对支付页的行数、匹配总数和误报按钮，或正则页的整串、子串计数。按钮回查与返回由上面的布局检查覆盖。

固定延迟模型能展示减少串行请求的效果。零额外延迟下，正则页虽然更早写入结果，首次绘制的中位数却晚了 4 毫秒。数据不包含真实公网的 DNS、TLS、带宽限制或人的操作时间，也不能代替库性能测试。
