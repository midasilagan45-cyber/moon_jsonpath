# 一键独立验收 / Acceptance runner

`tools/verify_acceptance.py` 是评审及用户可直接运行的本地验收入口，不依赖第三方 Python 包或在线 CI，不使用账号、令牌或网络访问。需要已安装的 MoonBit SDK（包含 `moon`、`moonrun`）、Node.js、Git、Python 3.10+ 和 Native 目标构建工具。当前 Linux 已验证 SDK 版本见每份 `sdk-version.log`；其他系统的具体 SDK/编译器兼容性以实际运行结果为准。

## 快速验收 / Regular mode

```sh
python3 tools/verify_acceptance.py
```

默认创建一个新的临时证据目录并保留它，终端会显示路径；也可以指定一个尚不存在且在源码仓库外的 `--out` 目录。读取 Git **已提交 HEAD**，忽略未提交和未追踪文件（报告记录是否存在未提交的已追踪改动）；因此在测试一个本地修改前，先在独立分支提交该修改。不会编译、格式化、删除或覆盖原工作树，不会改变当前分支，也不会推送代码。

依次运行格式检查、四目标 `moon check --deny-warn --frozen -j 1` 和 `moon test --deny-warn --frozen -j 1`，独立 CLI 真实进程套件、真实外部 consumer 与日志/配置审计应用。每个阶段用真实退出状态及相应结构化断言判断成功，要求 0.2.6 已核实的四目标常规单测每端至少234项、零失败；CLI 逐目标满足下表实际验证下限，不能用一个目标的新增测试抵消另一目标漏跑；两个独立消费者各四端的真实检查/构建/运行记录、报告和公共接口校验一致，以及受版本控制的快照字节不变。失败将明确返回非零状态；不会只因为工具打印了某个成功字符串而把失败步骤认作通过。

## 完整验收 / Full mode

准备以下两份公开、固定输入（原始授权见 `third_party/`；不要替换为最新 main）：

- [JSONPath compliance test suite `cts.json` fixed revision](https://raw.githubusercontent.com/jsonpath-standard/jsonpath-compliance-test-suite/9c3681e0822c4ac3c806c5c9b07c3737bc7d82be/cts.json)
- [Unicode 17.0.0 DerivedGeneralCategory.txt](https://www.unicode.org/Public/17.0.0/ucd/extracted/DerivedGeneralCategory.txt)

```sh
python3 tools/verify_acceptance.py \
  --cts /path/to/cts.json \
  --unicode /path/to/DerivedGeneralCategory.txt \
  --out /tmp/jsonpath-full-new
```

两项都必须提供；程序不会联网下载或更新输入。调用仓库既有固定 hash 校验生成器，将 CTS、已提交的全部确定性 holdout、Unicode 独立 oracle 和混合查询 oracle 生成到隔离快照，核对重建 Unicode 表与已提交文件 SHA-256 一致。然后在四目标各执行至少4,661项、全部通过的完整回归，并运行常规模式中的真实 CLI 与外部应用门禁。这些是 0.2.6 实际通过的最低验收线；未来增加合法测试不必修改门槛，不将本地测试等同于比赛评分，也不保证任意输入及未来 SDK 完全无缺陷。

## 每个目标独立门槛 / Per-target floors

| 实际 CLI 进程组 | JS | Wasm | Wasm-GC | Native |
| --- | ---: | ---: | ---: | ---: |
| 单文档 | 63 | 65 | 56 | 63 |
| JSON Lines | 39 | 41 | 29 | 39 |
| 长查询 Unicode | 14 | 14 | 13 | 14 |
| 长十进制文档 | 162 | 162 | 144 | 162 |
| 输出故障与慢消费者（Linux /dev/full） | 14 | 13 | 10 | 13 |

总数必须和每端报告之和相等，目标不能重复或缺失。跨 64 KiB 输入块的 file/stdin 独立检查额外要求 JS、Native、线性 Wasm 各 56/56，合计 168/168；Wasm-GC 不支持该输入方式，因此不计入该专项。保留固定语料清单、逐进程原始结果和实际构建产物 SHA-256；即使 Python 开启优化模式也不可跳过。真实输出故障组另按宿主能力验证：runner 独立检查 POSIX 和 Linux `/dev/full`，与测试工具报告匹配；其他宿主仅要求实际支持的故障用例（POSIX 无 `/dev/full` 每端至少5项，非 POSIX 每端至少2项），不伪称运行了不可用的故障设备。测试脚本仍必须真实成功退出。

验收规则的负向单元测试可单独运行（仅验证报告检查逻辑，不是 MoonBit 运行时测试）：

```sh
python3 -m unittest discover -s tools -p test_verify_acceptance.py
python3 -O -m unittest discover -s tools -p test_query_io_boundary_smoke.py
```

## 结果与失败路径 / Evidence

`report.json` 包含准确 Git commit、模式、源工作树是否存在未提交的已跟踪变化、完整模式输入 SHA-256、每步真实退出状态/耗时/日志名、四目标测试数、各组 CLI 进程总数、逐目标实际计数/最低门槛及独立断言。`io-boundary/` 保留跨块读取专项的原始记录和构建日志。`consumer/` 和 `audit-application/` 目录保留独立项目和逐目标日志，`checkout/` 是用于验收的隔离源码以及构建产物。若任一步失败，会立即记录失败并保留当前结果；权威状态为程序的退出码与报告 `status`，不是部分阶段 PASS 行。测试完成且不再需要证据时，用户可以删除这个单独创建的证据目录，原源码无须清理。

可用 `--moon`、`--moonrun`、`--node` 指定已安装工具位置，或环境变量 `MOON_BIN`、`MOONRUN_BIN`、`NODE_BIN`；`--timeout` 设置每步上限（默认900秒）。这不是隔离沙箱。仅在自己信任的代码、SDK 和公开固定输入上执行。


## 独立扩展专项（可选）

相同固定CTS与Unicode文件也可交给 `tools/verify_extended_audits.py`，独立生成并复现 RFC 9535 文法及 RFC 9485 正则语言专项；不重复计入上述固定完整回归。详见[额外审查与复现](extended-audits.md)。
