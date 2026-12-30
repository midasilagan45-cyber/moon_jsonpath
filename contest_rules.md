# 项目书逐条对照表

依据 2026-12-27 修订稿。用可复查的行为和工程证据验收。这里的通过数来自指定版本、输入和环境，不能换算成赛事排名、官方认证或线上分数。

| 项目书承诺 | 当前完成度与证据 | 对照同类方案还差什么 | 下一步验证 |
|---|---|---|---|
| §1 纯 MoonBit、零第三方包依赖 | 已实现。[模块声明](moon.mod)与[包声明](moon.pkg)使用当前 SDK 格式 | 使用者需要分清运行时依赖和开发工具 | 让对照程序留在独立临时模块，核查消费端依赖树 |
| §2 RFC 9535 名称、通配、索引、切片、递归和过滤 | 已覆盖。[固定 CTS](tools/make_cts_tests.py) 753 项，核对值、位置及直接与预编译入口。另有独立生成测试 | 通过有限语料不能证明所有边界安全 | [0.4.0 与 0.8.0](docs/registry-release.md) 已逐条比较值、位置与非法查询。上游版本变化后独立复测 |
| §2 值、节点、规范化路径、首值、存在性 | 已实现。[公开接口](pkg.generated.mbti)区分空结果与 JSON null | [MoonJSON 0.8.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path) 也提供 `Path::select_located` | 从同名商品回查各自位置。[完整 OpenAPI 示例](docs/openapi-example.md)另外核对带斜线和花括号的路径 |
| §2 五个标准函数和强类型扩展 | 已实现。[注册表](functions.mbt)和[运行期类型测试](runtime_registry_value_type_test.mbt) | 宿主回调可改变公开数组，纯标准测试不覆盖 | 回调截短时检查直接与深层求值、调用次序和剩余选择器 |
| §2、§3 独立 RFC 9485 子包、Unicode 和 Thompson NFA | [子包](iregexp/)可独立导入。[中文实验台](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html)直接对比整串校验与搜索。量词上限 1,000，展开状态上限 200,000 | 共用发行模块，独立导入不等于独立下载 | [中文接入指南](iregexp/README.md)的外部应用仅导入子包。四端核对实际构建产物、完整输出、Unicode 与资源拒绝 |
| §2、§3 独立字符串匹配开销 | [逐条传入模式](docs/iregexp-runs.md)，Git 版在八组固定任务、四端 32 项中均达到快于 MoonJSON 0.8.0 的门槛 | 9 项有同程序波动。[扩展自测](docs/iregexp-results.md#工单编号的最少位数)每端 260 项，补充平面字面量和省略上界的量词有差异。这两组均不计时。0.3.3 发行包的服务名对照落后 | [堆探针](tools/check_iregexp_heap.py)复核缓存未保留整份输入。更换规则后复测直接和复用入口 |
| §2 商品筛选 | [商品目录](examples/catalog.json)含多级分类，根数组中两件同名商品命中 | 项目书查询只访问根 products | 并列演示值与位置，嵌套数组另用递归查询 |
| §2 支付日志 | [JSONL](examples/payment-traces.jsonl)每行一请求，按行命中 1、0、2 个 span。Git CLI 支持[每条错误单独一行](docs/worked-examples.md) | `matches` 不带行号，`values` 和 `nodes` 保留行号与空结果 | [支付排障首屏](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)可点击 `repay-api`，按行号与路径回到原始节点。返回后切换匹配条件，核查三行数量。点任意结果的「定位原文」查看完整请求，原始输出也支持输入行号。切到[只看命中](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments&view=matches)，核对第 2、3 条的来源。再将每条错误送入标准输入查服务名 |
| §2 配置审计 | [配置](examples/environments.json)返回两个显式关闭 TLS 的节点。新增[递归成员过滤](field_filter.mbt)及 12,000 层深度验证 | 仅匹配布尔值 false，不能据此判断实际网络连接 | 保留缺失、字符串、null 与层间顺序对照，显示完整路径 |
| §3 Lexer、Parser、AST、解析期类型校验 | [解析器](parser.mbt)及[诊断](error.mbt)已实现 | 复杂查询中定位错误的成本 | 用错误输入验证字符位置、错误分类和修正后查询 |
| §3 流式求值、安全早停和有界正则缓存 | [求值屏障](docs/mixed-filter-barriers.md)、[缓存](regex_cache.mbt)和深层测试已具备。[预编译过滤](prepared_values_wbtest.mbt)跨文档复用模式，验证回调重入与运行时覆盖 | 性能优化可能跳过回调、改变短路或增加常驻开销 | 只合入保持回调顺序并通过对照的实现 |
| §1、§4 与 MoonJSON 实测对照和针对性优化 | [五条取值与三条场景查询](docs/selector-performance.md)分两组测量，60/60 和 36/36 达门槛，支付 240/240 组用时更短 | 两组各 5 项有同版波动。库耗时不能预测命令行端到端时间 | 用整条 JSONL 命令复核启动、读取、查询和输出成本 |
| §4 JS、Wasm、Wasm-GC、Native 全量及 CI | [常规矩阵](.github/workflows/ci.yml)每次推送与 PR 执行。[扩展矩阵](.github/workflows/full-conformance.yml)单独运行 | 数量门槛需要跟随新增测试调整 | 保存每端测试数、完整日志和提交链接 |
| §2、§4 支付筛选与规则修改 | [三种写法](docs/developer-workflow.md)四端共 504 次结果核对，Git CLI 另做 8 次 | 两库示例行数相同，行数无法预测开发时间 | 用真实需求变更复核结果、位置和改动范围，单独列明适用场景 |
| §4 CLI、JSONL、Unicode、长数字、输出故障 | [验收脚本](tools/verify_acceptance.py)和[场景测试](tools/check_examples.py)可复跑 | Wasm-GC 只接收内联输入，另三端实测文件和标准输入 | 单独列出各端覆盖和进程退出结果 |
| §4 示例在受限网络下演示 | [在线版每页用两个请求启动](docs/browser-playground.md#从打开页面到首个结果)。[离线 ZIP](docs/browser-playground.md)包含两页、两份编译引擎和许可 | 部分浏览器策略会禁用本地 Worker | [浏览器检查](tools/check_browser_layout.mjs)覆盖 32 种宽度。在新会话断网打开，复核触控、键盘、行号、路径和返回 |
| §4 Mooncakes 匿名消费、许可证和复现 | [已发布 0.4.0](docs/registry-release.md)，匿名下载的 136 个文件与源码逐字节一致，四端独立应用通过。[Apache-2.0](LICENSE) 与[第三方声明](NOTICE) | [压缩包验证](docs/distribution.md)区分原始 ZIP 与本机重打包。Native 安装实测环境为 Linux x86-64 | 用 `--registry` 复核独立正则导入，用公开 ZIP 复跑 CTS |
| §4、§5 文档、示例和公开仓库 | [三场景命令](docs/worked-examples.md)、[源码](https://github.com/midasilagan45-cyber/moon_jsonpath)和[浏览器入口](https://midasilagan45-cyber.github.io/moon_jsonpath/)已提供 | 在线对照限定历史版本和固定样本，不能代表编辑后的查询 | [支付报告](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments&view=bench)保留逐份编译的未决项和测量波动。后续换版时逐项复算归档并重新核对网页 |

## 规则与边界

- 2026-12-29 核对[赛事说明](https://moonbitlang.github.io/Hackathon2026/)与[章程阶段三](https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd)。验收范围包括发布到 Mooncakes。对照对象 MoonJSON 是已有的生态库。项目的独立正则包、零第三方依赖、标准边界和实测结果分别列证，不能从性能对照推断对方是否参赛。保留可解释的代码、持续开发记录、开源许可和复现步骤。资格、时间和最终评审以主办方通知为准。
- 继续限定在申报范围内。性能实验独立于正确性验收。公开对照必须注明版本、输入、方法、局限和未领先项。
- 复现入口见[验收清单](SUBMISSION_CHECKLIST.md)、[实验记录](experiments.md)及[当前版本说明](handoff.md)。新增的验证脚本和对照依赖不进入库依赖图。
