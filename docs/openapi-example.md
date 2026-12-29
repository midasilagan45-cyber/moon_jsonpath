# 在完整的 Kubernetes 接口说明里定位扩缩容操作

**任务**　维护接口清单时，怎样找出所有通过 `PATCH` 更新 `/scale` 子资源的操作，并定位每个操作在原文档里的定义？

这里用 [Kubernetes 固定版本的 swagger.json](https://github.com/kubernetes/kubernetes/blob/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json)。整个文件 3,828,201 字节，包含 534 条路径和 1,062 个带 `operationId` 的操作。演示只读接口说明，不访问集群，不需要账号，也不会发送任何 PATCH 请求。

## 一条命令

在仓库根目录运行。默认用 JS 后端，需要 Python 3.10+、MoonBit SDK 和 Node.js，无需第三方 Python 软件包。

```sh
python3 tools/demo_openapi.py --download
```

[脚本](../tools/demo_openapi.py)下载一次固定文件，检查 SHA-256，编译当前的 `cmd/query`，并把完整文档交给 CLI。成功时打印操作名和规范化路径。例如，部署对象对应的结果如下。

```text
patchAppsV1NamespacedDeploymentScale
$['paths']['/apis/apps/v1/namespaces/{namespace}/deployments/{name}/scale']['patch']['operationId']
```

**为什么返回路径有用？** 一个操作名只能告诉你找到了什么。路径里还能读到对象、HTTP 方法和字段名。把这条路径作为下一条 JSONPath，就能从原文档中准确取回同一个值，即使键名里包含斜线或花括号。

## 查询怎么读

```text
$.paths.*[?match(@.operationId, "patch.*Scale")].operationId
```

1. `$.paths.*` 遍历各个路由对象。
2. 过滤器用 `match` 对整个操作名进行匹配，只选出以 `patch` 开头、以 `Scale` 结尾的名称。
3. `.operationId` 提取名称。CLI 的 `--mode nodes` 同时返回值和规范化路径。

操作名遵循这个约定，只对本次输入做了验证。为排除名称碰巧匹配的情况，脚本还独立遍历原始文档，按 HTTP 方法为 `patch`、路由以 `/scale` 结尾来构造预期结果。两种筛选必须在数量、完整路径和名称上都一致，随后四条路径分别送回 CLI，每次应只命中原节点一次。对象成员顺序不参与判定。

| 资源 | 实际找到的操作 |
|---|---|
| ReplicationController | `patchCoreV1NamespacedReplicationControllerScale` |
| Deployment | `patchAppsV1NamespacedDeploymentScale` |
| ReplicaSet | `patchAppsV1NamespacedReplicaSetScale` |
| StatefulSet | `patchAppsV1NamespacedStatefulSetScale` |

## 无网络或多后端复核

可以事先保存[这份固定文件](https://raw.githubusercontent.com/kubernetes/kubernetes/f28b4c9efbca5c5c0af716d9f2d5702667ee8a45/api/openapi-spec/swagger.json)到仓库外的 `../swagger.json`，保留原始字节。然后离线运行。`--target all` 在此处指支持文件输入的 JS、Wasm 和 Native，需额外具备 `moonrun` 和 Native 工具链。Wasm-GC 版 CLI 仅接收内联输入，没有计入本次整文件验证。

```sh
python3 tools/demo_openapi.py --spec ../swagger.json --target all
```

也可在 Bash 中手动运行查询，直接查看 CLI 原始输出。

```sh
moon run --release --target js --frozen cmd/query -- \
  --file ../swagger.json --mode nodes \
  --query '$.paths.*[?match(@.operationId, "patch.*Scale")].operationId'
```

- 固定文件 SHA-256 为 `d3b0cdc2fda15c753206d25ab459dc7c12df64e2fd652b6809687471ea751c37`。版本或换行变动会导致校验失败。
- [负向测试](../tools/test_demo_openapi.py)覆盖文件变动、漏项、多项、重复、错误路径与回查失败。
- 本例验证真实文档上的查询能力。另一个[性能实验](prepare-once.md)只使用字段投影，并不代表读取、解析和查询完整文件的耗时。此示例也不表示 Kubernetes 项目使用了本库。
