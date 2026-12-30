# Registry release / 包发布与独立安装验证

## 0.4.0 · 逐条提取 JSONL 命中与独立正则加速

[Mooncakes 0.4.0](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.4.0) 于 2026-12-30 12:32:07（北京时间）发布。官方 CLI 返回 `200 OK`，[公共清单](https://mooncakes.io/api/v0/manifest/midasilagan45-cyber/jsonpath)当时列出的最新版为 0.4.0。索引中该版未撤回。发布包对应 [1a4e577](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/1a4e5777746185fb57a63d5da0991b11a1f2c6aa)。[常规 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52677057052) 四端各 322/322，[完整验收](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52677105222) 各 4,749/4,749。

发行 ZIP 为 **201,380 字节，共 136 个文件**，SHA-256 为 `be3bead56c024c93f063c135a2ae5fd5aeac9124ae82da6eacc6231f0a704776`。独立空目录、全新 HOME 和 Mooncakes 缓存中，`moon whoami` 显示 `Not logged in`。执行 `moon add` 后，注册表索引、下载缓存和上传包的摘要相同，安装文件与发行源码逐字节一致。包内指南保留同步延迟时的 0.3.3 备用命令。

| 匿名安装后核对 | JS | Wasm | Wasm-GC | Native |
|---|---:|---:|---:|---:|
| [外部程序](../tools/consumer_smoke.mbt.txt)检查、构建、运行，输出 `CONSUMER_SMOKE_OK` | 通过 | 通过 | 通过 | 通过 |
| [公开指南](../MOONCAKES.md)的两笔请求分别得到 `["pay-db"]`、`[]` | 通过 | 通过 | 通过 | 通过 |
| 只导入 `/iregexp`，本模块仅生成 `iregexp.core` | 4/4 | 4/4 | 4/4 | 4/4 |
| 0.4.0 下载包，固定上游 JSONPath CTS | 753/753 | 753/753 | 753/753 | 753/753 |
| MoonJSON 0.8.0，同一组 CTS | 745/753 | 745/753 | 745/753 | 745/753 |

另测五份示例文档，两库每端各通过 5/5。[八个差异](release-comparison.md#八个差异)与历史归档相同。结果只覆盖这些用例和版本。速度表沿用各自标明的源码、样本和计时方法。

[直接运行 CLI](registry-cli-install.md)时，`moonx` 标准输入、`moonx` 受限文件读取与 Native 文件输入对支付示例均输出相同的三行，含末尾 LF 共 164 字节，SHA-256 为 `2fec52df5d561ff76d0fc62b7fa7c2d43982dd7fc19e79070a569cd34a2e1e2e`。环境为 Linux x86-64、MoonBit CLI 0.1.20261218、`moonc v1.0.0-rc3+59b6157b9`、Node.js 26.12.1。

### 从下载包复跑四端对照

在本仓库根目录用 Bash 执行。需要 Python 3.10+、MoonBit SDK、Node.js、Native 工具链与网络。第一条命令安装并核对公开包。第二个脚本用同一 ZIP 与锁定版本的 MoonJSON 对照。输出目录须尚不存在。

```sh
python3 tools/check_iregexp_consumer.py --registry
pkg="${MOON_HOME:-$HOME/.moon}/registry/cache/midasilagan45-cyber/jsonpath/0.4.0.zip"
python3 tools/compare_releases.py --distribution "$pkg" --target all --match-archive --out ../compare-public-040
```

`--match-archive` 要求逐项判定和原始输出摘要均与 [0.3.3 归档](release-comparison.md)相同。省略 `--distribution` 会使用历史锁定的 0.3.3。另见[从源码重打包的差异](distribution.md)。

## 0.2.3

- 包：`midasilagan45-cyber/jsonpath@0.2.3`，2026-12-25 16:53:41（北京时间）正式公开发布（HTTP 200），包括0.2.2及全部历史版本均未撤回。
- 发行源码：[704c8500bf8f0e129ab2870cc51af5d6fe8b70e4](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/704c8500bf8f0e129ab2870cc51af5d6fe8b70e4)。注册表与发布包 SHA-256 `b99e0ab9ffe9a254a67762c73016f802e7a1b1c1c56a95291120ebcd79229279`，235条目、394590字节。
- [CLI超长十进制文档兼容性](cli-document-numbers.md)：修正合法十进制指数抵消的输入边界，保留原始数字拼写、SDK语法与重复键校验、原有公开API；稳定0.2.2同一真实CLI独立矩阵340/612→612/612。
- 发行快照完整四端各4649/4649，旧CLI432/432、新612/612，两个独立真实消费者四端通过；额外118/118边界验证。[GitHub CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51758496180) 四端成功，实际各222/222。
- 新无凭据环境执行 `moon add midasilagan45-cyber/jsonpath@0.2.3` 从公共注册表下载，四目标 check/run 均输出 `CONSUMER_SMOKE_OK`；下载的 `cmd/query/document_numbers.mbt` 与精确发行源逐字节相同。

## 0.2.2

- 包：`midasilagan45-cyber/jsonpath@0.2.2`，2026-12-25 15:47:39（北京时间）正式公开发布（HTTP 200）。0.2.1、0.2.0、0.1.1、0.1.0 均未撤回。
- 发行源码：[52306e16ec5ca7432f90e71356a282ddfb1491ab](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/52306e16ec5ca7432f90e71356a282ddfb1491ab)。注册表与包 SHA-256 `10ba7e6a43744f25fd7b742d9492ab75dc7b7581917078cfc6fefd14d647bf12`（228条目、382091字节）。
- [I-Regexp 模式标量边界](iregexp-pattern-scalars.md)：拒绝孤立宿主 UTF-16 代理码元作为模式；保留合法成对字符、错误类型、公共接口以及原匹配引擎。本补丁仅为标准正确性修复。
- 发行快照完整本地四端各4644/4644；CLI 240+138+54=432/432，两套独立消费者四端通过。[正式 GitHub CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51750021280) 四端成功，实际日志各217/217。
- 从无登录凭据的新环境 `moon add midasilagan45-cyber/jsonpath@0.2.2` 实际下载安装，四目标 check/run 都输出 `CONSUMER_SMOKE_OK`，包含正则原始非法代理拒绝的精确错误位置，以及合法补充平面匹配。

## 0.2.1

- 包：`midasilagan45-cyber/jsonpath@0.2.1`，2026-12-25 15:21:54（北京时间）正式公开发布（HTTP 200）。0.2.0、0.1.1、0.1.0 均未撤回。
- 发行源码：[99698158da09a23c6c64b61d8b7ef61f80e38f34](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/99698158da09a23c6c64b61d8b7ef61f80e38f34)。注册表与包 SHA-256 `014520ec2fe82494af4975894cd3a2bbc258d1abe186f51d2ca10f54f14ca019`（225条目、378988字节）。
- 修复非 RFC 的宿主孤立 UTF-16 代理码元被接受的问题，保留合法标量和错误位置；优化长查询词法前缀及无回调的单成员比较首值/存在性查询。具体适用范围、复现和不利场景见 [lexer](lexer-spans.md) 与 [first/exists](callback-free-first.md)。公开接口不变。
- 同一发行提交的完整本地矩阵 JS/Wasm/Wasm-GC/Native 各 4642/4642，旧 CLI 240/240、JSON Lines 138/138、长 Unicode CLI 54/54，两独立消费应用四端通过。[正式 GitHub CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51746666111) 四端成功，真实日志各 215/215。
- 无凭据新环境实际执行 `moon add midasilagan45-cyber/jsonpath@0.2.1`，从公共注册表下载；独立应用四后端 check/run 均输出 `CONSUMER_SMOKE_OK`，包含公开 API 的 Unicode 孤立代理精确拒绝和4096标量键首值/存在性检查。

## 0.2.0

- 包：`midasilagan45-cyber/jsonpath@0.2.0`，2026-12-25 14:35:25（北京时间）正式公开发布（HTTP 200）；0.1.0、0.1.1 仍可安装且未撤回。
- 发行源码：[3e45d9bfc49b28942123648da7f88ca8f6d250cd](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/3e45d9bfc49b28942123648da7f88ca8f6d250cd)。注册表与上传包 SHA-256 `7ab361276f50a075960b54ce2cc7236cd8d62c9661d22e12bc9b60f465dd13e8`（206 条目、347920 字节）。
- 新增 JSON Lines 逐行查询与编译查询 `Query::eval_first`、`Query::eval_exists`，原接口保持不变；详见 [CLI 说明](query-cli.md) 与 [JSON Lines 实测对照](jsonl-release.md)。
- 发行快照独立完整验收四后端各 3668/3668 通过，旧 CLI 240/240、新 JSON Lines CLI 138/138；原有外部应用四端通过。[正式 GitHub CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51740583453) 四个后端均成功，真实日志各 204/204。
- 无登录凭据的新环境通过 `moon add midasilagan45-cyber/jsonpath@0.2.0` 从公共注册表实际下载，四后端独立应用 check/run 均输出 `CONSUMER_SMOKE_OK`，另核对新编译 API、null 与缺值。不是本地 workspace 路径映射。

## 0.1.1

- 包：`midasilagan45-cyber/jsonpath@0.1.1`，2026-12-25 14:15:16（北京时间）正式公开发布，HTTP 200；注册表同时确认 0.1.0 未撤回。
- 版本源码：[f9001ce17e2571aff182c2527bebf78daef11a07](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/f9001ce17e2571aff182c2527bebf78daef11a07)；实际注册表与包校验和 SHA-256 `8e1e9fd38ee933096536ebf50ee2ed4641501b029478af6d03a8a9914f4316cb`（200条目、334883字节）。
- 规范化路径批量输出，完整同条件性能收益及短键回退：[对照报告](normalized-path-formatting.md)。公开 API 不变。
- 实际完整验收四后端各 3662/3662，CLI 240/240，两独立外部应用四目标成功。[正式 GitHub CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51737951794) 四端 check/build/test 成功，日志确认常规 198/198 每端。
- 匿名新环境执行 `moon add midasilagan45-cyber/jsonpath@0.1.1`，从正式公共注册表下载后，JS、Wasm、Wasm-GC、Native 独立应用全部实际 check/run，均输出 `CONSUMER_SMOKE_OK`。不依赖本地 workspace 或登录凭据。

## 0.1.0（历史发行版）

- 包：`midasilagan45-cyber/jsonpath@0.1.0`，Apache-2.0，公开发布。
- 源版本：[8385bbe36b8ebf40a6de318e7a621a310a0248fa](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/8385bbe36b8ebf40a6de318e7a621a310a0248fa)。
- 2026-12-25 13:52（北京时间），Mooncakes 返回 HTTP 200；使用不带登录凭据的新环境查询该包，版本存在且未撤回。
- 注册表与上传包 SHA-256 均为 `e6160b707d771f3fd72576a78058ada95d5280d2ab8da0fdb8cf01720c223dfe`。包含195个条目、324819字节。
- 命名空间在首次发布前与实际注册表账号对齐；原查询算法和 API 函数签名不变。
- 发布前以已提交 Git 快照独立复验，四端各3429/3429、CLI240/240，独立消费者及审计应用成功。

## 从公共注册表安装

新建或进入自己的 MoonBit 项目，不需要登录 Mooncakes：

```sh
moon view midasilagan45-cyber/jsonpath --json
moon add midasilagan45-cyber/jsonpath@0.4.0
```

在 `moon.pkg` 导入：

```moonbit
import {
  "moonbitlang/core/json",
  "midasilagan45-cyber/jsonpath" @jsonpath,
  "midasilagan45-cyber/jsonpath/iregexp" @iregexp,
}
pkgtype(kind: "executable")
```

可将 [consumer_smoke.mbt.txt](../tools/consumer_smoke.mbt.txt) 复制为项目中的 `main.mbt`。执行：

```sh
moon check --target native --deny-warn --frozen
moon run --target native --frozen .
```

上述 `consumer_smoke` 是既有 API 的复现入口；历史 0.2.7 匿名安装验收结果如下。0.3.0 的新 Prepared 外部消费者与实际注册表安装回执见本页 [0.3.0 发行记录](#030--opaque-prepared-value-queries)：

| 目标 | check | run |
| --- | --- | --- |
| JS | OK | CONSUMER_SMOKE_OK |
| Wasm | OK | CONSUMER_SMOKE_OK |
| Wasm-GC | OK | CONSUMER_SMOKE_OK |
| Native | OK | CONSUMER_SMOKE_OK |

两个发行版的匿名安装均使用公共注册表下载，不是本地 workspace 路径替代。赛事实质验收及奖金仍以主办方通知为准。


## 0.2.4 · checked CLI output delivery

- 公开发布：2026-12-25 18:07:30（北京时间），Mooncakes 实际返回 `200 OK`。
- Git 源码 [c2f671e](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/c2f671ed8ea3e5fbe48d5fd23128a546649ce3b2)，包 SHA256 `2c0c057c39777b48772c5625f17ff5f455789982a44b65c6a9e2caceb6254215`，241 个成员、405616 字节，CRC 及源文件一致。独立匿名注册表查询返回 0.2.4 为最新未撤回版本，旧版本保留。完整标准 Apache-2.0 许可证及原有署名 NOTICE 随包分发。
- [四目标 GitHub CI 51767818315](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51767818315) check/build/test 均成功。独立匿名 HOME 实际 `moon add midasilagan45-cyber/jsonpath@0.2.4`，JS、Wasm、Wasm-GC、Native 均严格 check 和 run 成功，输出 CONSUMER_SMOKE_OK。真实下载 LICENSE 哈希与发行源一致。
- 正式修复为 checked CLI 输出交付；Node/Native/linear Wasm 在实际输出失败时返回 exit 3，不继续处理下一条 JSONL。核心库与公开 API 不变。真实故障测试、新48项及逐行确认的吞吐成本、Wasm-GC宿主边界见 [I/O 交付验证](cli-output-delivery.md)。

所有记录仅为公开发布和工程测试事实，赛事验收与奖励以主办方确认为准。

## 0.2.5 · scheduled array-filter callback consistency

- 公共注册表发布：2026-12-25 18:35:23（北京时间），实际 Mooncakes HTTP 200，匿名查询最新未撤回版本 0.2.5；0.2.4 及旧版本仍可安装。
- [精确源码 53bee13](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/53bee13b7f7abe4636b6b080ba5904bf418b5468)，注册表与发行 ZIP SHA256 `6053034206b9401ebfbefb815f18bba94c8fbdf2a28c24208865e8d21d101c33`，247 条目、418227 字节，CRC 与归档源文件逐字节一致。四端 [GitHub CI 51771393405](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51771393405) 实际 success。
- 修复现有深层过滤调度器接受数组元素后未重新读取被已注册宿主回调替换的实际索引槽，恢复与浅层求值一致的结果。对象迭代语义不改；不增加功能或公有 API，不承诺任意结构修改安全。见[混合过滤屏障](mixed-filter-barriers.md)。
- 独立冻结 8 项宿主回归原版四端各 4 失败，新版各 8/8；180 项额外复杂组合四端全部通过。整套固定测试每端 4657/4657（含原4649及8常规回归），240+138+54+612+48 实际 CLI 进程和两个外部 consumer 均通过。长稳态部分极短 JS 负载约 0.03–0.04 µs 的局部耗时增加，保留测量，不宣称全面提速。
- 新无登录凭据环境实际 `moon add midasilagan45-cyber/jsonpath@0.2.5` 下载后 JS、Wasm、Wasm-GC、Native 均严格 check/run 成功，输出 CONSUMER_SMOKE_OK；下载的 `eval_nested.mbt` SHA256 `726726af73e2d0625bac7a3a77300ce9a50b6cc457859a2d4dc1a10c33669467` 与正式源码逐字节相同。

## 0.2.6 · JS 动态正则缓存键的源文本保留修复

- 公共注册表实际发布：2026-12-25 20:18:24（北京时间），Mooncakes HTTP 200，匿名查询 0.2.6 为最新未撤回版本，0.2.5、0.2.4 等历史版本保持可用。
- 发布源码：commit `2686a092b0b58a0a999abac2e0b413544072af9b`；模块 ZIP SHA-256 `947af45aa8b4297292eebe50410990fa43b79619555b205db5a3d7a956a9e2cd`；注册表 checksum 精确一致。
- 固定上游 CTS、Unicode 数据和独立生成测试四端完整矩阵各 4661/4661，CLI 240+138+54+612+48，两个外部消费者；[该源码 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/51783661221) 全通过。公共 API 不变，依赖不新增。
- 旧版 JS 动态正则的有界缓存键可能借用大 JSON 源文本的字符串存储，并非无界泄漏。真实 Node 合成负载 64×2 MiB 中，强制 GC 诊断的活堆约 65.61 MB → 6.90 MB；真实堆快照的缓存相关大型源文本背板 28 → 0。自然 GC 的 160×2 MiB 混合负载峰值 RSS 中位约 460980/458700 KiB → 127056 KiB（同一旧二进制两组对照）。根独立 160×3 MiB 合成输入混合活堆 95005568 → 6931736 B，短键对照维持约 6.85 MB。均为开发者独立可复现实验，不代表所有输入都达到同等比例。
- JS 唯一短/长及无效动态键初次进入有界留存时有复制成本；七轮三臂同条件微基准中，无效唯一键相对两旧对照的每键配对中位增加约 0.803 µs、有效短唯一键约 0.341 µs、有效长唯一键约 0.501 µs。已命中路径无该复制步骤。不宣称所有场景均更快。非 JS 后端不执行该所有权复制。
- 新无登录凭据环境实测 `moon add midasilagan45-cyber/jsonpath@0.2.6` 下载后 JS、Wasm、Wasm-GC、Native 四端严格 check/run 均输出 `CONSUMER_SMOKE_OK`，包含外部动态正/负模式缓存复用。下载 `regex_cache.mbt` SHA-256 `73b7d6b10a53c21fae9bea23ddd258815bf907266e7c662d52f629b43e8a4dbf` 与发布源码逐字节一致。



## 0.2.7 · Node.js 文件与标准输入

- 公开发行：2026-12-27 13:29:03（北京时间），HTTP 200；匿名查询最新版本 0.2.7，未撤回。源码 [a364369](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/a36436958fc19f3c30e85143921e994409a80ea8)，[主分支 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52062755270) 成功，[PR #1](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/1) 八项检查通过。
- 发布 ZIP 620044 字节，SHA-256 `e1571ed75c8c359b075fafa5928403737f24da914bd48ce535ef77686e42eab2`；匿名下载、注册表元数据与发布包一致。
- Node.js CLI 新增只读文件和标准输入，支持真实 JSON Lines 输入；维持 16 MiB 上限、严格 UTF-8 和原公有 API。不支持 Wasm-GC 文件/stdin。见 [CLI 使用说明](query-cli.md)。
- 已验收的同一源码树：完整测试四端各 4661/4661；CLI 247/247、JSONL 148/148、词法 55/55、十进制文档 630/630、输出交付 50/50。
- 新无凭据环境实际执行 `moon add midasilagan45-cyber/jsonpath@0.2.7`，JS、Wasm、Wasm-GC、Native 四端严格 check/run 均输出 `CONSUMER_SMOKE_OK`。


## 0.2.8 · 延迟构造解析注册表与浏览器交互示例

- 公开发行：2026-12-27 21:56:25（北京时间），Mooncakes HTTP 200；匿名查询最新版本 0.2.8，未撤回，旧版本保留。源码 [a6128f3](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/a6128f36bb58bd97932cfddffdf5d6a261715e7e)，[主分支 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52118638757) 成功，[PR #2](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/2) 八项检查通过。
- 发布 ZIP 655352 字节，293 个文件，SHA-256 `5f34d979d786d3020b1847f783ae756a08c7e3315bcf4ad81fbfd5c32ff2ff59`；匿名下载、注册表元数据及发布包一致。包内文件逐字节核对通过。
- 四后端常规测试各 236/236，固定 CTS 与独立生成完整测试各 4663/4663（[GitHub Full Conformance](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52119045205) 四端实际成功），CLI 247/247、JSONL 148/148、词法 55/55、十进制文档 630/630、输出交付 50/50、跨块 I/O 168/168。编译浏览器引擎 19 项契约测试通过，见 [构建与运行](browser-playground.md)。
- 新无凭据环境实际执行 `moon add midasilagan45-cyber/jsonpath@0.2.8`，JS、Wasm、Wasm-GC、Native 四端严格 check/run 均输出 `CONSUMER_SMOKE_OK`。

## 0.3.0 · Opaque prepared value queries

- 公开发行：2026-12-28 02:10:28（北京时间），HTTP 200；匿名查询最新版本 0.3.0，未撤回，0.2.8 等历史版本保留。源码 [2b711de](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/2b711de2f7dd4602a49ba6ec2e8d839242c213c8)，[主分支 CI](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52149918122) 四端通过，[PR #3](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/3) 八项检查通过。
- ZIP 821466 字节、302 个成员，SHA-256 `1f3d55e76e9be2980664cbde6bb21c1722b8e3dff4465930d52bc46dd461d17e`，注册表元数据及匿名下载一致，新增源码、公开接口及 manifest 与 Git 快照一致。
- 新增可选 `PreparedValueQuery`，纯 Child Name/Index、短联合、通配符及切片路径可一次准备并复用。复杂语法使用既有求值器；不缓存输入或输出。既有公开 API 及 CLI 保持不变。[使用方式、配对性能证据、准备开销及独立留出短板](prepared-values.md)。
- 已提交快照的完整本地验收 35/35 步通过，四端各 4677/4677；CLI 247/247、JSONL 148/148、词法 55/55、文档数字 630/630、输出交付 50/50、跨块 I/O 168/168。独立消费者及审计应用四端 check/run 成功。完整固定 CTS 另行核对新准备接口四端各 753/753。
- 实际在新的无登录凭据 HOME 执行 `moon add midasilagan45-cyber/jsonpath@0.3.0`，无本地 workspace。匿名下载 ZIP 与 SHA 一致；四端实际严格 check/run 输出 `PREPARED_CONSUMER_SMOKE_OK`。另实际运行 `moonx midasilagan45-cyber/jsonpath/cmd/query@0.3.0`，并安装 Native `query` 可执行文件，均返回预期规范化路径及值。
- 发布 ZIP 内 README 保留构建时的候选状态及旧稳定版说明；以上公开注册表回执及仓库最新 README 为更新后的正式发行信息。测试结果不代表赛事认证或官方评分。

## 0.3.1 · Deduplicated Unicode category pages

- 公开发布：2026-12-28 08:12:42（北京时间），HTTP 200；新无凭据环境匿名查询最新版本 0.3.1、未撤回，历史 12 个发行版均保留。发行源码 [d51d8b1](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/d51d8b1a339ca08ce2960aa00b5dcd9f7fb437df)；[PR #6](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/6) 八项成功，[主分支 CI #99](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52192980749) 四端成功。
- Mooncakes 上载 ZIP 936,308 字节、307 成员，SHA-256 `d6c43452ff7c6b79d46eb61b0b18d85636627bc87dd53447f58952d15295ad93`；匿名下载缓存 ZIP 与注册表摘要完全一致，全部 307 个文件逐字节一致。
- 同一发行源码完整本地验收 35/35 步，四端各 4677/4677（含标准 CTS 753/753）；CLI247、JSON Lines148、lexer55、numeric630、output50、I/O168 均通过。
- 新无凭据 HOME 执行 `moon add midasilagan45-cyber/jsonpath@0.3.1`，独立消费者四端运行实际输出 `UNICODE_031_CONSUMER_SMOKE_OK`，检查 Prepared 查询复用、规范化路径与多文字系统类别；匿名 `moonx` 与 Native 安装的 CLI 返回真实预期路径及值。
- [Unicode 表去重的实测证据](unicode-page-dedup.md)：生成表与固定 UCD 全码点一致，公开 API 不变；四后端最小编译产物变小，不宣称所有负载或发行 ZIP 均领先竞品。


## 0.3.2 · Tokenizer common tail

- 公开发布：2026-12-28 09:01:37（北京时间），HTTP 200；无凭据环境查询 `latest_version=0.3.2`，未撤回。发行源码 [e4362b8](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/e4362b8ff74b06fce91a2767a03731d5215901c8)，[PR #8](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/8) 八项通过，[主分支 CI #109](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52198626448) 四端成功。
- 注册表校验和、匿名下载包、实际上传包相同：SHA-256 `86ae5b7dff524400661471677143079f96774f6cc6c91a2f9cbfcccc35b03e15`；311 个文件，1,141,029 字节。全部文件内容与公开发行源码逐字节一致、CRC 检查通过。
- 完整本地验收 35/35 步；常规各 253/253，公开 [Full Conformance #6](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52198673245) 四后端均 4680/4680（含 CTS 753/753），CLI247、JSON Lines148、lexer55、numeric630、output50、I/O168 均通过。
- 无凭据环境执行 `moon add midasilagan45-cyber/jsonpath@0.3.2` 后，独立消费者 JS、Wasm、Wasm-GC、Native 的实际 check/run 均输出 `TOKEN_032_CONSUMER_SMOKE_OK`；匿名 Native CLI 安装和查询返回精确的规范化路径和值。新版本发布后预编译 moonx 文件曾返回 HTTP 404；09:14（北京时间）重新核查，匿名 `moonx …/cmd/query@0.3.2` 实际返回预期规范化路径和值，预编译文件就绪。README 的一条命令试用、库安装与 Native 安装均可使用 0.3.2。
- [Tokenizer common tail](tokenizer-common-tail.md)：四端最小消费者产物分别缩小 5,419、1,204、335、4,360 字节；两轮 2,400 个 parser 进程的对照验证通过既定退步门槛。这是实测的发布体积改进，不是所有查询的速度优势。

## 0.3.3 · Built-in count and Unicode category dispatch

- 公开发布：2026-12-28 10:43:41（北京时间），HTTP 200；匿名注册表确认 latest_version=0.3.3，未撤回。源码 [6e4f769](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/6e4f769f430f8dec44132e98d2622825195039ae)，[PR #11](https://github.com/midasilagan45-cyber/moon_jsonpath/pull/11) 八项通过，[主分支 CI #125](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52211286030) 四端通过。
- 注册表压缩包 1,518,318 字节，SHA-256 `172d267cb61fb6253ea8858be5592d8c70501b8eef2b1cd944d0f69bedf8ebb9`；匿名下载后全部 320 个文件与发布包逐字节一致。
- 完整本地验收 35/35 步；常规各 261/261，公开 [Full Conformance #7](https://github.com/midasilagan45-cyber/moon_jsonpath/actions/runs/52211400254) 四端各 4688/4688（包含固定 CTS 753/753），CLI247、JSONL148、lexer55、numeric630、output50、I/O168 均通过。
- 无凭据环境独立安装并严格 check/run 四后端，全部输出 COUNT_033_CONSUMER_SMOKE_OK；匿名 Native 安装与预编译 moonx 0.3.3 实际查询均返回 `[{"path":"$[1]['message']","value":"failed"}]`。
- 内置 count 在受限纯查询上复用实际基数求值，保持可观察回调和运行时类型契约；非 JS 后端的 Unicode 类别名字采用精确查表。真实独立对照中 23/32 中位数领先，保留未领先项：[完整结果与复现包](count-category-optimization.md)。
