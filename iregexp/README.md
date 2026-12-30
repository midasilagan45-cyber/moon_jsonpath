# 只用正则子库 · I-Regexp

**有一串服务名，哪些属于支付系统？** 规则是以 `pay-` 开头，后面只允许一个或多个 Unicode 字母。`pay-支付` 符合规则。`repay-api` 里也有 `pay-`，但整串不符合。下面的程序只处理字符串，无需准备 JSON。

[在线改规则](https://midasilagan45-cyber.github.io/moon_jsonpath/iregexp.html) · [直接看程序](#mainmbt) · [复核四端](#验证独立性) · [四端速度与内存](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/docs/iregexp-comparison.md) · [公开接口](pkg.generated.mbti) · [回到 JSONPath](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/README.md)

## 先运行，再接入

有仓库和 MoonBit SDK 时，在仓库根目录执行 `moon run --frozen examples/iregexp` 即可[查看四个服务名的对照](../examples/iregexp/main.mbt)。想从零接入，可以按下面三份文件建立独立项目。

以下安装命令和 `--registry` 检查需要注册表提供 0.4.0。如果暂时查不到该版本，可直接运行上面的源码示例，或执行 `moon add midasilagan45-cyber/jsonpath@0.3.3` 运行同一份程序。要复核 0.4.0 的压缩包，请按[离线检查步骤](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/docs/distribution.md)操作。

**下载一个模块，按需导入包。** 主库和子库随同一个 [Mooncakes 模块](https://mooncakes.io/docs/midasilagan45-cyber/jsonpath)发行。只用正则时，在空目录创建 `moon.mod`，运行 `moon add midasilagan45-cyber/jsonpath@0.4.0`，然后添加 `moon.pkg` 和 `main.mbt`。安装会下载整个模块，应用只需导入 `/iregexp`。这里用的是纯 MoonBit 子库，运行时没有第三方包依赖。

### moon.mod

```moonbit
name = "demo/only-regex"
version = "0.1.0"
```

### moon.pkg

```moonbit
import {
  "midasilagan45-cyber/jsonpath/iregexp" @re,
}

pkgtype(kind: "executable")
```

### main.mbt

```moonbit
///|
fn main {
  let rule = @re.compile("pay-\\p{L}+") catch {
    _ => {
      println("服务名规则无效")
      return
    }
  }
  for name in ["pay-api", "pay-支付", "repay-api", "pay-42"] {
    let whole = rule.full_match(name)
    let part = rule.search(name)
    println("\{name}  整串=\{whole}  子串=\{part}")
  }
}
```

运行 `moon run --target js --frozen .`，需要 Node.js。也可将 `js` 换为 `wasm`、`wasm-gc` 或 `native`。Native 需要本机 C 工具链。

```text
pay-api  整串=true  子串=true
pay-支付  整串=true  子串=true
repay-api  整串=false  子串=true
pay-42  整串=false  子串=false
```

程序只编译一次，循环复用同一个 `Regex`。MoonBit 字符串中的 `\\` 表示一个反斜杠，正则收到的是 `\p{L}`，匹配 Unicode 字母。例中的规则比[支付日志](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/docs/worked-examples.md)里的 `pay-.*` 更严格，因此数字后缀也会被排除。

## 什么时候用哪个接口

| 需求 | 用法 | 容易忽略的区别 |
|---|---|---|
| 校验完整标识符 | `rule.full_match(name)` | 要求整串符合，不需要加锚点。I-Regexp 里的 `^`、`$` 在字符类外是普通字符 |
| 从长文本中查找 | `rule.search(text)` | 找到任意匹配子串就返回 `true`，不返回捕获组 |
| 只用一次 | `@re.full_match(pattern, text)` 或 `@re.search(pattern, text)` | 先传模式，再传文本。非法模式会抛出 `RegexError` |
| 反复使用或处理外部规则 | 先调用 `@re.compile(pattern)`，在 `catch` 中处理错误 | 可以把编译错误与正常的不匹配区分开。JSONPath 的内置正则函数对非法模式返回 `false` |

## 验证独立性

在本仓库根目录运行以下任意一条命令。需要 Python 3.10+、MoonBit SDK 和所选后端的运行环境。

```sh
python3 tools/check_iregexp_consumer.py
python3 tools/check_iregexp_consumer.py --registry
```

- 第一条通过临时 `moon.work` 使用 Git 源码，不下载依赖。第二条在新目录使用 `moon add` 安装固定发行包，校验归档 SHA-256 和安装内容，可能访问网络。两条都默认运行四端，单端可加 `--target js`。
- [验证脚本](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/tools/check_iregexp_consumer.py)直接提取本页程序，检查运行输出，并在干净的 release 构建目录中核对本模块的 `.core` 文件。应该只出现 `iregexp/iregexp.core`。另有[外部调用测试](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/tools/iregexp_consumer_test.mbt.txt)验证中文、补充平面字符、非法范围和资源拒绝。
- 这是最小应用对公开接口的验证，不代表第三方已经采用，也不表示下载时只取了子目录。

## 原理与边界

0.4.0 对长度不超过 64 个 UTF-16 码元的部分模式做专门处理。

- [字面前缀](literal_tail.mbt)可带重复的点号或 Unicode 类别，例如 `pay-\p{L}+`。
- [短 ASCII 序列](run_plan.mbt)可包含单个范围和次数限制。例如 `[a-z]{1,3}:[a-z]+` 的冒号能明确分隔两段。`(red|blue)-[0-9]+` 这样的起始备选词最多 8 个。共享前缀时逐个尝试，搜索每个起点的每次后缀尝试最多消耗 64 个码元。无上限重复只能放在末尾，整串校验会继续检查到文本末尾。
- 碰到 `[a-z]{1,3}a` 这种边界重叠的模式，仍须保留不同的可行切分。未识别模式由[解析器](parser.mbt)检查，再用 [Thompson NFA](nfa.mbt)维护当前可达状态，避免递归回溯。公开的 `parse` 始终使用完整语法。

0.3.3 直接使用通用引擎。模式规模仍会影响耗时。单个范围量词的数值上限为 **1,000**，展开的自动机最多 **200,000 个状态**。例如 `a{1001}` 在解析时被拒绝，`(a{500}){500}` 能通过解析，但编译时超过状态预算。宿主仍需限制输入和运行资源。

进一步阅读 [RFC 9485 语法](https://www.rfc-editor.org/rfc/rfc9485.html#section-3)、[资源限制](https://www.rfc-editor.org/rfc/rfc9485.html#section-8)、[JSONPath 整串匹配](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4.6)和[子串搜索](https://www.rfc-editor.org/rfc/rfc9535.html#section-2.4.7)。Unicode 分类数据的版本与验证见[完整性记录](https://github.com/midasilagan45-cyber/moon_jsonpath/blob/main/docs/iregexp-unicode-integrity.md)和[许可证](../third_party/unicode/LICENSE.txt)。
