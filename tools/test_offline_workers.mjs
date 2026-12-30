// Execute only the Workers produced by this checkout's own build. The HTML
// strings come from the final ZIP, not a second copy of the module sources.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { runInNewContext } from "node:vm";
import { samples } from "../web/samples.mjs";
import { evaluate } from "../web/evaluate.mjs";
import { run_iregexp } from "../web/iregexp-engine.mjs";

const [main, regex] = JSON.parse(readFileSync(0, "utf8"));
function checkedScript(page, workerSource) {
  const code = page.match(/<script type="module">([\s\S]+?)<\/script>/)[1];
  const css = page.match(/<style>([\s\S]+?)<\/style>/)[1];
  const hash = value => createHash("sha256").update(value).digest("base64");
  const csp = page.match(/http-equiv="Content-Security-Policy" content="([^"]+)"/)[1];
  assert.ok(csp.includes("script-src 'sha256-" + hash(code) + "';"));
  assert.ok(csp.includes("style-src 'sha256-" + hash(css) + "';"));
  assert.ok(csp.includes("worker-src " + workerSource + "; connect-src 'none'"));
  assert.doesNotMatch(page, /<script[^>]+\bsrc=|<link\b|unsafe-inline|unsafe-eval/);
  return code;
}

function start(page, name, filename) {
  const code = checkedScript(page, "blob:");
  assert.doesNotMatch(page, /href="\.\/|download>/);
  const body = JSON.parse(code.match(/^const localWorker = URL\.createObjectURL\(new Blob\(\[(.+)\], \{type: "text\/javascript"\}\)\);/)[1]);
  // Test the actual deployed pair too. Only the way the Worker is
  // created should differ between the two UI modules.
  const site = process.argv[2];
  const online = readFileSync(join(site, name), "utf8");
  const script = checkedScript(online, "'self'");
  assert.match(online, /href="moon-jsonpath-offline\.zip" download>/);
  assert.equal(readFileSync(join(site, filename), "utf8"), body);
  const construct = 'new Worker("./' + filename + '", { type: "module" })';
  assert.ok(script.includes(construct));
  assert.equal(script.replace(construct, "new Worker(localWorker)"), code.slice(code.indexOf("\n") + 1));
  const out = [];
  const self = { postMessage: obj => out.push(structuredClone(obj)) };
  runInNewContext(body, { self, performance }, { timeout: 5000, filename: "offline-worker.js" });
  assert.deepEqual(out.splice(0), [{ kind: "ready" }]);
  return data => {
    self.onmessage({ data });
    assert.equal(out.length, 1);
    return out.pop();
  };
}

const query = start(main, "index.html", "worker.mjs");
let id = 0;
for (const sample of Object.values(samples)) {
  for (const mode of ["nodes", "values", "paths", "first", "exists", "check"]) {
    const request = { ...sample, id: ++id, mode };
    const response = query(request);
    assert.equal(response.id, id);
    assert.deepEqual(response.result, evaluate(request));
    assert.equal(response.result.ok, true);
  }
}
const payment = samples.payments;
const hits = { ...payment, mode: "matches", id: ++id };
const batch = query(hits);
assert.deepEqual(batch.result, evaluate(hits));
assert.equal(batch.result.ok, true);
assert.equal(batch.result.result[2].result.length, 2);
const review = [payment.query, payment.query.replace("match(", "search(")];
const response = query({ ...payment, review });
assert.deepEqual(response.result, evaluate(payment));
assert.deepEqual(response.review, review.map(query => evaluate({ ...payment, mode: "nodes", query })));
assert.equal(response.review[1].result[1].result[0].path, "$['spans'][0]");
const error = { ...samples.payments, document: "{}\n\n" };
assert.equal(query(error).result.error.line, 2);
assert.equal(query({ ...error, review }).review, undefined);
assert.deepEqual(query(error).result, evaluate(error));
const match = start(regex, "iregexp.html", "iregexp-worker.mjs");
const text = "pay-api\npay-支付\nrepay-api\npay-42\npay-app2\npay-";
for (const pattern of ["pay-\\p{L}+", "pay-.*", "pay-[a-z]+", "🙂["]) {
  const response = match({ pattern, text });
  assert.equal(response.kind, "result");
  assert.deepEqual(response.result, JSON.parse(run_iregexp(pattern, text)));
}
const six = "𠮷\n吉\n𠮷野\n吉野\n🌐\n𐐀";
for (const pattern of ["𠮷", "吉", "."]) {
  const response = match({ pattern, text: six });
  assert.equal(response.kind, "result");
  assert.deepEqual(response.result.rows, six.split("\n").map(line =>
    pattern === "." ? [Array.from(line).length === 1, true] : [line === pattern, line.includes(pattern)]));
}
assert.doesNotMatch(regex, /run__jsonpath|payment-traces\.jsonl/);
console.log("Offline ZIP: 19 query cases, payment comparison, JSONL diagnostics, 7 regex cases, online and offline Worker equality and CSP hashes PASS");
