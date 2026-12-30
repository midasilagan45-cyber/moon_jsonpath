import assert from "node:assert/strict";
import { startPlayground } from "../web/app.mjs";
import { samples } from "../web/samples.mjs";

const elements = new Map(), timers = new Map(), made = [];
let seq = 0;
function element(id) {
  if (!elements.has(id)) elements.set(id, {
    value: "", disabled: false, textContent: "", className: "", events: new Map(),
    addEventListener(name, listener) { this.events.set(name, listener); },
    setAttribute(key, value) { this[key] = value; },
    children: [],
    replaceChildren() { this.children.length = 0; },
    append(el) { this.children.push(el); },
  });
  return elements.get(id);
}
class WorkerMock {
  constructor(url, opts) {
    assert.equal(url, "./worker.mjs");
    assert.equal(opts.type, "module");
    this.sent = [];
    this.terminated = false;
    made.push(this);
  }
  postMessage(value) { this.sent.push(value); }
  terminate() { this.terminated = true; }
  emit(data) { this.onmessage({ data }); }
}
startPlayground({
  location: { hash: "#example=locations" },
  document: { getElementById: element, createElement: () => element(Symbol()), addEventListener() {} },
  navigator: { clipboard: { writeText: async () => {} } },
  Worker: WorkerMock,
  setTimeout(fn, ms) { const id = ++seq; timers.set(id, { fn, ms }); return id; },
  clearTimeout(id) { timers.delete(id); },
});
const click = id => element(id).events.get("click")();
function timeout(ms) {
  const entries = [...timers].filter(([, v]) => v.ms === ms);
  assert.equal(entries.length, 1);
  timers.delete(entries[0][0]);
  entries[0][1].fn();
}

let w = made.at(-1);
assert.equal(w.sent.length, 0);
assert.equal(element("metrics").textContent, "加载中");
assert.deepEqual([...timers.values()].map(x => x.ms), [20000]);
w.emit({ kind: "ready" });
assert.equal(w.sent.length, 1);
assert.equal(w.sent[0].query, samples.locations.query);
assert.equal(w.sent[0].document, samples.locations.document);
assert.equal(w.sent[0].format, "json");
assert.deepEqual([...timers.values()].map(x => x.ms), [3000]);
assert.equal(element("metrics").textContent, "运行中");
w.emit({ kind: "ready" });
assert.equal(w.sent.length, 1);
w.emit({ id: w.sent[0].id, result: { ok: true, mode: "values", result: ["a", "a"], count: 2 }, elapsed: 12 });
assert.equal(element("status").textContent, "查询完成");
assert.equal(element("metrics").textContent, "2 个匹配 · 12.00 ms");
assert.equal(w.terminated, true);
assert.equal(timers.size, 0);
assert.equal(element("run").disabled, false);

click("run");
const old = made.at(-1);
timeout(20000);
assert.equal(old.terminated, true);
assert.equal(element("status").textContent, "错误 · engine_load_timeout");
assert.equal(element("copy").disabled, true);
assert.equal(element("run").disabled, false);
click("run");
w = made.at(-1);
old.emit({ kind: "ready" });
assert.equal(w.sent.length, 0);
assert.equal(old.sent.length, 0);
w.emit({ kind: "ready" });
timeout(3000);
assert.equal(element("status").textContent, "错误 · timeout");
assert.equal(element("copy").disabled, true);
assert.equal(element("run").disabled, false);
click("run");
w = made.at(-1);
w.onerror();
assert.equal(element("status").textContent, "错误 · engine_load");
assert.equal(element("copy").disabled, true);
assert.equal(w.terminated, true);
assert.equal(timers.size, 0);

click("run");
const cancelled = made.at(-1);
click("payments");
w = made.at(-1);
assert.equal(cancelled.terminated, true);
cancelled.emit({ kind: "ready" });
assert.equal(w.sent.length, 0);
w.emit({ kind: "ready" });
assert.equal(w.sent[0].format, "jsonl");
const id = w.sent[0].id;
w.emit({ id: id - 1, result: { ok: true, result: ["stale"], count: 1 }, elapsed: 1 });
assert.equal(element("metrics").textContent, "运行中");
w.emit({ id, result: { ok: true, mode: "values", result: [], count: 0 }, elapsed: 1 });
assert.equal(element("status").textContent, "查询完成");
assert.equal(timers.size, 0);

click("run");
w = made.at(-1);
w.emit({ kind: "ready" });
element("query").events.get("input")();
assert.equal(w.terminated, true);
assert.equal(timers.size, 0);
w.emit({ id: w.sent[0].id, result: { ok: true, result: [1], count: 1 }, elapsed: 2 });
assert.equal(element("copy").disabled, true);
assert.equal(element("output").textContent, "");
assert.equal(element("metrics").textContent, "待执行");

function render(result) {
  click("run");
  const worker = made.at(-1);
  worker.emit({ kind: "ready" });
  worker.emit({ id: worker.sent[0].id, result: { ok: true, ...result }, elapsed: 1 });
}
const deep = "[".repeat(600) + "0" + "]".repeat(600);
const nodes = [{ path: "$", value: JSON.parse(deep) }];
for (const jsonl of [false, true]) {
  render({ mode: "nodes", count: 1, jsonl, result: jsonl ? [{ line: 1, result: nodes }] : nodes });
  assert.ok(element("output").textContent.length < 262144);
  const first = element("items").children[0];
  const card = jsonl ? first.children[1] : first;
  assert.equal(card.children[1].textContent.length, deep.length);
  assert.equal(card.children[1].textContent, deep);
}
// Reassemble text nodes and styled tokens as a browser would.
const value = { '中文"\\key': 'quote ": \\ <b> & true -2', a: [1e-10, true, false, null, "𠮷"] };
function preview(nodes) {
  render({ mode: "nodes", count: nodes.length, result: nodes });
  return element("items").children.map(card => card.children[1]);
}
const content = pre => pre.textContent +
  pre.children.map(child => typeof child === "string" ? child : child.textContent).join("");
const [example] = preview([{ path: "$", value }]);
assert.equal(content(example), JSON.stringify(value, null, 2));
assert.deepEqual(example.children.filter(child => child.className).map(child => child.className), [
  "json-key", "json-string", "json-key", "json-scalar", "json-scalar", "json-scalar", "json-scalar", "json-string",
]);
const many = Array.from({ length: 100 }, () => ({ path: "$", value }));
const cards = preview(many);
assert.equal(cards.flatMap(pre => pre.children).filter(child => child.className).length, 512);
assert.ok(cards.every(pre => content(pre) === content(example)));
assert.equal(cards.at(-1).children.length, 0);
assert.equal(content(preview([{ path: "$", value }])[0]), content(example));
assert.equal(element("items").children[0].children[1].children.length, example.children.length);

for (const mode of ["first", "exists"]) {
  for (const count of [0, 1]) {
    render({ mode, count, result: mode === "first" ? { found: !!count, value: null } : !!count });
    assert.equal(element("metrics").textContent, (count ? "有匹配" : "无匹配") + " · 1.00 ms");
  }
  render({ mode, count: 2, jsonl: true, result: [true, false, true].map((found, i) => ({
    line: i + 1, result: mode === "first" ? { found } : found,
  })) });
  assert.equal(element("metrics").textContent, "3 行 · 2 行有匹配 · 1.00 ms");
}

element("query").value = "x".repeat(1025);
const before = made.length;
click("run");
assert.equal(made.length, before);
assert.equal(element("status").textContent, "超过演示输入限制");
assert.equal(element("run").disabled, false);
console.log("Worker lifecycle: ready, independent timeouts, retry, stale message, cancellation, engine error, edit, input limit, bounded rendering, hit labels PASS");
