///|
fn problem(offset : Int32?, message : String) -> String {
  let index = match offset {
    Some(n) => Json::number(n.to_double())
    None => Json::null()
  }
  Json::object({
    "ok": Json::boolean(false),
    "offset": index,
    "message": Json::string(message),
  }).stringify()
}

///|
// RegexError offsets are scalar indices. The browser converts to UTF-16
// only when selecting the offending character in the editor.
fn diagnostic(error : @re.RegexError) -> String {
  match error {
    UnexpectedEof(n) =>
      problem(Some(n), "规则未写完，请检查末尾的转义和括号。")
    UnexpectedChar(n, _) =>
      problem(
        Some(n),
        "这里不能出现这个字符，请检查括号和重复次数。",
      )
    InvalidEscape(n, _) =>
      problem(Some(n), "转义无效。Unicode 字母写作 \\p{L}。")
    InvalidRange(n, _, _) =>
      problem(
        Some(n),
        "字符范围无效，请将较小的字符写在前面。",
      )
    InvalidQuantifier(n, details) =>
      if details.contains("expanded NFA") {
        problem(
          None,
          "规则展开后超过 200,000 个状态，请减少嵌套或重复次数。",
        )
      } else if details.contains("resource limit") {
        problem(Some(n), "单个重复次数不能超过 1,000。")
      } else {
        problem(
          Some(n),
          "重复次数无效，请检查上下界及花括号。",
        )
      }
    UnknownCategory(n, _) =>
      problem(
        Some(n),
        "未知的 Unicode 类别。字母用 \\p{L}，十进制数字用 \\p{Nd}。",
      )
    UnclosedGroup(n) =>
      problem(Some(n), "分组没有闭合，请补上右圆括号。")
    UnclosedClass(n) =>
      problem(Some(n), "字符集没有闭合，请补上右方括号。")
  }
}

///|
fn check_names(
  pattern : String,
  names : Array[String],
) -> Array[(Bool, Bool)] raise @re.RegexError {
  let rule = @re.compile(pattern)
  names.map(fn(name) { (rule.full_match(name), rule.search(name)) })
}

///|
// One compiled expression for the whole batch. The JSON result only carries
// booleans, never HTML or a second copy of the caller's input.
#export_name("run_iregexp")
pub fn run_iregexp(pattern : String, samples : String) -> String {
  if pattern.length() > 512 || samples.length() > 16384 {
    return problem(
      None,
      "超出演示输入上限，请缩短规则或测试文本。",
    )
  }
  let lines = samples.split("\n").to_array()
  if lines.length() > 64 {
    return problem(None, "一次最多比较 64 行。")
  }
  let names = lines.map(fn(line) { line.to_owned() })
  let results = check_names(pattern, names) catch {
    error => return diagnostic(error)
  }
  let rows = results.map(fn(pair) {
    Json::array([Json::boolean(pair.0), Json::boolean(pair.1)])
  })
  Json::object({ "ok": Json::boolean(true), "rows": Json::array(rows) }).stringify()
}
