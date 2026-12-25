# Registry release / 包发布与独立安装验证

## 0.1.0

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
moon add midasilagan45-cyber/jsonpath@0.1.0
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

以独立、无登录凭据的环境实际通过：

| 目标 | check | run |
| --- | --- | --- |
| JS | OK | CONSUMER_SMOKE_OK |
| Wasm | OK | CONSUMER_SMOKE_OK |
| Wasm-GC | OK | CONSUMER_SMOKE_OK |
| Native | OK | CONSUMER_SMOKE_OK |

本次使用公共注册表下载，不是本地 workspace 路径替代。赛事实质验收及奖金仍以主办方通知为准。
