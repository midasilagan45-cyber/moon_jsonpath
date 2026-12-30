# 从压缩包复核 0.4.0

[中文上手指南](../MOONCAKES.md)从查一笔支付错误开始，接着给出把查询复用到多份请求的完整程序。只需正则时，使用[独立子包示例](../iregexp/README.md)。本页的本地 ZIP 与从 Mooncakes 匿名下载的 0.4.0 完全一致。[公开安装记录](registry-release.md)提供下载后的校验和四端复跑命令。

## 包里有什么

| 构建或下载来源 | ZIP 字节数 | 文件数 |
|---|---:|---:|
| Mooncakes 0.3.3 公开包 | 1,518,318 | 320 |
| `e0e738e` 沿用原打包方式，本地对照 | 3,081,153 | 413 |
| Mooncakes 0.4.0 公开包，按 [`.moonignore`](../.moonignore) 打包 | **201,380** | **136** |

0.4.0 的本地 ZIP 比公开的 0.3.3 ZIP 小 **86.7%**。两版的源码和文档也有变化。[单独改变文件筛选条件的对照](../experiments.md)使用的是早期源码。网络耗时还取决于连接、缓存和注册表响应。两个库、内部十进制处理、常规测试、命令行、可运行示例和第三方声明都在包内。历史数据、评测工具和网页演示保留在 Git 仓库。

在 Linux x86-64、`moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`、Node.js 26.12.1 上打包。SHA-256 为 `be3bead56c024c93f063c135a2ae5fd5aeac9124ae82da6eacc6231f0a704776`。解包后核对主库、正则包、内部包和查询命令共 40 份构建输入，与本次打包的 Git 源码逐字节相同。相对 [`1654612`](https://github.com/midasilagan45-cyber/moon_jsonpath/commit/1654612685f769f1b4cd184a9a448ddc779f014f)，其中 38 份不变，修改 `iregexp/nfa.mbt`，新增 `iregexp/run_plan.mbt`。[计时记录](selector-performance.md)保留各自的被测版本。

## 先检验用户实际拿到的文件

以下命令在仓库根目录执行。需要 Python 3.10+、Git、MoonBit SDK 和相应目标的运行环境。Native 需要本地 C 工具链。只测一个后端可以加 `--target js`。

```sh
python3 tools/check_distribution.py
```

脚本从 Git 清单独立推算所需文件，再核对 SDK 生成的 ZIP 路径、文件名、大小和每个文件的字节。接着仅使用解包结果，按中文指南建立全新的调用项目并运行 CLI。四端均得到 `["pay-db"]` 和 `[]`，CLI 同时返回 `$['spans'][1]['service']` 及其值 `pay-db`。如果要确认本机 SDK 输出的整个 ZIP 与上方记录逐字节相同，可加 `--exact`。即使使用同一版 SDK，文件系统也可能改变 ZIP 内的条目顺序和权限。

## 选择验证方式

- **自己从源码打包**，使用下列 `--repacked` 命令。它校验 0.4.0 的全部路径和文件内容，容许 ZIP 排列和普通文件权限位变化，压缩方式支持 Store 与 Deflate。必须使用保留原始 LF 换行的源码。若本机 Git 会转换换行，可在新目录用 `git -c core.autocrlf=false clone https://github.com/midasilagan45-cyber/moon_jsonpath.git` 克隆项目。
- **拿到原始发行 ZIP**，把下列两条 Python 命令的 `--repacked` 改为 `--distribution`，并让 `pkg` 指向原始文件。它要求上方记录的整个 ZIP 摘要完全匹配。`--registry` 同样严格核验原始包。

```sh
moon package --list --frozen
pkg=_build/publish/midasilagan45-cyber-jsonpath-0.4.0.zip
python3 tools/check_iregexp_consumer.py --repacked "$pkg"
python3 tools/compare_releases.py --repacked "$pkg" --target all --match-archive --out ../compare-040
```

最后一条命令首次运行需联网获取固定的 MoonJSON 及其依赖。缓存齐备时可加 `--offline`。输出目录必须是仓库外尚不存在的目录。每次对照使用独立工作区，`moon.work` 指向本次 ZIP 解出的模块。

| 每个后端的实测项目 | JS | Wasm | Wasm-GC | Native |
|---|---:|---:|---:|---:|
| 解包运行常规测试 | 322/322 | 322/322 | 322/322 | 322/322 |
| 独立项目仅导入 `/iregexp` | 4/4 | 4/4 | 4/4 | 4/4 |
| JSONPath 上游 CTS，0.4.0 ZIP | **753/753** | **753/753** | **753/753** | **753/753** |
| 同一测试集，MoonJSON 0.8.0 | 745/753 | 745/753 | 745/753 | 745/753 |
| 5 个示例文档，两库各自通过 | 5/5 | 5/5 | 5/5 | 5/5 |

`--match-archive` 核验每端原始输出的摘要与逐项判定。结果与 [0.3.3 对照归档](release-comparison.md) 一致，可以沿用其中的八个差异样例。上游 CTS 是选定版本的兼容性测试，结论只适用于所列输入和版本。

## 为什么要保留两种摘要

同一份提交、同一版 SDK，Linux ext4、内存文件系统和 Windows 挂载目录生成了三种 ZIP 摘要。三份各有 136 个文件、201,380 压缩字节和 613,510 解压字节。逐个比较，文件名和文件内容完全相同。上方 `--repacked` 使用的内容摘要为 `238e56b34bceff4b94375cd47d0f8dd7d2c9189055780d14bea3128c71f18217`。

按路径排序，每个文件依次写入 UTF-8 相对路径、一个零字节、该文件的 32 字节 SHA-256。对串联结果再求 SHA-256。完整归档与文件内容的摘要分别输出。对照报告 `report.json` 的 `versions` 保留所用 ZIP 的实际摘要。无论是哪种验证方式，都在校验成功后才将源码写入临时项目并构建。详情见[发行包验证脚本](../tools/check_distribution.py)。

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
