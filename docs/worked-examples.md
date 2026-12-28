# 用 JSONPath 处理目录、日志和配置

下列输入都是合成数据。装好 [MoonBit SDK](https://www.moonbitlang.com/download/) 和 Native 编译工具后，在仓库根目录用 Bash 运行。也可以把每条命令开头的 `moon run --target native --frozen cmd/query --` 换成 `moonx midasilagan45-cyber/jsonpath/cmd/query@0.3.3`。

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

## 从代码复核

需要 Python 3.10+、Node.js、MoonBit SDK 和 Native 编译工具。以下脚本会构建并执行真实 CLI，检查退出码、输出通道、命中顺序、路径以及 JSON 值类型。

```sh
python3 tools/check_examples.py
```

在 Linux 上，Native、JS 和线性 Wasm 分别验证内联输入、文件及标准输入。Wasm-GC 在当前 moonrun 下仅支持内联输入。每端额外运行两条嵌套分类对照。详见[输入能力表](query-cli.md#2-interface-and-output-contract)。只测单个后端可加 `--target js` 等参数。
