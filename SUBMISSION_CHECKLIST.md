# MoonBit 线上开源黑客松 · 十二月赛 提交清单 (Submission Checklist)

本项目已完成全部代码、测试（23/23 通过，零警告）、可运行示例、双语 README 与 Apache-2.0 许可证，并保留了清晰的连续 Git 提交记录。

Midas 只需完成以下 **4 个必须由本人操作的步骤** 即可完成报名、领取 300 元 MoonBit365 Token 并参与 500 元现金验收（及季度/半年度/年度奖金评选）：

---

## 第 1 步：推送代码到公开 GitHub 仓库

1. 在 GitHub 上新建一个**公开（Public）**仓库，例如：`moon_jsonpath`（如你的 GitHub 用户名不是 `midasilagan`，可选同步更新 `moon.mod` 中的 `name` 和 `repository` 字段）。
2. 将本机仓库 `/workspace/hackathons/moonbit-dec2026` 推送到该 GitHub 仓库：
   ```bash
   cd /workspace/hackathons/moonbit-dec2026
   git remote add origin https://github.com/<你的GitHub用户名>/moon_jsonpath.git
   git push -u origin main
   ```

---

## 第 2 步：填写官方飞书报名表

- **官方飞书报名表链接**：https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg
- **官方活动主页**：https://moonbitlang.github.io/Hackathon2026/
- **官方赛事说明文档（飞书 Wiki）**：https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd

填写参考信息：
- **项目名称**：`moon_jsonpath`（纯 MoonBit 实现的 RFC 9535 JSONPath 查询引擎与 RFC 9485 I-Regexp 正则引擎）
- **项目方向**：工具库 / 数据处理
- **公开仓库地址**：你在第 1 步创建的 GitHub 公开仓库 URL
- **项目简介**：零外部依赖的纯 MoonBit RFC 9535 JSONPath 查询引擎与 RFC 9485 I-Regexp Thompson NFA 正则引擎，原生对接 `moonbitlang/core/json`，支持全部选择器、过滤器、静态类型检查、5 个 RFC 9535 标准函数、自定义函数注册表、规范化路径与多目标编译（Wasm-GC / Wasm / JS）。
- **个人信息**：按表单要求填写 GitHub ID、身份证及收款银行卡信息（用于发放 500 元现金完成支持）。

---

## 第 3 步：注册并登录 MoonBit365（领取 300 元 Token 必需）

- **MoonBit365 官网**：https://seekmoon.moonbitlang.com/cloud
- 请务必使用**与飞书报名表完全一致的 GitHub 账号**注册并登录 MoonBit365。
- 初审通过后的第二天，赛事方会自动发放价值 300 元的 MoonBit365 Token 启动支持（可在 MoonBit365 客户端「设置 → 引擎 → API 端点」中选择 MoonBit 365 使用）。

---

## 第 4 步：加入赛事官方交流群并修改群昵称（发放奖金必需！）

- **官方企业微信交流群**：https://work.weixin.qq.com/gm/7fd09c81373f3fec72b0f11dc701cea4
- **官方微信联系人**：https://u.wechat.com/EA2rUlkjobqjS4EeOCKuKdY
- **重要规定**：入群后必须将**群昵称修改为自己的 GitHub ID**，否则将影响奖金发放！

---

## 验收前自检（已全部达标）

- [x] MoonBit 为主要实现语言（100% 纯 MoonBit）
- [x] 公开仓库与连续、可追踪的 Git 提交记录
- [x] 清晰双语 `README.md`、可运行示例（`moon run cmd/main`）与完整测试（`moon test` 23/23 通过）
- [x] `moon check --deny-warn` 零错误、零警告
- [x] 认可的开源许可证（Apache-2.0 `LICENSE`）
