# 扩展独立合规审查 / Extended independent conformance audits

这是对正式 **0.2.5** 库行为的额外独立测试，不是新版功能、官方认证或比赛评分。固定上游 CTS 753 例与原完整回归 4657/4657（各目标）仍按原验收入口复现；以下额外专项分开统计，不重复计入原完整回归。

| 独立专项 | JS | Wasm | Wasm-GC | Native |
| --- | ---: | ---: | ---: | ---: |
| RFC 9535 文法近邻与强类型组合 | 582/582 | 582/582 | 582/582 | 582/582 |
| RFC 9485 I-Regexp 语言、Unicode 与边界 | 337/337 | 337/337 | 337/337 | 337/337 |

- JSONPath：独立原始字符文法参考器先对固定上游 753 例分类无差异，再生成 582 个不重复的近邻查询；277 合法、305 非法，合法查询同时比对真实值和规范化路径。另以四个发布模式的公共 API 消费程序运行同一数据，输出与诊断逐字段且逐字节一致（stdout SHA-256 `e218a1e896e59aa79453d57ceffbd4a335f39f143d43678c987d48d21431e40c`）。
- I-Regexp：独立标量文法与正则语言导数（不同于项目的 Thompson NFA），固定 Unicode 17.0.0 分类原始数据，构造 336 个混合模式（169 合法、167 非法）和 11,262 个文本匹配/搜索检查，另有独立动态 JSONPath 组合管道。四个 release 消费程序匹配结果、错误类别与标量偏移逐字段且逐字节一致（stdout SHA-256 `1ccee19bff61e320bd8f1c2c1ec28866bc8eb06f617cec2d8201d43cd7c817e7`）。

这些独立参考程序覆盖的是选定的生成语料，不替代规范本身、不为任意输入提供形式化证明，也不以增加测试数量为理由发布无意义版本。专项未复现需要修复的生产缺陷，继续使用 0.2.5 的现有功能和边界。

## 一键复现

需要 Git、Python 3、Node.js、MoonBit SDK（含 moonrun），原始数据和固定版本请参阅 [一键验收说明](acceptance-runner.md)：

```sh
python3 tools/verify_extended_audits.py \
  --cts /path/to/cts.json \
  --unicode /path/to/DerivedGeneralCategory.txt \
  --out /tmp/jsonpath-extended-audit-new
```

默认验证当前已提交 Git 快照。脚本先检查两份固定输入 SHA-256，在独立输出目录生成语料、MoonBit 单测与消费者，原工作树不受修改；严格检查实测测试数量、退出状态和实际消费者输出。所有生成语料、原始 stdout/stderr、每目标测试日志及分项报告保留在指定输出新目录。若任何步骤失败，保留日志并返回非零；不联网、不需要授权账号。Optional `--revision` 可指定要验证的 Git commit。不同 SDK 或 Python 版本需以实际结果为准。

独立参考源码位于 [tools/independent-audits/jsonpath](../tools/independent-audits/jsonpath) 和 [tools/independent-audits/iregexp](../tools/independent-audits/iregexp)，仅用于离线测试，不属于库运行时依赖。
