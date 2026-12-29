# 从压缩包复核 0.4.0

[中文上手指南](../MOONCAKES.md)从查一笔支付错误开始，接着给出把查询复用到多份请求的完整程序。只需正则时，使用[独立子包示例](../iregexp/README.md)。本页记录本地打包结果。若注册表还未提供 0.4.0，可先按指南用公开的 0.3.3 运行相同示例。[公开安装记录](registry-release.md)单独核验注册表。

## 包里有什么

| 构建或下载来源 | ZIP 字节数 | 文件数 |
|---|---:|---:|
| Mooncakes 0.3.3 公开包 | 1,518,318 | 320 |
| `e0e738e` 沿用原打包方式，本地对照 | 3,081,153 | 413 |
| 0.4.0 按 [`.moonignore`](../.moonignore) 打包 | **195,209** | **134** |

0.4.0 的本地 ZIP 比公开的 0.3.3 ZIP 小 **87.1%**。只改变文件筛选规则可缩小 **93.3%**，更新版本和中文说明后，较同批源文件未筛选的打包结果小 **93.7%**。网络耗时还取决于连接、缓存和注册表响应。两个库、内部十进制处理、常规测试、命令行、可运行示例和第三方声明都在包内。历史数据、评测工具和网页演示保留在 Git 仓库。

在 Linux x86-64、`moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`、Node.js 26.12.1 上打包。SHA-256 为 `3d52c51beb38ab0bf7b67fc101b7b87ef43033aab7bfc7953af4f1318b0c2e29`。解包后核对主库、正则包、内部包和查询命令共 39 份构建输入。其中 38 份与 [`e0e738e`](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/e0e738e7057eda9f68f8ba13587126be9260275e) 逐字节相同，`moon.mod` 仅变更版本号和说明文件路径。[计时记录](selector-performance.md)保留各自的被测版本。

## 先检验用户实际拿到的文件

以下命令在仓库根目录执行。需要 Python 3.10+、Git、MoonBit SDK 和相应目标的运行环境。Native 需要本地 C 工具链。只测一个后端可以加 `--target js`。

```sh
python3 tools/check_distribution.py
```

脚本从 Git 清单独立推算所需文件，再核对 SDK 生成的 ZIP 路径、文件名、大小和每个文件的字节。接着仅使用解包结果，按中文指南建立全新的调用项目并运行 CLI。四端均得到 `["pay-db"]` 和 `[]`，CLI 同时返回 `$['spans'][1]['service']` 及其值 `pay-db`。固定 SDK 与 LF 换行时，加 `--exact` 可要求 ZIP 本身的 SHA-256 也完全相同。

以下命令会生成 ZIP 并检查独立正则调用。后两条复核命令会先检查固定的压缩包摘要。使用另一版 SDK 或不同换行会影响所生成的压缩包，此时应使用对应的原始 ZIP。

```sh
moon package --list --frozen
pkg=_build/publish/midasilagan45-cyber-jsonpath-0.4.0.zip
python3 tools/check_iregexp_consumer.py --distribution "$pkg"
python3 tools/compare_releases.py --distribution "$pkg" --target all --match-archive --out ../compare-040
```

最后一条命令首次运行需联网获取固定的 MoonJSON 及其依赖。缓存齐备时可加 `--offline`。输出目录必须是仓库外尚不存在的目录。每次对照使用独立工作区，`moon.work` 指向本次 ZIP 解出的模块。

| 每个后端的实测项目 | JS | Wasm | Wasm-GC | Native |
|---|---:|---:|---:|---:|
| 解包运行常规测试 | 314/314 | 314/314 | 314/314 | 314/314 |
| 独立项目仅导入 `/iregexp` | 4/4 | 4/4 | 4/4 | 4/4 |
| JSONPath 上游 CTS，0.4.0 ZIP | **753/753** | **753/753** | **753/753** | **753/753** |
| 同一测试集，MoonJSON 0.8.0 | 745/753 | 745/753 | 745/753 | 745/753 |
| 5 个示例文档，两库各自通过 | 5/5 | 5/5 | 5/5 | 5/5 |

`--match-archive` 核验每端原始输出的摘要与逐项判定。结果与 [0.3.3 对照归档](release-comparison.md) 一致，可以沿用其中的八个差异样例。上游 CTS 是选定版本的兼容性测试，结论只适用于所列输入和版本。

## 复核包内常规测试

从仓库根目录接着执行，使用上面校验过的 ZIP。解包后可以直接构建和测试，无需开发工具目录。

```sh
dest=$(mktemp -d)
python3 -m zipfile -e "$pkg" "$dest"
(
  cd "$dest" || exit 1
  set -e
  for t in js wasm wasm-gc native
  do
    moon check --target "$t" --deny-warn --frozen
    moon build --target "$t" --deny-warn --frozen
    moon test --target "$t" --deny-warn --frozen
  done
)
```
