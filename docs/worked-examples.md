# 用 JSONPath 处理目录、日志和配置

下列输入都是合成数据。装好 [MoonBit SDK](https://www.moonbitlang.com/download/) 和 Native 编译工具后，在仓库根目录用 Bash 运行。也可直接安装 [0.4.0 Native CLI](registry-cli-install.md)，把命令开头的 `moon run --target native --frozen cmd/query --` 换成 `./jsonpath-bin/query`。使用 `moonx` 时，读取文件需要配置权限，或按 [README](../README.md#直接提取每条支付错误) 使用标准输入。

## 一条命令核对完整输出

在仓库根目录运行。默认 JS 需要 [MoonBit SDK](https://www.moonbitlang.com/download/)、Node.js 和 Python 3.10+。

```sh
python3 tools/check_examples.py --demo
```

脚本编译 release 版 `cmd/query`，逐个执行下方查询，再运行独立使用正则子包的 [MoonBit 程序](../examples/iregexp/main.mbt)。每条结果都来自子进程。脚本核对退出码、输出通道、顺序、行号、路径和值。下面三节也可以单独运行。

1. 先看两个相同的商品名，再看各自的数组下标。
2. 找出第二条支付日志没有命中的原因，比较按请求保留行号和按命中输出的区别。最后对照整串匹配和子串搜索。
3. 在环境配置中找出两个关闭 TLS 的位置，确认字符串 `"false"` 没有出现在结果里。

若要从标准输出直接取得原始 JSON 或 JSONL，请使用下方的 `cmd/query` 命令。演示脚本会额外打印说明文字。

## 1. 两件商品同名，怎么确定各自的位置？

[商品目录](../examples/catalog.json)有多级分类，商品放在根对象的 `products` 数组中。选出单价低于 100 且有库存的商品，排除恰好 100、零库存和缺少库存字段的记录。

```sh
moon run --target native --frozen cmd/query -- \
  --file examples/catalog.json --mode nodes \
  --query '$.products[?@.price < 100 && @.stock > 0].name'
```

```json
[{"path":"$['products'][0]['name']","value":"素描本"},{"path":"$['products'][3]['name']","value":"素描本"}]
```

改成 `--mode values` 得到 `["素描本","素描本"]`。两个位置各命中一次，结果保留重复值。若各级分类自己持有 `products` 数组，改用 `$..products[?@.price < 100 && @.stock > 0].name`。其中 `..` 会访问所有层级。

## 2. 从 JSON Lines 链路日志里找出支付错误

[支付链路](../examples/payment-traces.jsonl)的每一行是一条请求。只保留 ERROR 级别且服务名完整匹配 `pay-.*` 的 span。`repay-api` 不符合前缀条件。

**每个错误独占一行**。从 0.4.0 起选择 `--mode matches`，得到可直接交给下游程序的 JSON Lines。空结果不占行，数组作为一个值保留，`null` 和重复命中照常输出。

```sh
moon run --target native --frozen cmd/query -- \
  --jsonl --file examples/payment-traces.jsonl --mode matches \
  --query '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]'
```

```jsonl
{"level":"ERROR","service":"pay-db","code":"timeout"}
{"level":"ERROR","service":"pay-api","code":"rejected"}
{"level":"ERROR","service":"pay-queue","code":"full"}
```

如果把这三行交给下一条查询，就能直接列出服务名。请在 Bash 中启用 `pipefail` 并检查整条管道的退出状态。第一个命令在后续输入损坏时仍可能已写出部分记录。

```sh
set -o pipefail
moon run --target native --frozen cmd/query -- \
  --jsonl --file examples/payment-traces.jsonl --mode matches \
  --query '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]' |
moon run --target native --frozen cmd/query -- \
  --jsonl --stdin --mode matches --query '$.service'
```

```jsonl
"pay-db"
"pay-api"
"pay-queue"
```

**每个请求保留一行**。需要定位原始行号、统计无错误的请求，或使用 Mooncakes 0.3.3 时，选择 `values`。

```sh
moon run --target native --frozen cmd/query -- \
  --jsonl --file examples/payment-traces.jsonl --mode values \
  --query '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]'
```

```jsonl
{"line":1,"result":[{"level":"ERROR","service":"pay-db","code":"timeout"}]}
{"line":2,"result":[]}
{"line":3,"result":[{"level":"ERROR","service":"pay-api","code":"rejected"},{"level":"ERROR","service":"pay-queue","code":"full"}]}
```

`line` 从 1 开始。第二行没有命中，仍保留空数组，方便与原日志对齐。换成 `--mode nodes` 可同时取得每一行内部的路径。处理异常记录时请查看[退出码和已输出行的规则](query-cli.md#21-json-lines-batch-queries-optional)。

## 3. 哪些环境显式关闭了 TLS？

[环境配置](../examples/environments.json)中，生产和测试环境的服务层级不同。以下查询定位显式使用布尔值 `false` 的节点，并返回完整对象与规范化路径。

```sh
moon run --target native --frozen cmd/query -- \
  --file examples/environments.json --mode nodes \
  --query '$..endpoints[?@.tls == false]'
```

```json
[{"path":"$['prod']['services'][1]['endpoints'][0]","value":{"url":"http://old.example","tls":false}},{"path":"$['test']['edge']['endpoints'][3]","value":{"url":"http://test.example","tls":false}}]
```

字段缺失、`null` 和字符串 `"false"` 均不会命中。只需地址时可在表达式末尾添加 `.url`。查询只读取配置，无法验证实际连接的加密状态。

## 只用 I-Regexp

```sh
moon run --frozen examples/iregexp
```

[包声明](../examples/iregexp/moon.pkg)除标准库的退出码支持外，只导入 `iregexp`。这个例子将服务名后缀限制为一个或多个 Unicode 字母，编译一次 `pay-\p{L}+`，再对每个名字分别执行整串匹配和子串搜索。

```text
pay-api  full_match=true  search=true
pay-支付  full_match=true  search=true
repay-api  full_match=false  search=true
pay-42  full_match=false  search=false
```

`repay-api` 包含 `pay-api`，但并非从 `pay-` 开始。上面的 JSONL 查询也使用整串匹配，模式 `pay-.*` 则允许数字后缀。库层的量词和 NFA 状态上限见[正则资源限制](iregexp-robustness.md)。

## 从代码复核

需要 Python 3.10+、Node.js、MoonBit SDK 和 Native 编译工具。以下脚本会构建并执行真实 CLI，检查退出码、输出通道、命中顺序、路径以及 JSON 值类型。

```sh
python3 tools/check_examples.py
```

在 Linux 上，脚本共核对 58 项。Native、JS 和线性 Wasm 各 17 项，分别验证内联输入、文件及标准输入。Wasm-GC 共 7 项，在当前 moonrun 下仅支持内联输入。每端额外运行两条嵌套分类对照。详见[输入能力表](query-cli.md#2-interface-and-output-contract)。只测单个后端可加 `--target js` 等参数。
