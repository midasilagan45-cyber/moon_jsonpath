# I-Regexp 模式的 Unicode 标量边界

[RFC 9485 §1、§3](https://www.rfc-editor.org/rfc/rfc9485.html#section-3) 要求 I-Regexp 模式由 Unicode 标量组成；其普通字符与字符类语法明确排除孤立代理码元。MoonBit 公开宿主 String API 可直接构造这类码元，因此模式解析阶段检查并报告既有 `UnexpectedChar`（标量偏移）。合法成对补充平面字符仍按一个标量解析，原公开错误类型及匹配引擎不变。

RFC 的匹配文本标准语义域也是 Unicode 标量序列；本次修订没有对宿主手工构造的非标量匹配文本定义新的规则，也没有修改分类、完整匹配、子串搜索、Thompson 状态或资源上限。
