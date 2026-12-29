import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join, relative, sep } from "node:path";
import { run_iregexp } from "../web/iregexp-engine.mjs";
import { startRegexDemo, selection } from "../web/iregexp.mjs";

// This dedicated target directory must not contain a build of the JSONPath engine.
const root = "_build/iregexp-web/js/release/build";
function cores(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap(file => {
    const path = join(dir, file.name);
    if (file.isDirectory()) return cores(path);
    return path.endsWith(".core") ? [relative(root, path).split(sep).join("/")] : [];
  });
}
assert.deepEqual(cores(root).sort(), ["cmd/iregexp_demo/iregexp_demo.core", "iregexp/iregexp.core"]);

const html = readFileSync("web/iregexp.html", "utf8").replace(/\r\n?/g, "\n");
const source = readFileSync("cmd/iregexp_demo/bridge.mbt", "utf8").replace(/\r\n?/g, "\n");
const code = html.match(/<code id="code">([\s\S]+?)<\/code>/)[1];
assert.equal(code, source.match(/fn check_names\([\s\S]+?\n\}/)[0]);
const initial = html.match(/<textarea id="names"[^>]*>([^<]*)<\/textarea>/)[1];
const pattern = html.match(/<input [^>]*id="pattern" [^>]*value="([^"]*)"/)[1];
assert.equal(pattern, "pay-\\p{L}+");
assert.equal(initial, "pay-api\npay-支付\nrepay-api\npay-42\npay-app2\npay-");

const run = (rule, value) => JSON.parse(run_iregexp(rule, value));
const both = [true, true], part = [false, true], miss = [false, false];
const examples = {
  letters: [both, both, part, miss, part, miss],
  any: [both, both, part, both, both, both],
  ascii: [both, miss, part, miss, part, miss],
};
assert.deepEqual(run(pattern, initial), { ok: true, rows: examples.letters });
assert.deepEqual(run("", "\na\n").rows, [both, part, both]);
assert.deepEqual(run("^a$", "^a$\na").rows, [both, miss]);
assert.deepEqual(run(".", "🙂\n\r\n").rows, [both, miss, miss]);
assert.deepEqual(run(".", "🌐\n🧑‍💻").rows, [both, part]);
assert.deepEqual(selection("🙂[", 1), [2, 3]);
assert.deepEqual(selection("A🙂", 1), [1, 3]);
assert.deepEqual(selection("A🙂", 2), [3, 3]);
for (const [invalid, offset, message] of [
  ["🙂[", 1, "字符集"], ["🙂\\p{zz}+", 1, "Unicode"], ["[z-a]", 1, "字符范围"],
  ["(foo", 0, "分组"], ["x{1001}", 1, "1,000"], ["a{3,2}", 1, "上下界"],
  ["(a{500}){500}", null, "200,000"], ["\\", 0, "末尾"],
]) {
  const result = run(invalid, "");
  assert.equal(result.ok, false, invalid);
  assert.equal(result.offset, offset, invalid);
  assert.ok(result.message.includes(message), invalid);
}
for (const [rule, input] of [["🙂".repeat(256), ""], ["a", "🙂".repeat(8192)], ["", "\n".repeat(63)]]) {
  assert.ok(run(rule, input).ok);
  assert.equal(run(rule.length === 512 ? rule + "a" : rule, input + (input ? "\n" : "")).ok, false);
}

// Run the real worker module against its compiled engine, then control delivery
// explicitly for timeout, cancellation, reordering and stale message checks.
const replies = [];
globalThis.self = { postMessage(data) { replies.push(data); } };
await import("../web/iregexp-worker.mjs");
assert.deepEqual(replies.shift(), { kind: "ready" });
const nodes = new Map(), timers = new Map(), jobs = [];
function el(key) {
  if (!nodes.has(key)) nodes.set(key, {
    events: {}, dataset: {}, children: [],
    setAttribute(k, v) { this[k] = v; },
    removeAttribute(k) { delete this[k]; },
    addEventListener(k, v) { this.events[k] = v; },
    append(item) { this.children.push(item); },
    replaceChildren() { this.children = []; },
  });
  return nodes.get(key);
}
const buttons = Object.keys(examples).map(key => {
  el(key).dataset.key = key;
  return el(key);
});
el("presets").querySelectorAll = () => buttons;
// A browser may restore form state before the module starts. Honor that
// draft initially, but always restore the six names from the HTML.
el("names").defaultValue = initial;
el("names").value = "pay-草稿";
el("pattern").value = pattern;
class WorkerStub {
  constructor(path, options) {
    assert.equal(path, "./iregexp-worker.mjs");
    assert.equal(options.type, "module");
    jobs.push(this);
  }
  postMessage(data) { self.onmessage({ data }); }
  terminate() { this.ended = true; }
  emit(data) { this.onmessage({ data }); }
}
startRegexDemo({
  document: { getElementById: el, querySelector: el, createElement: () => el(Symbol()) },
  Worker: WorkerStub,
  setTimeout(fn, ms) { timers.set(fn, ms); return fn; },
  clearTimeout(fn) { timers.delete(fn); },
});
const ready = () => jobs.at(-1).emit({ kind: "ready" });
const click = key => el(key).events.click();
function deliver() {
  ready();
  const data = replies.shift();
  jobs.at(-1).emit(data);
  assert.ok(jobs.at(-1).ended);
  assert.equal(timers.size, 0);
  return data.result;
}
assert.deepEqual(deliver().rows, [both]);
click("restore");
assert.equal(el("names").value, initial);
assert.deepEqual(deliver().rows, examples.letters);
for (const [key, expected] of Object.entries(examples)) {
  click(key);
  assert.deepEqual(deliver().rows, expected);
  assert.equal(el("rows").children.length, 6);
  assert.equal(el(key)["aria-pressed"], "true");
}
click("execute");
const old = jobs.at(-1);
ready();
el("names").events.input();
assert.ok(old.ended);
assert.ok(el("sheet").hidden);
assert.equal(el("rows").children.length, 0);
click("restore");
old.emit(replies.shift());
old.onerror();
assert.equal(el(".feedback")["aria-busy"], "true");
assert.deepEqual(deliver().rows, examples.letters);
for (const delay of [20000, 3000]) {
  click("execute");
  if (delay === 3000) ready();
  assert.deepEqual([...timers.values()], [delay]);
  [...timers.keys()][0]();
  assert.ok(jobs.at(-1).ended);
  assert.equal(el("status").dataset.error, "true");
  assert.ok(el("sheet").hidden);
  replies.length = 0;
}
click("execute");
click("execute");
assert.ok(jobs.at(-1).ended);
assert.equal(timers.size, 0);
click("execute");
jobs.at(-1).emit({ kind: "result", result: { ok: true, rows: [] } });
assert.equal(el("status").dataset.error, "true");
click("restore");
assert.deepEqual(deliver().rows, examples.letters);
console.log("PASS standalone I-Regexp: isolated build, copyable code, 3 presets, Unicode offsets, input limits, worker lifecycle");


// The second fixed demo changes both names and presets, including Restore.
// Use the same worker and compiled engine. Never accept custom text from a URL.
function restart(hash, value = initial) {
  el("names").value = value;
  el("pattern").value = el("pattern").defaultValue = pattern;
  for (const [i, key] of Object.keys(examples).entries()) buttons[i].dataset.key = key;
  startRegexDemo({
    document: { getElementById: el, querySelector: el, createElement: () => el(Symbol()) },
    location: { hash }, Worker: WorkerStub,
    setTimeout(fn, ms) { timers.set(fn, ms); return fn; },
    clearTimeout(fn) { timers.delete(fn); },
  });
  assert.equal(el("regex-work").inert, false);
  return deliver().rows;
}
assert.deepEqual(restart("#example=unicode&text=test"), examples.letters);
assert.deepEqual(restart("#example=unicode", "pay-草稿"), [both]);
assert.equal(el("names").value, "pay-草稿");
const extended = [both, miss, part, miss, miss, miss];
assert.deepEqual(restart("#example=unicode"), extended);
assert.equal(el("pattern").value, "𠮷");
assert.equal(el("names").value, "𠮷\n吉\n𠮷野\n吉野\n🌐\n𐐀");
assert.deepEqual(el("rows").children.map(row => row.children[0].children[0].textContent),
  ["U+20BB7", "U+5409", "U+20BB7 U+91CE", "U+5409 U+91CE", "U+1F310", "U+10400"]);
for (const [i, answers] of [
  [1, [miss, both, miss, part, miss, miss]],
  [2, [both, both, part, part, both, both]],
  [0, extended],
]) {
  buttons[i].events.click();
  assert.deepEqual(deliver().rows, answers);
}
el("names").value = "𠮷\nx\n";
el("names").events.input();
assert.equal(el("rows").children.length, 0);
click("restore");
assert.deepEqual(deliver().rows, extended);
assert.deepEqual(selection("𠮷[", 1), [2, 3]);
console.log("PASS fixed Unicode demo: patterns, code points, draft protection, restore");
