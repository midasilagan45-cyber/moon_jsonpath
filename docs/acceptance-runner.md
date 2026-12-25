# 一键独立验收 / Acceptance runner

`tools/verify_acceptance.py` 是评审及用户可直接运行的本地验收入口，不依赖第三方 Python 包或在线 CI，不使用账号、令牌或网络访问。需要已安装的 MoonBit SDK（包含 `moon`、`moonrun`）、Node.js、Git、Python 3.10+ 和 Native 目标构建工具。当前 Linux 已验证 SDK 版本见每份 `sdk-version.log`；其他系统的具体 SDK/编译器兼容性以实际运行结果为准。

## 快速验收 / Regular mode

```sh
python3 tools/verify_acceptance.py
```

默认创建一个新的临时证据目录并保留它，终端会显示路径；也可以指定一个尚不存在且在源码仓库外的 `--out` 目录。读取 Git **已提交 HEAD**，忽略未提交和未追踪文件（报告记录是否存在未提交的已追踪改动）；因此在测试一个本地修改前，先在独立分支提交该修改。不会编译、格式化、删除或覆盖原工作树，不会改变当前分支，也不会推送代码。

依次运行格式检查、四目标 `moon check --deny-warn --frozen -j 1` 和 `moon test --deny-warn --frozen -j 1`，独立 CLI 真实进程套件、真实外部 consumer 与日志/配置审计应用。每个阶段用真实退出状态及相应结构化断言判断成功，要求四目标单测各至少193项、零失败，真实 CLI 进程至少240项、外部消费者实际输出正确，以及受版本控制的快照内容字节不变。失败将明确返回非零状态；不会只因为工具打印了某个成功字符串而把失败步骤认作通过。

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

两项都必须提供；程序不会联网下载或更新输入。调用仓库既有固定 hash 校验生成器，将 CTS、十套确定性 holdout、Unicode 独立 oracle 和混合查询 oracle 生成到隔离快照，核对重建 Unicode 表与已提交文件 SHA-256 一致。然后在四目标各执行至少3,429项、全部通过的完整回归，并运行常规模式中的真实 CLI 与外部应用门禁。数量是该版本最低验收线，不将本地测试等同于比赛评分，也不保证任意输入及未来 SDK 完全无缺陷。

## 结果与失败路径 / Evidence

`report.json` 包含准确 Git commit、模式、源工作树是否存在未提交的已跟踪变化、完整模式输入 SHA-256、每步真实退出状态/耗时/日志名、四目标测试数、CLI进程数及独立断言。`consumer/` 和 `audit-application/` 目录保留独立项目和逐目标日志，`checkout/` 是用于验收的隔离源码以及构建产物。若任一步失败，会立即记录失败并保留当前结果；权威状态为程序的退出码与报告 `status`，不是部分阶段 PASS 行。测试完成且不再需要证据时，用户可以删除这个单独创建的证据目录，原源码无须清理。

可用 `--moon`、`--moonrun`、`--node` 指定已安装工具位置，或环境变量 `MOON_BIN`、`MOONRUN_BIN`、`NODE_BIN`；`--timeout` 设置每步上限（默认900秒）。这不是隔离沙箱。仅在自己信任的代码、SDK 和公开固定输入上执行。


## 独立扩展专项（可选）

相同固定CTS与Unicode文件也可交给 `tools/verify_extended_audits.py`，独立生成并复现 RFC 9535 文法及 RFC 9485 正则语言专项；不重复计入上述固定完整回归。详见[额外审查与复现](extended-audits.md)。
