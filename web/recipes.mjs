// Pure emitters. Never execute the user's query or document as source.
// Only the Worker can supply expected values for a completed request.
function moonString(text) {
  // Escape backslashes first (including MoonBit interpolation), nonprinting
  // controls and line separators. Leave printable Unicode readable.
  return '"' + text.replace(/["\\\x00-\x1f\x7f-\x9f\u2028\u2029\u202a-\u202e\u2066-\u2069\ufeff]/gu,
    c => c === "\\" || c === '"' ? "\\" + c : "\\u{" + c.codePointAt(0).toString(16) + "}") + '"';
}

function bash({ query, format, document: text, mode }) {
  const quoted = "'" + query.replaceAll("'", "'\"'\"'") + "'";
  const batch = format === "jsonl" && mode !== "check";
  const command = "moonx midasilagan45-cyber/jsonpath/cmd/query@0.4.0" +
    (batch ? " --jsonl" : "") + " --mode " + mode + " --query " + quoted;
  if (mode === "check") return command;
  // A quoted here-document prevents substitutions, including $() and backticks.
  // Ensure the terminator cannot occur as a line of the pasted input.
  let end = "JSONPATH_INPUT";
  const lines = new Set(text.split("\n"));
  while (lines.has(end)) end += "_";
  return command + " --stdin <<'" + end + "'\n" + text + (text.endsWith("\n") || !text ? "" : "\n") + end;
}

function convert(mode, batch) {
  switch (mode) {
    case "values": return "Json::array(query.eval_values(doc))";
    case "paths": return "Json::array(query.eval_paths(doc).map(p => Json::string(p)))";
    case "exists": return "Json::boolean(query.eval_exists(doc))";
    case "first": return [
      "match query.eval_first(doc) {",
      '  Some(v) => Json::object({ "found": Json::boolean(true), "value": v })',
      '  None => Json::object({ "found": Json::boolean(false)' + (batch ? "" : ', "value": Json::null()') + " })",
      "}",
    ].join("\n");
    case "nodes": return [
      "Json::array(query.eval(doc).map(fn(n) {",
      '  Json::object({ "path": Json::string(n.path.to_string()), "value": n.value })',
      "}))",
    ].join("\n");
    default: throw new Error("不支持的输出模式");
  }
}

const indent = (code, n) => code.replace(/^/gm, " ".repeat(n));
const array = items => items.length ? "[\n" + items.map(s => "  " + moonString(s) + ",").join("\n") + "\n]" : "[]";

function moon(request, result, test) {
  const { mode, query, format, document: text } = request;
  const rule = moonString(query);
  if (mode === "check") {
    return test
      ? 'test "JSONPath syntax" {\n  let _ = @jp.parse(' + rule + ')\n}'
      : 'fn main {\n  let _ = try! @jp.parse(' + rule + ')\n  println(Json::object({ "valid": Json::boolean(true) }).stringify())\n}';
  }
  const batch = format === "jsonl";
  const inputs = batch ? text.replace(/\n$/, "").split("\n") : [text.replace(/^\uFEFF/, "")];
  if (!text && batch) inputs.length = 0;
  // Preserve the original compact MoonBit fragments for large numbers and
  // object key order. The UI's pretty-print representation is not an oracle.
  let expected;
  if (!batch) expected = [result.exact ?? JSON.stringify(result.result)];
  else if (mode === "matches") expected = result.result.flatMap(row => row.result);
  else if (result.exact !== undefined) expected = result.exact.slice(0, -1).split("\n");
  else expected = result.result.map(row => JSON.stringify(row));

  const steps = ["let query = @jp.parse(" + rule + ")"];
  if (batch) {
    steps.push("let rows : Array[String] = []",
      mode === "matches" ? "for raw in input {" : "for i, raw in input {",
      "  let doc = @json.parse(raw, reject_duplicate_keys=true, preserve_number_repr=true)");
    if (mode === "matches") {
      steps.push("  for value in query.eval_values(doc) {", "    rows.push(value.stringify())", "  }");
    } else {
      steps.push("  let result = " + convert(mode, true).replaceAll("\n", "\n  "),
        '  rows.push(Json::object({',
        '    "line": Json::number((i + 1).to_double()),',
        '    "result": result,',
        '  }).stringify())');
    }
    steps.push("}");
  } else {
    steps.push("let doc = @json.parse(input, reject_duplicate_keys=true, preserve_number_repr=true)", "let result = " + convert(mode, false));
  }
  const data = batch ? array(inputs) : moonString(inputs[0]);
  const actual = batch ? "rows" : "result.stringify()";
  const type = batch ? "Array[String]" : "String";
  if (test) {
    return [
      'test "JSONPath ' + format + " " + mode + '" {',
      indent("let input : " + type + " = " + data, 2),
      indent(steps.join("\n"), 2),
      indent("let expected : " + type + " = " + (batch ? array(expected) : moonString(expected[0])), 2),
      "  assert_eq(" + actual + ", expected)",
      "}",
    ].join("\n");
  }
  return [
    "fn run_query(input : " + type + ") -> " + type + " raise Error {",
    indent(steps.join("\n"), 2),
    "  " + actual,
    "}",
    "",
    "///|",
    "fn main {",
    indent("let input : " + type + " = " + data, 2),
    "  let output = run_query(input) catch {",
    "    error => {",
    "      eprintln(error)",
    "      return",
    "    }",
    "  }",
    batch ? "  for row in output {\n    println(row)\n  }" : "  println(output)",
    "}",
  ].join("\n");
}

export function makeRecipe(kind, request, result) {
  if (!result?.ok || result.mode !== request.mode ||
      !["nodes", "values", "matches", "paths", "first", "exists", "check"].includes(request.mode) ||
      !["json", "jsonl"].includes(request.format) ||
      (request.mode === "matches" && request.format !== "jsonl")) {
    throw new Error("请先成功运行当前查询。");
  }
  if (kind === "cli") return bash(request);
  if (kind !== "code" && kind !== "test") throw new Error("未知的导出格式");
  const deps = request.mode === "check" ? "" : '"moonbitlang/core/json", ';
  const setup = '// moon add midasilagan45-cyber/jsonpath@0.4.0\n' +
    '// moon.pkg → import { ' + deps + '"midasilagan45-cyber/jsonpath" @jp, }' +
    (kind === "code" ? ' 和 pkgtype(kind: "executable")' : "") + "\n\n";
  return setup + moon(request, result, kind === "test") + "\n";
}

// Tiny, uncompressed ZIP for a fixed set of local UTF-8 text files. No
// filenames are taken from editor input. Central offsets are byte offsets.
function archive(files) {
  const encoder = new TextEncoder();
  const data = [], directory = [];
  let offset = 0, size = 0;
  for (const [name, text] of Object.entries(files)) {
    const bytes = encoder.encode(text);
    const path = encoder.encode(name);
    let crc = -1;
    for (const byte of bytes) {
      crc ^= byte;
      for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
    }
    const header = new Uint8Array(30);
    const view = new DataView(header.buffer);
    view.setUint32(0, 0x04034b50, true);
    view.setUint16(4, 20, true);
    view.setUint16(12, 33, true); // 1980-01-01, reproducible timestamps
    view.setUint32(14, ~crc, true);
    view.setUint32(18, bytes.length, true);
    view.setUint32(22, bytes.length, true);
    view.setUint16(26, path.length, true);
    const record = new Uint8Array(46);
    const entry = new DataView(record.buffer);
    entry.setUint32(0, 0x02014b50, true);
    entry.setUint16(4, 20, true);
    record.set(header.subarray(4), 6);
    entry.setUint32(42, offset, true);
    data.push(header, path, bytes);
    directory.push(record, path);
    offset += header.length + path.length + bytes.length;
    size += record.length + path.length;
  }
  const end = new DataView(new ArrayBuffer(22));
  end.setUint32(0, 0x06054b50, true);
  end.setUint16(8, directory.length / 2, true);
  end.setUint16(10, directory.length / 2, true);
  end.setUint32(12, size, true);
  end.setUint32(16, offset, true);
  return new Blob([...data, ...directory, end], { type: "application/zip" });
}

export function recipeProject(request, result) {
  const deps = request.mode === "check" ? "" : '  "moonbitlang/core/json",\n';
  return archive({
    "moon.mod": 'name = "demo/jsonpath_check"\nversion = "0.1.0"\n\nimport {\n  "midasilagan45-cyber/jsonpath@0.4.0",\n}\n',
    "moon.pkg": 'import {\n' + deps + '  "midasilagan45-cyber/jsonpath" @jp,\n}\n\npkgtype(kind: "executable")\n',
    "main.mbt": makeRecipe("code", request, result),
    "query_wbtest.mbt": makeRecipe("test", request, result),
    "query.sh": makeRecipe("cli", request, result) + "\n",
    "README.md": "# JSONPath 查询复现\n\n完整解压，在本目录执行。需要 MoonBit SDK 和 Node.js，首次使用需联网安装包。\n\n" +
      "```sh\nmoon run --target js .\nmoon test --target js\n```\n\n" +
      "也可在 Bash 执行 `bash query.sh`，直接调用 0.4.0 的命令行工具。\n\n" +
      "这些文件包含导出时的规则、输入和预期结果。分享前请脱敏。测试会独立重跑导出时的规则，建议先人工核对预期。\n",
  });
}
