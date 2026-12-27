# 浏览器 JSONPath 实验台

实验台使用 MoonBit JS 后端编译的同一查询库。界面只负责输入与显示，不重新实现 JSONPath。浏览器中的独立 Web Worker 执行解析和求值，输入的 JSON 不发送到服务器。

## 从源码运行

需要 MoonBit SDK、Node.js 和 Python 3。仓库根目录执行：

```sh
bash tools/build_browser_demo.sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory web
```

打开 `http://127.0.0.1:4173/`。构建命令会生成 `web/engine.mjs` 并执行 19 项接口测试；其余四个网页文件是静态界面源代码。直接以 `file://` 打开会受浏览器模块加载限制，请通过 HTTP 服务访问。

## 四个可复现实例

- 商品价格过滤：两个标题 `Systems`、`Databases`，Nodes 模式同时返回 `$['store']['book'][0]['title']` 与 `$['store']['book'][2]['title']`。
- 配置审查：`owner` 为 JSON null 的服务是 `worker`；省略 `owner` 的 `legacy` 不匹配。First 模式区分缺值与实际 null，Exists 模式检测存在性。
- 日志筛查：I-Regexp `ERROR|WARN` 匹配 `disk full` 和 `slow`。
- 重复索引：`$.events[4,0,4,-1].id` 依次返回 `E, A, E, E`，保留顺序及重复位置。

Nodes、Paths、Values、First、Exists、Check 六种输出模式可以使用相同输入切换。无匹配为有效结果；语法无效或 JSON 无效时返回结构化错误。

## 演示边界

演示限制文档 65,536 字符、查询 1,024 字符、JSON 结构 5,000 个节点，并在匹配估算过大时拒绝。首次 Worker 资源加载最多等待 20 秒；加载完成后启动独立的 Worker 执行超时（3 秒），超时会终止，结果上限 262,144 字符。这些是交互界面保护措施，不是库或 CLI 的通用限制。大文件及流式 JSON Lines 请用命令行工具。此例不需要外部服务、密钥或账号。

静态发布时使用 `bash tools/stage_browser_demo.sh /path/to/new-output`，只包含五个必需的网页资产及项目、Unicode 和 MoonBit core 等许可证/声明，不打包源码之外的个人文件。SDK 不在默认目录时，可显式设置 `MOONBIT_CORE_DIR`。
