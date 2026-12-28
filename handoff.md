# 维护与复现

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
