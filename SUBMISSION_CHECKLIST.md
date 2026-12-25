# MoonBit 十二月线上开源黑客松 · 项目验收清单

项目：`moon_jsonpath`，RFC 9535 JSONPath 与 RFC 9485 I-Regexp 的纯 MoonBit 开源实现。

公开仓库：[midasilagan45-cyber/moon_jsonpath](https://github.com/midasilagan45-cyber/moon_jsonpath)。软件采用 Apache-2.0 许可证，与标准测试及 Unicode 数据有关的第三方许可见 `third_party/`。

## 可复现的交付证据

截至 2026-12-25，已核对公开数字边界提交 [b15e34d](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/b15e34d3bca931700117522d23321d4f6d919901)。在该公开版本基础上的本次 Unicode 正则交付完成以下本地工程验证；公开仓库实际接收及赛事验收状态另行核对：

- [x] 主要实现语言为 MoonBit；运行时无外部软件包依赖。
- [x] 公开仓库保留连续提交历史，历次优化与取舍有独立记录。
- [x] 双语 README、可运行的 `cmd/main` 演示和 API 使用示例。
- [x] 常规离线 JS 测试 174/174；严格静态检查和格式检查通过。
- [x] 生成固定上游测试与独立离线测试后，JS、Wasm、Wasm-GC、Native 各 3,290/3,290 通过。
- [x] 独立外部 consumer 的真实模块导入、严格 check/build/run 与原 CLI 演示四目标通过；公开包接口摘要未变。
- [x] 外部基准、固定输入、正确性检查、失败原型和性能权衡见 [验证记录](docs/validation.md) 与 [最新 Unicode 正则验证](docs/iregexp-unicode-integrity.md)。
- [x] 开发过程中的生成器与基准可复现；不会把本地测试结果宣称为比赛评分或官方认证。

```sh
moon check --deny-warn
moon test
moon run cmd/main
# 按 docs/validation.md 和 docs/iregexp-unicode-integrity.md 生成完整回归，再逐目标运行
```

## 赛事手续（与代码验收分开）

以下为赛事要求，个人账号及报名状态须由参赛者核对，不在公开仓库保存个人证件、收款信息或登录凭据。

- [ ] 提交参赛信息、公开仓库地址及项目说明；确认资格审核结果。
- [ ] 用报名时相同的 GitHub 账号注册并登录 [MoonBit365](https://seekmoon.moonbitlang.com/)。
- [ ] 加入赛事官方交流群，将群昵称改为本人 GitHub ID。
- [ ] 按赛事通知的时间和方式提交验收材料，并确认接收及审核状态。

本期项目支持为初审通过后的 300 元等值 MoonBit365 Token，以及完成开发并通过验收后的 500 元现金。季度、半年度、年度评选另行进行；奖励是否发放以及具体日程以赛事通知为准。

- [赛事官方主页](https://moonbitlang.github.io/Hackathon2026/)
- [赛事章程](https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd)
- [报名入口](https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg)
