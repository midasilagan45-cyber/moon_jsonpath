# MoonBit 十二月线上开源黑客松 · 项目验收清单

项目：`moon_jsonpath`，RFC 9535 JSONPath 与 RFC 9485 I-Regexp 的纯 MoonBit 开源实现。

公开仓库：[midasilagan45-cyber/moon_jsonpath](https://github.com/midasilagan45-cyber/moon_jsonpath)。软件采用 Apache-2.0 许可证，与标准测试及 Unicode 数据有关的第三方许可见 `third_party/`。

## 四项验收导航

| 核查项 | 可直接检查的证据 |
|---|---|
| 项目完成度 | [项目书逐项对照](contest_rules.md) · [商品、支付、配置三个场景](docs/worked-examples.md) · [命令行手册](docs/query-cli.md) |
| 代码质量 | [公开接口](pkg.generated.mbti) · [逐次提交 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/workflows/ci.yml) · [完整验收](docs/acceptance-runner.md) · [独立标准语料对照](docs/release-comparison.md) |
| 开源合规性 | [提交历史](https://github.com/midasilagan45-cyber/moon_jsonpath/commits/main/) · [Apache-2.0](LICENSE) · [项目声明](NOTICE) · [测试集及 Unicode 许可](third_party/) |
| MoonBit 生态相关性 | [Mooncakes 匿名安装](docs/registry-release.md) · [单独导入 I-Regexp](iregexp/README.md) · [八组独立正则四端实测](docs/iregexp-runs.md) · [外部项目接入](docs/consumer-parser.md) |

**正则子库独立性可直接验证。** 在仓库根目录运行 `python3 tools/check_iregexp_consumer.py --target js`，应用只导入 `/iregexp`。应看到 `iregexp.core`、外部测试 4/4 和四个服务名的匹配结果。去掉 `--target js` 可复核四端。[使用本地 ZIP](docs/distribution.md) 可验证 0.4.0 包内的独立程序。只有当注册表提供 0.4.0 时，才加 `--registry` 验证公开安装。需要 Python 3.10+、MoonBit SDK 及对应后端环境。

## 三分钟验收

网络受限时，提前[下载同版离线包](https://midasilagan45-cyber.github.io/moon_jsonpath/moon-jsonpath-offline.zip)，完整解压后打开 `index.html`。两页可直接互相跳转，源码和文档的外部链接需要联网。

1. [打开支付排障](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)，点击 `repay-api` 或「回查第 2 行原文」，核对 `$['spans'][0]` 和错误码 `refused`。返回后点击「search 子串」看第二行从 0 变为 1，再切回「match 整串」。点击「商品筛选」下两个同名商品的路径回查。点击「配置审计」，比较布尔值 `false` 和字符串 `"false"`。
2. 在完整克隆中运行 `python3 tools/compare_releases.py --replay`。只需 Python 3.10+，可重算已保存的四端发行包输出。核对从 0 开始的 [CTS 编号 543](docs/release-comparison.md#八个差异)，观察字面量 `^` 对匹配结果的影响。
3. 在已准备好 MoonBit SDK、Node 和 Python 的环境中运行 `python3 tools/check_examples.py --demo`，现场验证三条查询及可独立使用的 I-Regexp。支付日志先看三条请求的 1、0、2 个命中，再看 `matches` 的三条原始 span。初次安装或编译时间取决于环境。

[点开扩展汉字演示](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html#example=unicode)。比较 `𠮷` 和 `吉` 的整串匹配，再选「单个字符」。`python3 tools/compare_iregexp.py --extended --replay` 离线复核[独立正则的四端对照](docs/iregexp-results.md#工单编号的最少位数)，检查工单编号规则被拒绝和编号不合格的区别。

执行 `python3 tools/bench_singular.py --reference` 离线复核[当前四端五条取值和三个示例场景](docs/selector-performance.md)。加 `--check-source e0e738e` 核对被测库的 Git 文件。

运行 `python3 tools/report_scenarios.py --once-study`，离线复核[三个场景的 36 项对照和独立 OpenAPI 的 16 项对照](docs/prepare-once.md)。比较 `direct-payments`、`first-payments` 和 `prepared-payments`，分别对应直接查询、逐份编译后查询和预编译后复用。库调用计时不包含 JSON 解析和 CLI 输入输出。要与[优化前的版本](docs/prepared-field.md)比较，另跑 `python3 tools/report_scenarios.py --prepared-study`。

[实际构建两个发行包](docs/release-comparison.md#从公开包重新执行)、[真实数据性能实验](docs/js-conjunction.md)与[三场景四端性能复核](docs/scenario-timings.md)可以单独运行。使用 `python3 tools/report_scenarios.py` 可从本地原始记录重算 24 项结果。加上 `--payment-study` 重算[短正则版本](docs/payment-match.md)的 24 项对照。

## 用公开文件验证查询与回查

[读取完整 Kubernetes 接口说明](docs/openapi-example.md)，按操作名选出 4 个 `PATCH /scale` 接口，逐条回查，再与按 HTTP 方法和路由独立筛选的结果核对。可选联网下载或离线复跑。这个演示使用支持文件输入的 JS、Wasm、Native 三端。

## 可复现的交付证据

已核验 SDK `moonc v1.0.0-rc3+59b6157b9`，`moon 0.1.20261218`。以下九项工程证据不代替主办方的审核结论。

| 验收项 | 评委可查看或复现的证据 |
| --- | --- |
| 1. MoonBit 为主，SDK ≥ rc3 | [模块 manifest](moon.mod)、[四端验证记录](README.md#验证--verification)及以下实际命令 |
| 2. 公开仓库和提交历史 | [仓库提交记录](https://github.com/midasilagan45-cyber/moon_jsonpath/commits/main/)、[发行源码 6e4f769](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/6e4f769f430f8dec44132e98d2622825195039ae) |
| 3. 核心功能与源码结构 | [实现结构](README.md#实现结构--source-layout)、[完整 RFC 9535 CTS 对照](docs/release-comparison.md) |
| 4. README、安装、使用与复现 | [快速开始](README.md#快速开始--quick-start)、[注册表安装](docs/registry-release.md)、[外部 consumer](docs/consumer-parser.md) |
| 5. CI 核对/构建/测试 | [工作流](.github/workflows/ci.yml)、[2026-12-28 已验证发行 CI #125](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52211286030) 对应 [6e4f769](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/6e4f769f430f8dec44132e98d2622825195039ae)；[当前 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/workflows/ci.yml) |
| 6. 可运行示例 | [`python3 tools/check_examples.py --demo`](docs/worked-examples.md) 运行三组查询和独立正则示例。README 的 `moonx` 0.3.3 命令和 Native 0.3.3 安装示例、[浏览器体验](https://midasilagan45-cyber.github.io/moon_jsonpath/)、`moon run --frozen cmd/main` |
| 7. 核心测试 | [0.3.3 完整合规 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52211400254)，每端 4,688/4,688，含 CTS 753/753；[一键验收](docs/acceptance-runner.md) |
| 8. Mooncakes | [公开 0.3.3](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3)、[匿名安装及 SHA-256](docs/registry-release.md) · [0.4.0 压缩包实测和复现命令](docs/distribution.md) |
| 9. 开源许可与来源 | [Apache-2.0](LICENSE)、[NOTICE](NOTICE)、[第三方许可目录](third_party/) |

当前 Git 版本的[各端验收下限](docs/acceptance-runner.md#每个目标独立门槛--per-target-floors)包括常规 322 项和完整 4,749 项。Linux 具备 `/dev/full` 时，四端 JSON Lines 和输出检查分别要求合计 194 项、69 项，且每端单独计数。`python3 tools/check_examples.py` 另行核对 58 个示例。

### Mooncakes 0.3.3 的历史验收记录

截至 2026-12-28，发布版本 0.3.3 对应 [6e4f769](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/6e4f769f430f8dec44132e98d2622825195039ae)，0.3.2、0.3.1、0.3.0、0.2.8、0.2.7、0.2.6、0.2.5、0.2.4 仍可安装。以下为本地与公开服务的工程验证；赛事审核及奖励状态须另行确认：

- [x] 主要实现语言为 MoonBit；运行时无外部软件包依赖。
- [x] 公开仓库保留连续提交历史，历次优化与取舍有独立记录。
- [x] 双语 README、可运行的 `cmd/main` 固定演示、`cmd/query` 实用查询CLI和API使用示例。
- [x] 常规离线测试各 261/261；严格静态检查和格式检查通过。
- [x] 生成固定上游测试与独立离线测试后，JS、Wasm、Wasm-GC、Native 各 4,688/4,688 通过。0.3.3 已提交源码快照的完整本地验收 35/35 步通过；[0.3.3 完整合规 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52211400254) 四端通过；[0.2.8 全量合规 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52119045205) 是上一版独立公开证据。
- [x] 独立外部 consumer 的真实模块导入、严格 check/build/run 与原 CLI 演示四目标通过；历次发行保持既有公开 API 函数签名兼容，提供编译 Query 首值及存在性方法；发布命名空间已与实际账号统一。
- [x] 原 CLI 进程四目标 247/247，新增 JSON Lines 进程 148/148（含文件/stdin、JSON/查询诊断、Unicode、Null/缺值及输入限制）；长 Unicode CLI 55/55、十进制文档 CLI 630/630、真实输出故障/成功 CLI 50/50；独立日志/配置审计 consumer 四目标实际 check/build/run/report 通过。详见 [CLI 可复现验收](docs/query-cli.md)。
- [x] 外部基准、固定输入、正确性检查、失败原型和性能权衡见 [验证记录](docs/validation.md)、[Unicode 正则验证](docs/iregexp-unicode-integrity.md) 、[混合查询有序屏障](docs/mixed-filter-barriers.md) 与 [运行时类型契约](docs/runtime-type-contract.md)。
- [x] [一键独立验收](docs/acceptance-runner.md) 从已提交的 Git 快照执行真实四后端检查/测试及外部消费者，保留机器可读报告和逐步日志，不改变现有工作树。
- [x] [GitHub Actions 实际 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52211286030)：四个后端的 check、build、test 全部通过，持续运行由仓库工作流触发。
- [x] 发布至 Mooncakes：[midasilagan45-cyber/jsonpath@0.3.3](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3)，公共查询与下载校验和一致；匿名新消费者四后端实际 check/run 成功（PreparedValueQuery、既有路径接口、count 及独立 I-Regexp 的 Unicode 类别查询）；Native 0.3.3 安装程序及预编译 moonx 0.3.3 均经匿名实际查询验证成功。按 `moon add midasilagan45-cyber/jsonpath@0.3.3` 安装；发布包中历史说明以[发行记录](docs/registry-release.md)补充。
- [x] [直接校验服务名](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html)使用单独编译的正则子包。`bash tools/build_browser_demo.sh` 同时核对两个页面的引擎、示例与 Worker 行为。见[复现说明](docs/browser-playground.md)。
- [x] 标准 Apache-2.0 完整许可及原有署名 NOTICE；GitHub 识别 Apache License 2.0，独立匿名下载许可证字节一致。
- [x] 开发过程中的生成器与基准可复现；不会把本地测试结果宣称为比赛评分或官方认证。

```sh
python3 tools/verify_acceptance.py
# 或分别执行：
moon check --deny-warn
moon test
moon run cmd/main
python3 tools/query_cli_smoke.py --library .
python3 tools/query_jsonl_smoke.py --library .
python3 tools/consumer_workflows.py --library . --workdir /tmp/jsonpath-audit-consumer
# 按 docs/validation.md、docs/iregexp-unicode-integrity.md 和 docs/mixed-filter-barriers.md 生成完整回归，再逐目标运行
```

## 赛事手续（与代码验收分开）

以下为赛事要求，个人账号及报名状态须由参赛者核对，不在公开仓库保存个人证件、收款信息或登录凭据。

- [ ] 提交参赛信息、公开仓库地址及项目说明；确认资格审核结果。
- [ ] 用报名时相同的 GitHub 账号注册并登录 [MoonBit365](https://seekmoon.moonbitlang.com/)。
- [ ] 加入赛事官方交流群，将群昵称改为本人 GitHub ID。
- [ ] 核对赛事验收通知。按收到的十二月赛通知转述，已通过初审者无需另交表格，保持公开仓库开发。计划以北京时间 2026-12-31 23:59 的仓库快照验收，2027 年 1 月第一周开展。[官网](https://moonbitlang.github.io/Hackathon2026/)未列具体验收时刻，以主办方最新通知为准。

本期项目支持为初审通过后的 300 元等值 MoonBit365 Token，以及完成开发并通过验收后的 500 元现金。季度、半年度、年度评选另行进行；奖励是否发放以及具体日程以赛事通知为准。

- [赛事官方主页](https://moonbitlang.github.io/Hackathon2026/)
- [赛事章程](https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd)
- [报名入口](https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg)
