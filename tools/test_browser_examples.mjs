import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { samples } from "../web/samples.mjs";
import { evaluate } from "../web/evaluate.mjs";

const { locations, payments, endpoints } = samples;
let passed = 0;
for (const item of Object.values(samples)) {
  assert.equal(item.document, readFileSync(new URL("../examples/" + item.file, import.meta.url), "utf8"));
  assert.equal("result" in item, false);
  passed++;
}

function match(item, count, result) {
  const got = evaluate(item);
  assert.equal(got.ok, true, JSON.stringify(got.error));
  assert.equal(got.mode, item.mode);
  assert.equal(got.count, count);
  assert.deepEqual(got.result, result);
  passed++;
}
function reject(item, kind, line) {
  const got = evaluate(item);
  assert.equal(got.ok, false);
  assert.equal(got.error.kind, kind);
  assert.equal(got.error.line, line);
  assert.equal("result" in got, false);
  passed++;
}

const names = [0, 3].map(i => ({ path: "$['products'][" + i + "]['name']", value: "素描本" }));
const tls = [
  { path: "$['prod']['services'][1]['endpoints'][0]", value: { url: "http://old.example", tls: false } },
  { path: "$['test']['edge']['endpoints'][3]", value: { url: "http://test.example", tls: false } },
];
match(locations, 2, names);
match(endpoints, 2, tls);
for (const [sample, nodes] of [[locations, names], [endpoints, tls]]) {
  for (const node of nodes) match({ ...sample, query: node.path }, 1, [node]);
}
match(payments, 3, [
  { line: 1, result: [{ level: "ERROR", service: "pay-db", code: "timeout" }] },
  { line: 2, result: [] },
  { line: 3, result: [
    { level: "ERROR", service: "pay-api", code: "rejected" },
    { level: "ERROR", service: "pay-queue", code: "full" },
  ] },
]);

const batch = { ...payments, document: '{"x":null}\r\n{}', query: "$.x" };
function rows(mode, count, first, second) {
  match({ ...batch, mode }, count, [{ line: 1, result: first }, { line: 2, result: second }]);
}
rows("nodes", 1, [{ path: "$['x']", value: null }], []);
rows("paths", 1, ["$['x']"], []);
rows("values", 1, [null], []);
rows("matches", 1, ["null"], []);
const hits = { ...batch, query: "$[*]", mode: "matches" };
reject({ ...locations, mode: "matches" }, "mode");
reject({ ...hits, document: "[1]\n\n[2]" }, "json", 2);
reject({ ...hits, document: "[1]\n{" }, "json", 2);
reject({ ...hits, query: "$[" }, "query");
match({ ...hits, document: "" }, 0, []);
const wide = JSON.stringify(["x".repeat(1021)]) + "\n";
const repeated = { ...hits, query: "$[" + Array(64).fill("0").join(",") + "]" };
// Each encoded output value occupies 1024 UTF-16 units including the LF.
match({ ...repeated, document: wide.repeat(4) }, 256,
  Array.from({ length: 4 }, (_, i) => ({ line: i + 1, result: Array(64).fill('"' + "x".repeat(1021) + '"') })));
reject({ ...repeated, document: wide.repeat(5) }, "demo_limit", 5);
rows("first", 1, { found: true, value: null }, { found: false });
rows("exists", 1, true, false);
match({ ...batch, document: "bad", mode: "check" }, 1, true);
match({ ...batch, document: "" }, 0, []);
reject({ ...batch, document: "", query: "$[" }, "query");
for (const invalid of ["", "\t", "\uFEFF{}", "{"]) {
  reject({ ...batch, document: "{}\n" + invalid + "\n{}" }, "json", 2);
}
reject({ ...batch, document: "{}\n".repeat(257) }, "demo_limit");
reject({ ...batch, document: "a".repeat(65537) }, "demo_limit");
reject({ ...batch, query: "x".repeat(1025) }, "demo_limit");
const doc = JSON.stringify(["v".repeat(1024)]);
// A valid individual line can be repeated until the combined display limit.
reject({ ...batch, document: (doc + "\n").repeat(8), query: "$[" + Array(48).fill("0").join(",") + "]" },
       "demo_limit", 6);
for (const number of ["9007199254740993", "1e999", "-9007199254740993"]) {
  const document = "[" + number + "]";
  const query = "$[*]";
  const single = evaluate({ document, query, mode: "values" });
  assert.equal(single.exact ?? JSON.stringify(single.result), document);
  const batch = evaluate({ document: document + "\n[]", query, mode: "values", format: "jsonl" });
  assert.equal(batch.exact, '{"line":1,"result":' + document + '}\n{"line":2,"result":[]}\n');
  passed += 2;
}
match({ ...locations, document: "\uFEFF" + locations.document }, 2, names);
console.log(passed + "/" + passed + " browser example and JSON Lines checks passed");
