# 维护与复现

## 2026-12-30 · 从网页生成代码、命令和回归测试

[支付排障](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)的「生成代码与测试」可一次下载完整项目。在线和离线共用生成器，依赖已发布的 0.4.0，无需更新库。[复现步骤](docs/browser-playground.md#把查询带回项目)与[同场景三种写法](docs/developer-workflow.md)分别覆盖导出和筛选函数。付款样本的加速比仍引用原始 Git 版本，勿外推为发行包或开发工时提升。

## 2026-12-30 · Mooncakes 0.4.0 已发布

[发行源码 1a4e577](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/1a4e5777746185fb57a63d5da0991b11a1f2c6aa) 与[公开下载](docs/registry-release.md)的 136 个文件一致。使用 `moon add midasilagan45-cyber/jsonpath@0.4.0` 安装。下方旧记录中的版本状态按各自日期保留。复跑 CTS 时指定 0.4.0 下载包，离线 `--replay` 仍指向 0.3.3 历史对照。

## 2026-12-30 · 复核交付版

[支付逐条输出](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments&view=matches)与[独立正则](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html#example=unicode)使用 [14ad0da](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/14ad0da0da969133356e94676827dd10bf9cbc43) 的代码。[四端完整验收](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52674604693)各 4,749 项通过。[部署记录](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52674602518)对应的 12 个文件逐字节复核一致。下载包完整解压后可直接打开 `index.html`。离线包共 206,411 字节，SHA-256 为 `0eacd0d3c66498364cee5691bd231705ccca8c0bac83467104e65926af3ac6a9`。

只需 Python 3.10+ 即可执行 `python3 tools/compare_iregexp.py --extended --replay`。对照中的 `E` 表示接口返回错误。原始九组和[速度记录](docs/iregexp-runs.md)保留原口径。Git 版、[公开安装记录](docs/registry-release.md)与 [0.4.0 发行包](docs/distribution.md)分别核对。

## 2026-12-30 · 逐条输出与命中序号

构建网页后运行 `node tools/test_browser_launch.mjs --check-cli` 和[浏览器回归](docs/browser-playground.md#可选的浏览器回归)。不要把命中序号当成输入行号。支付示例中第 2、3 条错误同属第 3 笔请求。确认纯文本模式也能据序号定位，空结果不占行，数组不拆开，大整数不经过 JavaScript 数值转换。改动浏览器桥接层后同时重建站点和离线包。

## 2026-12-30 · 从 JSONL 结果回到原文

[中文操作与测试命令](docs/browser-playground.md)包含普通卡片、精确数字、最长 256 行的浏览器预览和离线版。先把光标放进查询框改一个字，确认上方对照和旧结果撤掉，查询框留在原位。执行原查询后分别从第 2、3 行定位、返回，确认焦点和数字原文。大文件继续用 CLI。修改着色时核查尾换行、缩放、强制颜色、隐藏原文层时的原生文字，以及首次结果与后续帧的时间。行号只用于界面，复制内容与 CLI 契约不受影响。

## 2026-12-30 · 复核短模式扫描与退回通用引擎的开销

见[独立子包四端复测](docs/iregexp-runs.md)。首要回归点是 Wasm-GC 上复用带中间无上界重复的规则，首次两轮旧版较快，另一次相同产物的结果有波动。核对两边构建输入、实际运行的计时对象、90% 至 110% 之外的重复对照及原始观测。检查新规则时同时覆盖重叠、跨代理对、无效量词与状态预算。若改动发行文件，要同步重建包、摘要和四端外部项目。0.4.0 的注册表下载与候选包已核对一致。

## 2026-12-29 · 站点首屏

先运行 `bash tools/build_browser_demo.sh`，再运行 `bash tools/stage_browser_demo.sh ../preview` 生成新的页面目录。源码预览保留多个模块，部署版每页只有 HTML 和同源 Worker 两个启动请求。离线 ZIP 保留原来的独立文件形式。若改动引擎、示例、界面或打包逻辑，重跑[浏览器回归和首次查询计时](docs/browser-playground.md#可选的浏览器回归)。计时记录标识当时的构建输入，两侧须在同一源码上生成。

## 2026-12-29 · 浏览器布局与回查

[浏览器回归](docs/browser-playground.md#可选的浏览器回归)分别检查预览目录和完整解压的离线包。回查前对照行号和路径，成功后显示服务名，编辑或报错时清除说明。测试时保留键盘恢复、低动效与复制原文检查。README 的[预览图](docs/browser-preview.png)来自 1180 像素宽的实际支付页，截取页顶至工作区上缘。若更新首屏或示例，须在查询结束后重新截图。页面与截图均不进 Mooncakes 发布包。

## 2026-12-29 · 独立正则的字符与速度

运行 `python3 tools/compare_iregexp.py --replay` 复查四端的 180 个判断和单列的 120 个定位试验。两库不一致的整组模式禁止混入速度表。新增 [Unicode 示例](docs/browser-playground.md#直接试一个扩展汉字)和[四组扩展计时](docs/iregexp-results.md)。保留两组直接传参落后的数据，优化前先验证额外模式和不同输入，不改变原有 Thompson NFA 的错误偏移和资源上限。正式包仍锁定在已验证的 0.3.3，Git 版另测。网页改动不改变 Mooncakes ZIP。

## 2026-12-29 · 支付误报回查

首页和支付直达使用同一份 [JSONL 模拟输入](examples/payment-traces.jsonl)。检查两条查询逐行得到 1、1、2 与 1、0、2，回查第 2 行，再返回原文档和模式。更换样本时同步检查 [Worker](web/worker.mjs)、[界面测试](tools/test_browser_launch.mjs)与 [离线实际执行](tools/test_offline_workers.mjs)。回查必须按行区分相同路径。编辑输入、取消或报错时不得保留示例结论。语法、存在、首值模式不显示命中数对照。

## 2026-12-29 · 离线演示

先运行 `bash tools/build_browser_demo.sh`，再运行 `bash tools/stage_browser_demo.sh ../new-site`，目标目录须为新目录。复核两份 HTML 相互跳转、支付误报路径、复制、取消、横向溢出与离线首屏。离线引擎需要适配编译器输出的 ES 导出名，打包脚本遇到未知结构会拒绝生成。仅在暂存的在线页面加入下载入口，避免给离线用户展示无效链接。保留七份许可与声明文件。

## 2026-12-29 · 发行包复查

[0.4.0 本地包](docs/distribution.md)固定版本与摘要。先跑 `python3 tools/check_distribution.py`，再用同一 ZIP 做独立正则与四端 CTS 对照。`--exact` 仅用于核对原始 ZIP。换文件系统重打包时，两个对照脚本用 `--repacked` 检查全部路径和内容。`--distribution` 与 `--registry` 始终检查完整 ZIP。构建临时工作区时将自有包置于调用项目之外，避免 SDK 同步注册表依赖时用缓存替换它。不要改动 [0.3.3 对照的依赖锁](tools/bench_support.py)。包内文件发生变化须重新检查 ZIP 摘要、版本、许可、示例和四端构建。

正式发行以[公开回读](docs/registry-release.md)为准。若目标版本已经存在，先核对索引、实际下载和安装结果，不重复发布。将 `moon add`、`moonx` 和 Native 安装放在新目录里复核。主库指南的 `moonx`、`moon add` 和独立正则程序另用匿名的 0.3.3 复核，便于尚未同步新版本的使用者运行。JSONL 端到端试验 E1 未达门槛，保留原有实现。

## 2026-12-29 · 短路径与同一版本复测

执行 `python3 tools/bench_singular.py --reference` 离线重算[五种取值和三条筛选](docs/selector-performance.md)。加 `--check-source e0e738e` 核对生产库的被测版本。只有默认注册表、短名称与整数下标走该准备过程。改动时先跑 [value_path_wbtest.mbt](value_path_wbtest.mbt)，再跑四端和完整验收。检查回调顺序、路径重复、空白错误位置、越界和复用后文档变化。复查整条 JSONL 命令时需另计启动、读写和 JSON 解析。

## 2026-12-29 · 只导入正则的浏览器应用

[独立页面](docs/browser-playground.md)从 `cmd/iregexp_demo` 单独编译。修改示例时同时核对 [MoonBit 函数](cmd/iregexp_demo/bridge.mbt)与页面复制内容，保留标量位置到 UTF-16 的转换。`bash tools/build_browser_demo.sh` 检查构建依赖、输入边界、结果和 Worker 生命周期。发布时用 `bash tools/stage_browser_demo.sh` 暂存两套引擎与许可证，生成的 JS 不入库。

## 2026-12-29 · 独立正则与 JS 堆检查

[独立调用对照](docs/iregexp-comparison.md)区分 0.3.3、Git 和 MoonJSON 0.8.0。先复算三份记录，再用 `python3 tools/check_iregexp_heap.py` 检查 JS 编译对象与动态查询注册表。在 JS 持久保留字面前缀时必须与原字符串脱离。只改键不足以防止编译对象引用整份输入。后续修改可用[通用状态图对照](tools/make_nesting_holdout.py)和[重叠匹配测试](iregexp/literal_tail_test.mbt)排查语义差异。

## 2026-12-29 · 支付筛选的三种写法

[开发者示例](docs/developer-workflow.md)中的三个函数是实际测试输入。执行 `python3 tools/compare_workflows.py --target all --out ../workflow-check`，已有固定版本缓存时可加 `--offline`。换一个新目录即可复跑。核对输出和行数分开展示，编译器或示例调整后以新报告为准。计时数据仍见[四端基准](docs/prepare-once.md)，不能据此推算人效。

## 2026-12-29 · 场景复现

先看[可切换的三条查询](docs/browser-playground.md)，再看[完整 OpenAPI 文件](docs/openapi-example.md)。实验台的对照表读取 `af22e95` 固定归档。切换查询时重新执行浏览器引擎，报告不跟随自定义查询。静态网站与 Git 仓库分别部署，更新后核对线上文件和本地构建结果。

## 2026-12-29 · 独立正则包

[中文指南](iregexp/README.md)也是外部应用的源代码。改动指南后运行 `python3 tools/check_iregexp_consumer.py`。每次提交的四端 CI 走本地工作区，单独加 `--registry` 才使用公开发行包。只导入子包和只下载子包是两件事。支付日志性能记录见 [PR #26](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/26)。

## 2026-12-29 · 验收复核

[线上交互页基线](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/25)的速度表对应 2972e2f。新一轮[逐份编译记录](docs/prepare-once.md)可在本次源码运行 python3 tools/report_scenarios.py --once-study --check-source af22e95 复核。独立样本优先查单索引，演示优先核对整串匹配与子串搜索。发布包仍为 0.3.3。

## 2026-12-28 · 版本边界

| 对象 | 复查入口 |
|---|---|
| 已发布包 | [Mooncakes 0.3.3](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.3.3)，[匿名消费验证](docs/registry-release.md) |
| 源码 | [三场景示例](docs/worked-examples.md)已随 [PR #13](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/13) 合入。后续源码修复不能归到已发布包 |
| 验收 | [项目书对照](contest_rules.md)、[实验记录](experiments.md)、[检查清单](SUBMISSION_CHECKLIST.md) |

## 从仓库根目录复跑

使用 MoonBit SDK、Python 3.10+、Node.js、Bash 和 Native 编译环境。在干净副本中生成接口，便于发现意外变化。

```sh
set -eu
moon fmt --check
for target in js wasm wasm-gc native
do
  moon check --target "$target" --deny-warn --frozen
  moon build --target "$target" --deny-warn --frozen
  moon test --target "$target" --deny-warn --frozen
done
moon info --frozen
git diff --exit-code -- '*.mbti'
python3 tools/check_examples.py
python3 -m unittest discover -s tools -p 'test_*.py'
bash tools/build_browser_demo.sh
```

完整验收还需固定的 CTS 和 Unicode 数据，按[完整矩阵](.github/workflows/full-conformance.yml)校验 SHA-256。验收程序只读指定源码版本，在独立目录中生成语料。保留报告中的源码版本、命令、各端计数和错误输出。

## 本轮关注点

复查复杂过滤中的宿主回调，再把标准对照与三个申报场景放到同一条可复现路径上。性能优化先固定样本和门槛，保留未领先项。文档、源码、注册表包和浏览器部署分别核验。

## 2026-12-28 16:25 (UTC+8) · 回调与示例

- [PR #14](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/14) 合入 `3d7c329`。本地 35 步验收通过，[完整合规矩阵](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52253755787)四端各 4,695/4,695。
- [PR #15](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/15) 合入 `9e67a23`。[常规 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52255318065)包含 `python3 tools/check_examples.py --demo`、原有示例检查与独立正则程序。演示默认 JS，四端可分别指定。
- 网页的三份输入由同一个检查模块提供。构建后应检查标注的 JSONL 第 2 行、两个同名路径、两个 TLS 节点及大数复制。站点只在静态部署和线上回查之后才与新源码对应。
- 下一项为独立发布包的符合性及性能对照。开发版优化需先通过正确性、双基线计时和产物体积验证，不能将开发版数据写入已发布版本。

## 2026-12-28 16:50 (UTC+8) · 在线演示与过滤实验

- [PR #16](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/16) 合入 `d6954b0`。[主线 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52258732235)和 [Pages](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52258782152) 成功。公开网址 14 个资源均返回 200，并与本地静态产物逐字节一致。在线复验了 7 个示例、6 种模式、路径回查、错误定位、大数文本及移动布局。
- [JS 两项合取](docs/js-conjunction.md)只改求值器内部。切换版本时注意 `9e67a23` 为计时基线，`d6954b0` 在此基础上增加浏览器功能，二者的库求值代码相同。已发布的 0.3.3 不包含此项优化。
- 对照已发布的库时单列版本、值和路径。在提交新的接口说明前先用同一份 CTS 复核发行包，避免把主线优化归入注册表版本。

## 2026-12-28 17:04 (UTC+8) · 发行包对照

- [PR #17](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/17) 的受审源码对应 `eac06e6`。本地四端各 277 个常规测试、4,704 个完整测试，35 个验收步骤通过。额外的 JSONPath 582 项和 I-Regexp 337 项在四端也全部通过。两组消费者的输出摘要在各自的四端分别相同。
- [发行包实测](docs/release-comparison.md)含 0.3.3 和 MoonJSON 0.8.0 的值、规范化路径与解析结果。`--replay` 不联网，从归档重算。`--target all --out 新目录` 会构建独立项目。不要把五份应用输入计进 CTS 分母。
- 浏览器的机读输出与示例复用 CLI 输入。更新求值器后，重新构建并对照发布页面上的引擎。后续的性能比较仍要注明查询形状、编译阶段、输入和未领先项。

## 2026-12-28 17:27 (UTC+8) · 四端计时

- [PR #18](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/18) 合入 `4e11f4d`，[主线 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52264735559) 成功。重建两个公开安装包的四端结果与归档内 3,032 条观测逐字节相同。
- [原始业务场景](docs/scenario-timings.md)以 `86ce61f` 为源码候选，0.3.3 作同产物重复对照，MoonJSON 0.8.0 作同机对照。源码引擎与 `4e11f4d` 相同。使用 `python3 tools/report_scenarios.py` 可离线复核已保存的结果。
- 优先检查两轮都落后的支付字符串调用。后续优化应在同一公开 API、同一输入与双基线下重新计时，另用独立数据确认，不能将本轮数字归于后来的版本。

## 2026-12-28 21:10 (UTC+8) · 支付日志

- [PR #19](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/19) 合入 `8c53c3e`，[主线 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52299771977) 成功。原始基线使用固定的 `86ce61f`，四端逐份支付查询均落后。
- [短正则版本](docs/payment-match.md)将三份支付记录的 Native 外部分配请求从 823 降至 404。只改默认函数的内部调度，独立正则入口、公开签名与自定义函数覆盖规则保持原状。
- 对照当前 Git 版本时使用 `python3 tools/bench_scenarios.py --git-control --payments --target all --out ../payments`。对 MoonJSON 的领先要求每轮至少 8 组且配对耗时比至少 1.05。后续优先检查默认函数注册和每份文档重复解析的成本。

## 2026-12-28 21:51 (UTC+8) · 逐份查询

- [PR #20](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/20) 合入 `930de15`。[主线 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52304616294)、[全量](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52304685998)、[Pages](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52304729059) 成功。部署的 14 个资源逐字节核对一致。
- [紧凑过滤语法树](docs/field-filter.md)保留了 24 项三场景和 12 项 OpenAPI 记录。支付逐份调用的配对耗时比为 1.88–2.47×，四端均两轮各 10/10 组胜出。`python3 tools/report_scenarios.py --field-study` 可离线重算。已发布的 0.3.3 没有这些改动。
- 后续优先复核纯索引和配置递归的直接调用。需要保留显式函数表、错误对象一致性与通用解析路径。

## 2026-12-28 22:34 (UTC+8) · 递归成员与复算

- [PR #21](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/21) 合入 `f1441bb`。[主线 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52311731102)、[完整合规](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52311840519) 和 [Pages](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52311911642) 通过，部署时核对 14 份静态文件与四种宽度的页面操作。
- 运行 `python3 tools/report_scenarios.py --walk-study` 重算[三场景与另四条 OpenAPI 查询](docs/descendant-filter.md)。直接支付与直接配置四端均领先。三场景中本库 24 项均达领先门槛，合计赢得 479/480 组。本次源码实验没有更新 Mooncakes 0.3.3。
- 继续检查预编译查询的支付开销与显式注册表覆盖，保留索引和逻辑或作独立对照。

## 2026-12-28 23:07 UTC+8 · 复用支付与递归查询

- [PR #22](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/22) 已合入 `3cbf8d6`，主分支 CI、完整合规与 Pages 部署通过。Windows 核验新旧各 90 份文件，线上 14 份资源与本地一致。
- 本轮[三组对照](docs/prepared-field.md)随库保存。项目三场景支付直接 80/80、复用 80/80 组快于 MoonJSON。独立 OpenAPI 复用 16 项领先。重新准备后只查一次仍有 4 项未决。复算命令为 `python3 tools/report_scenarios.py --prepared-study`，在完整克隆中追加 `--check-source 2972e2f` 核对源码。
- 已发布版仍为 0.3.3。下一步按项目书 §2 保留 JSONL 逐行结果，同时让 CLI 可直接打印匹配的错误记录。对照独立 OpenAPI 的直接索引与逻辑或，用原始记录判断是否值得改动。

## 2026-12-28 23:22 UTC+8 · 逐命中输出

- [PR #23](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/23) 通过八项检查，主分支为 [2972e2f](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/2972e2ff32e170f2e027de1c852054966f4f59cf)。三场景直接与预编译对照固定在该版，使用 `python3 tools/report_scenarios.py --prepared-study --check-source 2972e2f`。之后的输入清单包含更新的 CLI，不能用变更后的 HEAD 复核这个旧归档。
- 当前 Git CLI 使用 [`--jsonl --mode matches`](docs/worked-examples.md) 直接输出每条命中。`values` 保留输入行号和空结果，`nodes` 可定位行内路径。运行 `python3 tools/check_examples.py --demo` 对照两种输出。已发布包仍为 0.3.3，未发布此选项。
- 测试重点为一行的多个命中、无命中、故障顺序和退出码。Wasm-GC 仅支持内联输入，写失败时宿主可能中止。后续可用浏览器直接打开支付示例，保持输入本地处理。独立 OpenAPI 的单索引直接查询和逻辑或仍需要性能对照。

## 2026-12-28 23:40 UTC+8 · 浏览器支付入口

- [PR #24](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/24) 已合入 [6329212](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/632921246ad7518af889e3f949dbe7615cd8c621)。[常规 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52327694624) 与[完整验收](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52327762116)通过。四端本地常规各 301 项，扩展各 4,728 项，示例 58 项，Python 77 项。
- [网页复现](docs/browser-playground.md)用 `bash tools/build_browser_demo.sh`。从固定实验生成对照表。只需运行 `python3 tools/report_scenarios.py --prepared-study` 即可复算。若核对构建输入，请在完整仓库注明 `--check-source 2972e2f`。线上展示用的固定版本不能用于声称后续实现已提速。
- 后续重点是每份文档重新编译的支付查询。对照时保留直接查询、预编译后复用以及独立样本，并复核注册表覆盖、异常诊断、不同文档和查询对象重入。
