import assert from "node:assert/strict";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { evaluate } from "../web/evaluate.mjs";
import { makeRecipe, recipeProject } from "../web/recipes.mjs";
import { samples } from "../web/samples.mjs";

const out = process.argv[2];
if (out) mkdirSync(out);
const modes = ["values", "nodes", "paths", "first", "exists", "check"];
const cases = [];
assert.equal(evaluate({ mode: "values", query: "$", document: '"\ud800"' }).error.kind, "json");
assert.equal(evaluate({ mode: "check", query: "$['\udc00']", document: "" }).error.kind, "query");
for (const format of ["json", "jsonl"]) {
  const duplicate = evaluate({ format, mode: "values", query: "$", document: '{"x":1,"x":2}' });
  assert.equal(duplicate.ok, false);
  assert.equal(duplicate.error.kind, "json");
  if (format === "jsonl") assert.equal(duplicate.error.line, 1);
}
for (const [format, example] of [["json", samples.locations], ["jsonl", samples.payments]]) {
  for (const mode of format === "json" ? modes : [...modes, "matches"]) {
    cases.push({ ...example, mode, format });
  }
}
const complex = JSON.stringify({ value: "𠮷 中文 ' \" \\{literal} \u2028 \u2029 \n $(printf SHOULD_NOT_EXPAND) `echo literal`" });
cases.push(
  { format: "json", mode: "values", query: "$", document: "[12.3400,1e+2,1E-30]" },
  { format: "jsonl", mode: "values", query: "$", document: "12.3400\n1e+2\n1E-30" },
  { format: "json", mode: "first", query: "$.missing", document: "{}" },
  { format: "json", mode: "first", query: "$.value", document: '{"value":null}' },
  { format: "json", mode: "values", query: "$['value']", document: complex },
  { format: "jsonl", mode: "values", query: "$.value", document: complex + '\n{"value":9007199254740993}\n' },
  { format: "jsonl", mode: "matches", query: "$[1,0,1]", document: "[1e-26,9007199254740993]\n[null,{}]" },
  { format: "jsonl", mode: "matches", query: "$.absent", document: "{}\n" },
  { format: "jsonl", mode: "first", query: "$.x", document: '{}\n{"x":null}' },
  { format: "json", mode: "check", query: "$['it\\'s']", document: "excluded input" },
  { format: "json", mode: "nodes", query: "$[\"q'uote\"]", document: JSON.stringify({"q'uote":"\\(x)"}) },
);

for (const [i, input] of cases.entries()) {
  const result = evaluate(input);
  assert.equal(result.ok, true, JSON.stringify(result.error));
  const code = makeRecipe("code", input, result);
  const test = makeRecipe("test", input, result);
  const cli = makeRecipe("cli", input, result);
  assert.match(cli, /^moonx midasilagan45-cyber\/jsonpath\/cmd\/query@0\.4\.0 /);
  assert.ok(cli.includes("--mode " + input.mode));
  assert.match(code, /fn main \{/);
  assert.match(test, /test "JSONPath /);
  if (input.mode === "check") {
    for (const text of [code, test, cli]) assert.ok(!text.includes(input.document));
    assert.ok(!cli.includes("--stdin"));
  } else {
    assert.match(cli, /--stdin <<'JSONPATH_INPUT'/);
    assert.match(test, /assert_eq/);
  }
  if (input.document.includes("12.3400")) {
    assert.ok(result.exact.includes("12.3400") && result.exact.includes("1e+2") && result.exact.includes("1E-30"));
  }
  if (input.document.includes("9007199254740993")) {
    assert.ok(test.includes("9007199254740993") && !test.includes("9007199254740992"));
  }
  assert.throws(() => makeRecipe("test", input, { ok: false }));
  const zip = recipeProject(input, result);
  assert.equal(zip.type, "application/zip");
  if (out) {
    const path = join(out, i + "-" + input.format + "-" + input.mode);
    writeFileSync(path + ".zip", new Uint8Array(await zip.arrayBuffer()));
    // Independent comparison with the Worker, including number lexemes.
    let expected;
    if (input.mode === "check") expected = '{"valid":true}\n';
    else if (input.mode === "matches") expected = result.result.flatMap(row => row.result).map(v => v + "\n").join("");
    else if (input.format === "jsonl") expected = result.exact ?? result.result.map(row => JSON.stringify(row) + "\n").join("");
    else expected = (result.exact ?? JSON.stringify(result.result)) + "\n";
    writeFileSync(path + ".txt", expected);
  }
}
console.log("Browser recipes: " + cases.length + " inputs × MoonBit, Bash, tests and project ZIP PASS");
