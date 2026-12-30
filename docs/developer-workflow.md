# 写一条支付筛选规则，要改多少代码？

**场景**　写排障工具的开发者拿到三笔请求，每笔有一组 `spans`。值班同事先要支付服务的错误记录，随后想确认还有哪些错误记录的服务名包含 `pay-`。下面先对比同一段查询逻辑，再用命令行直接检查日志。

## 用同一份输入做三次

约定输入是已解析的请求对象，`spans` 为数组、`null` 或缺失。输出为命中的完整对象数组，保留原始顺序和重复项。下面三段函数分别放进同一个测试程序，两个库都用公开发行版。函数名在编译时临时区分。

### 只用标准库

```moonbit
fn pick(doc : Json) -> Array[Json] {
  guard doc is Object({ "spans": Array(rows), .. }) else { return [] }
  rows.filter(fn(row) {
    row is Object({ "level": String("ERROR"), "service": String(name), .. }) &&
    name.has_prefix("pay-") &&
    !name.contains_any(chars="\r\n")
  })
}
```

使用模式匹配同时判断对象和字符串类型。最后一行条件很重要，I-Regexp 的点号不匹配回车和换行。仅用前缀检查会把含换行的名字也当成整串匹配。

### moon_jsonpath 0.4.0

在 `moon.pkg` 中导入 `"midasilagan45-cyber/jsonpath" @jp`。

```moonbit
fn pick(doc : Json) -> Array[Json] raise Error {
  let path = "$.spans[?@.level == \"ERROR\" && match(@.service, \"pay-.*\")]"
  @jp.query_values(path, doc)
}
```

### MoonJSON 0.8.0

在 `moon.pkg` 中导入 `"moonbitstack/moonjson/path" @peer`。

```moonbit
fn pick(doc : Json) -> Array[Json] raise Error {
  let path = "$.spans[?@.level == \"ERROR\" && match(@.service, \"pay-.*\")]"
  @peer.select(doc, path[:])
}
```

## 从整串匹配换成子串搜索

第二笔请求里有一条 `repay-api` 错误。整串匹配 `pay-.*` 时排除它，改为搜索后纳入它。三笔请求分别命中 **1、0、2** 条和 **1、1、2** 条。[在浏览器切换规则并回查第 2 行](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)。

- 手写版本把前缀和换行两项判断合成 `name.contains("pay-")`。这里 `.*` 可以匹配零个字符，找到 `pay-` 就够了。
- 两个查询库均只需把表达式里的 `match` 换为 `search`。若从外部加载表达式，调用处可保持不变。实际应用要处理无效表达式的错误。这里手写函数没有解析表达式的开销。

| 写法 | 整串匹配（行） | 子串搜索（行） | 修改规则时的行变化 |
|---|---:|---:|---|
| 标准库手写 | 8 | 7 | 删 2 行，加 1 行 |
| moon_jsonpath 0.4.0 | 4 | 4 | 删 1 行，加 1 行 |
| MoonJSON 0.8.0 | 4 | 4 | 删 1 行，加 1 行 |

**这一个函数**相对示例手写版分别少 4 行和 3 行，两个查询库行数相同。`moon fmt` 后统计非空、非注释行，包括函数签名和括号。单独列出的导入、安装、JSON 解析、错误处理调用方和测试程序均不计入。格式化器版本、命名和手写方案会影响结果。没有计时开发者的学习、调试或维护过程，无法从这些数字推断节省了多少工时。

**已有查询库时怎么选？** 两个库都能按路径定位结果。[MoonJSON 的 path 包](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path)还公开了 `matches` 和 `finds` 字符串函数。这里选用 moon_jsonpath 的理由可以是[单独导入 I-Regexp 并复用编译后的 Regex](../iregexp/README.md)、零第三方包依赖，或工作负载与[四端实测](prepare-once.md)接近。只取固定字段时，直接用 MoonBit 模式匹配就很简洁。

## 选用更直接的接口

两个库都能定位结果。只需要一种答案时，选用专门的函数就能少写一步处理。以下以 `rule : String` 和已解析的 `doc : Json` 为输入，调用者向上传递解析错误。

| 需要的结果 | moon_jsonpath 0.4.0 | MoonJSON 0.8.0 的一种等价写法 |
| --- | --- | --- |
| 有无命中 | `@jp.exists(rule, doc)` | `!@peer.select(doc, rule[:]).is_empty()` |
| 第一项，保留缺失和 null 的区别 | `@jp.query_first(rule, doc)` | `@peer.select(doc, rule[:]).get(0)` |
| 只要规范化路径 | `@jp.query_paths(rule, doc)` | `@peer.select_located(doc, rule[:]).map(n => n.0)` |

[本库接口](../pkg.generated.mbti) · [MoonJSON path 接口](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0/path)。这三项比较调用步骤。普通取值行数相同，不能从示例推算工时。

按发布模块的直接依赖计，排除工具链自带的 core。[本库 0.4.0](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath@0.4.0) 无第三方包，[MoonJSON 0.8.0](https://mooncakes.io/docs/moonbitstack/moonjson@0.8.0) 引入同一组织的 `moonbase`、`moonknob`、`moonucd`。依赖数不代表最终二进制体积。

[在实验台生成](https://midasilagan45-cyber.github.io/moon_jsonpath/#example=payments)时，选择首值、存在或路径模式会生成相应的已解析查询方法。项目包自带输入和测试，适合把刚定位的问题变成可重跑的例子。

## 只想临时查一次

在 Git 仓库根目录运行，无需新建项目。以下使用 Bash 和 Native。`--mode matches` 每行输出一条命中记录，共三条。需要查看未命中的请求时，请改用 `--mode nodes`，按输入行保留结果分组和路径。此时每行是一个带有 `line` 和 `result` 的对象，第二行输出 `{"line":2,"result":[]}`。

```sh
moon run --target native --frozen cmd/query -- \
  --jsonl --file examples/payment-traces.jsonl --mode matches \
  --query '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]'
```

## 复核代码与输出

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)、Python 3.10+、Node.js 和 Native 所需的 C 编译器。在 Git 仓库根目录执行。首次允许 Moon 获取指定发行包。已有缓存时可加 `--offline`，每次指定一个不存在的仓库外目录。

```sh
python3 tools/compare_workflows.py --target all --out ../workflow-check
```

[脚本](../tools/compare_workflows.py)直接提取本文三个函数，生成改写版，在一个临时工程内一并格式化、编译和运行。输出目录中 `workflow/` 保存实际源码，`report.json` 保存版本、目标和计数。使用 `moon 0.1.20261218` 时得到上表。

- 3 份[原始日志](../examples/payment-traces.jsonl)和 18 份补充输入，覆盖缺字段、错误类型、空数组、换行、中文、表情和重复命中。固定模式的独立对照使用 Python `pay-[^\r\n]*`，分别做整串匹配和子串搜索。
- 每个目标比较 21 份输入 × 3 种写法 × 2 条规则的完整结果。JS、Wasm、Wasm-GC、Native 共 **504 次支付筛选结果比对**，顺序和重复项均一致。
- 同批数据另跑 Git 版 CLI，四端各两次，整串和子串分别输出 13 条和 20 条，逐项符合对照。Wasm-GC 用内联输入，其余三端用文件。Git 的 `--mode matches` 与已发布 0.4.0 的库函数分开验证。
