import { run_jsonpath_text } from "./engine.mjs";

const failure = (kind, message, line) => ({
  ok: false,
  error: { kind, message, ...(line === undefined ? {} : { line }) },
});

function single(document, query, mode) {
  const response = JSON.parse(run_jsonpath_text(document, query, mode));
  // "matches" gives us individual JSON fragments. Do not parse them again.
  if (!response.ok || mode === "matches") return response;
  const encoded = response.result;
  response.result = JSON.parse(encoded);
  // If the parsed result cannot be reserialized verbatim, show the original
  // text. This covers unsafe integers, exponents and object key ordering.
  if (JSON.stringify(response.result) !== encoded) response.exact = encoded;
  return response;
}

// A bounded preview, not the streaming CLI. Deliver one complete result
// or an error. Both query parsing and evaluation use the MoonBit engine.
export function evaluate({ document, query, mode, format = "json" }) {
  if (document.length > 65536 || query.length > 1024) {
    return failure("demo_limit", "超过演示输入限制");
  }
  // UTF-8 exports cannot preserve unpaired UTF-16 code units.
  const unpaired = /[\uD800-\uDFFF]/u;
  if (unpaired.test(query)) return failure("query", "查询含有不完整的 Unicode 字符");
  if (mode !== "check" && unpaired.test(document)) return failure("json", "输入含有不完整的 Unicode 字符");
  if (mode === "matches" && format !== "jsonl") return failure("mode", "逐条输出只适用于 JSONL");
  if (format === "json" || mode === "check") {
    return single(document.replace(/^\uFEFF/, ""), query, mode);
  }
  if (format !== "jsonl") return failure("format", "未知输入格式");
  const checked = single("", query, "check");
  if (!checked.ok) return checked;

  const lines = document.split("\n");
  if (lines.at(-1) === "") lines.pop();
  if (lines.length > 256) return failure("demo_limit", "一次最多预览 256 条 JSON Lines 记录");
  const rows = [];
  let count = 0;
  let size = 0;
  const encoded = [];
  let preserve = false;
  for (const [index, text] of lines.entries()) {
    const line = index + 1;
    if (text.startsWith("\uFEFF")) return failure("json", "请移除行首 BOM", line);
    if (/^[ \t\r]*$/.test(text)) return failure("json", "空行不是有效的 JSON 记录", line);
    const item = single(text, query, mode);
    if (!item.ok) return { ok: false, error: { ...item.error, line } };
    const result = mode === "first" && !item.result.found ? { found: false } : item.result;
    const row = { line, result };
    if (mode === "matches") {
      for (const value of result) size += value.length + 1;
    } else {
      if (item.exact !== undefined) preserve = true;
      const textRow = '{"line":' + line + ',"result":' + (item.exact ?? JSON.stringify(result)) + '}\n';
      encoded.push(textRow);
      size += textRow.length;
    }
    if (size > 262144) return failure("demo_limit", "预览结果过大，请减少输入行数或缩小查询范围", line);
    count += item.count;
    rows.push(row);
  }
  const response = { ok: true, result: rows, mode, count, jsonl: true };
  if (preserve) response.exact = encoded.join("");
  return response;
}
