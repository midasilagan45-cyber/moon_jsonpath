# 四端实测基准 / Four-backend benchmark (0.2.4)

实测对象：源码快照 `d4f82321125232240d65cb7d1bed985d32bb1285`，发布版本 0.2.4 的库代码不变。2026-12-25，Linux x86_64、AMD EPYC 9V45 共享宿主机、固定单逻辑 CPU；MoonBit 0.1.20261218、moonc v1.0.0-rc3+59b6157b9、Node v24.24.0。每个场景每个目标独立启动 7 次；同一进程内多次调用，展示每次查询耗时的中位数（ms），后端轮换运行。

| 生成的 JSON 工作负载 | JS | Wasm | Wasm-GC | Native |
| --- | ---: | ---: | ---: | ---: |
| 100 条 30 层分支，递归读取 100 个结果 | 0.869 | 1.055 | 0.323 | 0.321 |
| 12,000 项宽树，递归查找 12 个结果 | 4.554 | 8.650 | 1.646 | 3.121 |
| 4,000 层混合数组/对象，递归查找唯一结果 | 1.161 | 1.702 | 0.580 | 0.415 |
| 4,000 项，固定正则过滤 | 5.459 | 7.077 | 3.692 | 1.992 |
| 4,000 项，交替重复动态正则 | 7.354 | 9.006 | 4.904 | 2.497 |
| 3,000 项，各项使用不同模式 | 9.128 | 15.900 | 6.676 | 5.231 |

**168/168 实际进程通过。** 树遍历验证准确结果数量；正则过滤每次核对完整预期路径序列（该核对计入用时）。树遍历预先编译查询，正则 fresh 场景包含解析与全部匹配路径。输入构造、构建、进程启动均不计入内部计时。这些是确定性生成样本，不是生产日志或竞赛官方评分；不同工作负载计时口径略异，不直接混算，宿主共享负载和运行时 JIT/GC 会造成明显波动。各后端不保证在其他硬件或查询上相同排名。

## 复现

安装 MoonBit SDK、Node.js、Python 3，进入源码根目录。推荐在空闲 Linux 主机执行，输出目录需要不存在且位于仓库外。

```sh
python3 tools/benchmark_four_targets.py --out /tmp/moon-jsonpath-bench-new --trials 7
# Linux，可选固定实际可用的一个逻辑 CPU：
# taskset -c 0 python3 tools/benchmark_four_targets.py --out /tmp/moon-jsonpath-bench-pinned --trials 7
```

脚本调用仓库已有的 `cmd/traversal_bench` 和 `cmd/regex_cache_bench`，严格 release 构建，核对每个进程成功、场景和已验证结果。任一失败明确中止，保留实际失败日志，不静默丢弃。历史同机旧版/新版配对比较见 [遍历优化](deep-traversal.md) 和 [正则编译复用](regex-cache.md)。

测量原始证据：[工具版本与哈希](benchmarks/0.2.4/meta.json) · [168 个样本（含所有波动）](benchmarks/0.2.4/samples.jsonl) · [中位数、最小值和最大值](benchmarks/0.2.4/summary.json)。
