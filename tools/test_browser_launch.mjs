import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { evaluate } from "../web/evaluate.mjs";
import { startPlayground } from "../web/app.mjs";
import { comparisons, samples } from "../web/samples.mjs";

// Before the app module arrives the initial sample must not overwrite typing.
const html = readFileSync(new URL("../web/index.html", import.meta.url), "utf8");
assert.match(html, /<section [^>]*id="workspace" inert\b/);
assert.match(html, /id="payments" aria-pressed="true"/);
assert.match(html, /id="locations" aria-pressed="false"/);

function launch(hash, expected, report = false, mode = samples[expected].mode) {
  const elements = new Map();
  const createElement = () => ({
    events: new Map(), children: [], textContent: "",
    addEventListener(name, fn) { this.events.set(name, fn); },
    append(...nodes) { this.children.push(...nodes); },
    replaceChildren() { this.children = []; },
    focus({ preventScroll } = {}) { this.focused = preventScroll; },
    setSelectionRange(start, end) { this.range = [start, end]; },
    scrollIntoView() { this.scrolled = true; },
    setAttribute(key, value) { this[key] = value; },
  });
  const element = id => {
    if (!elements.has(id)) elements.set(id, createElement());
    return elements.get(id);
  };
  element.stops = 0;
  startPlayground({
    navigator: { clipboard: { async writeText(text) { element.clipboard = text; } } },
    document: { getElementById: element, createElement, addEventListener() {} },
    ResizeObserver: class {
      constructor(sync) { this.sync = sync; }
      observe() { this.sync(); }
      disconnect() {}
    },
    location: Object.freeze({ hash }), Worker: class {
      constructor() {
        if (element.denyWorker) throw new Error("Worker disabled");
        element.worker = this;
      }
      terminate() { element.stops++; }
      postMessage(request) {
        element.request = request;
        if (element.stall) return;
        const result = evaluate(request);
        assert.equal(result.ok, true, JSON.stringify(result.error));
        const review = request.review?.map(query => evaluate({ ...request, query, mode: "nodes" }));
        this.onmessage({ data: { id: request.id, result, elapsed: 1, review } });
      }
    },
    setTimeout(fn) { element.timeout = fn; }, clearTimeout() {},
  });
  for (const id of ["scenarios", "workspace", "study"]) assert.equal(element(id).inert, false);
  assert.equal(element("go-study").disabled, false);
  const sample = samples[expected];
  assert.equal(element("filename").textContent, sample.file, hash);
  assert.equal(element("document").value, sample.document, hash);
  assert.equal(element("query").value, sample.query, hash);
  assert.equal(element("format").value, sample.format, hash);
  assert.equal(element("mode").value, mode, hash);
  for (const key of Object.keys(samples)) {
    assert.equal(element(key)["aria-pressed"], String(key === expected), hash);
  }
  assert.equal(element("study").open, report, hash);
  assert.equal(!!element("study").scrolled, report, hash);
  assert.equal(!!element("study-heading").focused, report, hash);
  assert.equal(element("study-sample").value, expected, hash);
  assert.equal(element("study-mode").value, "direct", hash);
  return element;
}

{
  const ui = launch("", "payments");
  const done = () => ui.worker.onmessage({ data: { kind: "ready" } });
  const press = id => ui(id).events.get("click")();
  const active = () => !ui("trace").hidden;
  assert.equal(ui("trace-wait").hidden, false);
  assert.equal(active(), false);
  done();
  assert.equal(ui("trace-wait").hidden, true);
  assert.equal(ui.request.review.length, 2);
  assert.equal(active(), true);
  assert.equal(ui("trace-title").textContent, "4 条命中，为什么只留 3 条？");
  assert.equal(ui("trace-name").textContent, "repay-api");
  assert.deepEqual(ui("trace-rows").children.map(tr => tr.children.slice(2).map(td => td.textContent)),
    [[1, 1], [1, 0], [2, 2]]);
  assert.equal(ui("trace-open").textContent, "回查第 2 行原文 →");
  press("trace-open");
  assert.equal(active(), false);
  assert.equal(ui("back").focused, true);
  assert.equal(ui("scene-title").textContent, "JSONPath 实验台");
  done();
  assert.equal(ui("scene-title").textContent, "第 2 行 · repay-api");
  assert.match(ui("scene-copy").textContent, /多了 re，/);
  assert.equal(ui.request.review, undefined);
  assert.equal(ui("document").value, samples.payments.document.split("\n")[1]);
  assert.equal(ui("query").value, "$['spans'][0]");
  assert.equal(JSON.parse(ui("output").textContent)[0].value.service, "repay-api");
  press("back");
  assert.equal(ui("original").focused, true);
  assert.equal(ui("scene-title").textContent, "JSONPath 实验台");
  done();
  assert.equal(ui("query").value, samples.payments.query);
  assert.equal(ui("mode").value, "values");
  assert.equal(active(), true);

  press("alternate");
  done();
  const links = ui("trace-rows").children.flatMap(tr => tr.children[1].children)
    .filter(item => item.className === "trace-link");
  assert.equal(links.length, 1);
  assert.equal(links[0].textContent, "repay-api");
  assert.equal(links[0]["aria-label"], "repay-api，回查第 2 行原文");
  const replay = links[0].events.get("click");
  replay();
  done();
  assert.equal(ui("document").value, samples.payments.document.split("\n")[1]);
  assert.equal(ui("query").value, "$['spans'][0]");
  press("back");
  assert.equal(ui("alternate").focused, true);
  done();
  assert.equal(ui("alternate")["aria-pressed"], "true");
  replay();
  done();
  assert.equal(ui("scene-title").textContent, "第 2 行 · repay-api");
  ui("query").value = "$";
  ui("query").events.get("input")();
  assert.equal(ui("scene-title").textContent, "JSONPath 实验台");
  assert.doesNotMatch(ui("scene-copy").textContent, /多了 re/);
  press("back");
  done();
  press("original");
  const cancelled = ui.worker;
  ui("document").value = samples.payments.document.replace("repay-api", "pay-cash");
  ui("document").events.get("input")();
  cancelled.onmessage({ data: { kind: "ready" } });
  assert.equal(active(), false);
  assert.equal(ui("trace-wait").hidden, true);
  assert.equal(ui("trace-rows").children.length, 0);
  assert.equal(ui("trace-title").textContent, "");
  press("trace-open");
  replay();
  assert.match(ui("document").value, /pay-cash/);
  press("run");
  done();
  assert.equal(ui.request.review, undefined);
  assert.match(ui("document").value, /pay-cash/);
  assert.equal(active(), false);
  press("load");
  ui.worker.onerror();
  assert.equal(ui("trace-wait").hidden, true);
  assert.equal(active(), false);
  assert.equal(ui("intro").hidden, false);
}
for (const choice of ["original", "alternate"]) {
  for (const failure of ["constructor", "error", "timeout", "running-timeout"]) {
    const ui = launch("", "payments");
    const done = () => ui.worker.onmessage({ data: { kind: "ready" } });
    done();
    if (choice === "alternate") {
      ui(choice).events.get("click")();
      done();
    }
    const initial = ui("query").value;
    ui.denyWorker = failure === "constructor";
    ui("trace-open").events.get("click")();
    if (failure === "error") ui.worker.onerror();
    if (failure === "timeout") ui.timeout();
    if (failure === "running-timeout") {
      ui.stall = true;
      done();
      ui.timeout();
      ui.stall = false;
    }
    assert.equal(ui("metrics").textContent, "执行失败");
    assert.equal(ui("scene-title").textContent, "JSONPath 实验台", choice + "/" + failure);
    assert.doesNotMatch(ui("scene-copy").textContent, /多了 re/);
    assert.equal(ui("back").hidden, false);
    ui.denyWorker = false;
    ui("back").events.get("click")();
    done();
    assert.equal(ui("query").value, initial);
    assert.equal(ui(choice).focused, true);
    assert.equal(ui("trace").hidden, false);
  }
}
console.log("Payment landing: actual path difference, replay, restore, edits, cancellation and failure PASS");

{
  const ui = launch("", "payments");
  const doc = ui("document"), mirror = ui("source-view");
  const done = () => ui.worker.onmessage({ data: { kind: "ready" } });
  const press = id => ui(id).events.get("click")();
  const text = node => typeof node === "string" ? node : node.textContent + node.children.map(text).join("");
  doc.clientWidth = mirror.clientWidth = 300;
  doc.scrollHeight = mirror.scrollHeight = 600;
  done();
  assert.equal(text(mirror), doc.value);
  const marked = mirror.children.find(child => child.className === "line marked");
  assert.equal(marked["data-line"], "02");
  assert.equal(marked.children.find(child => child.className === "json-focus").textContent, '"repay-api"');
  assert.equal(mirror["data-fit"], "true");
  mirror.scrollHeight += 20;
  doc.events.get("scroll")();
  assert.equal(mirror["data-fit"], "false");
  const jump = ui("items").children[1].children[0].children[1];
  jump.events.get("click")();
  assert.equal(doc.value.slice(...doc.range), doc.value.split("\n")[1]);
  press("line-back");
  assert.equal(jump.scrolled, true);
  const exact = "[9007199254740993]";
  ui("query").value = "$[*]";
  doc.value = exact + "\n[]";
  doc.events.get("input")();
  assert.equal(mirror.hidden, true);
  assert.equal(mirror.children.length, 0);
  const previous = doc.range;
  jump.events.get("click")();
  assert.equal(doc.range, previous);
  press("run");
  done();
  assert.equal(ui("lookup").hidden, false);
  assert.equal(ui("raw-line").max, "2");
  ui("raw-line").valueAsNumber = 1;
  ui("lookup").events.get("submit")({ preventDefault() {} });
  assert.equal(doc.value.slice(...doc.range), exact);
  assert.equal(ui("output").textContent, '{"line":1,"result":' + exact + '}\n{"line":2,"result":[]}\n');
  assert.equal(text(mirror), doc.value);
  press("load");
  assert.equal(ui("lookup").hidden, true);
  assert.equal(ui("line-back").hidden, true);
}
console.log("JSONL source: exact text, visual fallback, selection, return, stale controls and raw numbers PASS");

{
  // The very same string copied from the UI can also be checked against
  // actual CLI stdout. No shell interprets the test inputs.
  const compare = process.argv.includes("--check-cli");
  const ui = launch("#example=payments&view=matches", "payments", false, "matches");
  const done = () => ui.worker.onmessage({ data: { kind: "ready" } });
  const press = id => ui(id).events.get("click")();
  const doc = ui("document"), query = ui("query"), output = ui("output");
  const db = '{"level":"ERROR","service":"pay-db","code":"timeout"}';
  const api = '{"level":"ERROR","service":"pay-api","code":"rejected"}';
  const queue = '{"level":"ERROR","service":"pay-queue","code":"full"}';
  const repay = '{"level":"ERROR","service":"repay-api","code":"refused"}';
  let checks = 0, cli = 0;
  async function checkLines(...lines) {
    const expected = lines.map(line => line + "\n").join("");
    assert.equal(output.textContent, expected);
    assert.equal(ui("copy").disabled, lines.length === 0);
    ui.clipboard = undefined;
    await ui("copy").events.get("click")();
    assert.equal(ui.clipboard, lines.length ? expected : undefined);
    assert.equal(ui("mode").value, "matches");
    checks++;
    if (!compare) return;
    for (const target of ["js", "wasm", "wasm-gc", "native"]) {
      const actual = execFileSync(process.env.MOON_BIN || "moon", [
        "run", "--frozen", "--target", target, "cmd/query", "--", "--jsonl",
        "--query", query.value, "--mode", "matches", "--json", doc.value,
      ], { cwd: new URL("../", import.meta.url), timeout: 120000 });
      assert.deepEqual(actual, Buffer.from(expected), target + " CLI case " + checks);
      cli++;
    }
  }

  done();
  await checkLines(db, api, queue);
  assert.equal(ui.stops, 1);
  assert.equal(ui("trace").hidden, false);
  assert.equal(ui("items").children[1].children[0].children[0].textContent, "命中 2 · 来自第 3 行");
  press("view");
  assert.equal(ui("raw-unit").textContent, "条命中");
  ui("raw-line").valueAsNumber = 2;
  ui("lookup").events.get("submit")({ preventDefault() {} });
  assert.equal(doc.value.slice(...doc.range), samples.payments.document.split("\n")[2]);
  press("alternate");
  done();
  await checkLines(db, repay, api, queue);
  assert.equal(ui("items").children[1].className, "record changed");
  assert.match(ui("metrics").textContent, /3 → 4 个匹配/);
  press("trace-open");
  done();
  assert.equal(ui("match-toggle").hidden, true);
  press("back");
  done();
  assert.equal(ui("mode").value, "matches");
  press("match-toggle");
  done();
  assert.equal(ui("mode").value, "values");
  press("match-toggle");
  done();
  for (const [input, expr, ...want] of [
    ["[null,1]\r\n[]\r\n[2]", "$[*]", "null", "1", "2"],
    ["[[1,2],false]\n[]", "$[1,0,1]", "false", "[1,2]", "false"],
    ['["a\\nb","🌙","<tag>"]', "$[*]", '"a\\nb"', '"🌙"', '"<tag>"'],
    ["[9007199254740993,1e999,-9007199254740993]", "$[*]", "9007199254740993", "1e999", "-9007199254740993"],
    ["[]\n[]", "$[*]"],
    ['{"v":[]}\n{"v":null}\n{}', "$.v", "[]", "null"],
    ['{"2":1,"1":0}', "$", '{"2":1,"1":0}'],
  ]) {
    doc.value = input;
    query.value = expr;
    doc.events.get("input")();
    press("run");
    done();
    await checkLines(...want);
  }
  ui("format").value = "json";
  ui("format").events.get("change")();
  done();
  assert.equal(ui("matches").disabled, true);
  assert.equal(ui("mode").value, "values");
  assert.equal(ui("match-toggle").hidden, true);
  console.log("Per-match JSONL:", checks, "browser cases PASS");
  if (compare) {
    assert.equal(cli, 36);
    console.log("Per-match JSONL:", cli, "CLI stdout comparisons PASS");
  }
}

for (const key of Object.keys(samples)) {
  launch("#example=" + key, key);
  launch("#example=" + key + "&view=bench", key, true);
}
for (const hash of [
  "#unknown", "#example=__proto__", "#example=constructor", "#example=union", "#query=$.secrets",
  "#example=%70ayments", "#example=payments&query=$", "#example=endpoints&example=payments",
  "#example=payments&document=0", "#example=payments&view=unknown", "#example=payments\n",
  "#example=__proto__&view=bench", "#example=payments&view=bench&query=$",
]) launch(hash, "locations");

const el = launch("", "payments");
const select = (id, value) => {
  el(id).value = value;
  el(id).events.get("change")();
};
// Independent readings from the pinned prepare-once report. A swap between
// direct and prepared still has the same aggregate win and warning counts.
const jsRatios = () => el("study-rows").children[0].children.slice(1, 3)
  .map(cell => cell.children[0].textContent);
assert.deepEqual(jsRatios(), ["2.163×", "2.098×"]);
assert.doesNotMatch(el("study-warning").textContent, /JS（/);
select("study-mode", "prepared");
assert.deepEqual(jsRatios(), ["4.901×", "5.212×"]);
assert.match(el("study-warning").textContent, /6329212.*JS（1\.040 \/ 0\.884）/);
el("query").value = "$.draft";
let checked = 0, flagged = 0, undecided = 0;
for (const [key, sample] of Object.entries(samples)) {
  select("study-sample", key);
  for (const mode of ["direct", "prepared", "first"]) {
    select("study-mode", mode);
    assert.equal(el("query").value, "$.draft");
    assert.equal(el("document").value, samples.payments.document);
    assert.equal(el("study-query").textContent, sample.query);
    const data = comparisons[mode + "-" + (key === "locations" ? "catalog" : key)];
    const expectedRows = Object.entries(data);
    const rows = el("study-rows").children;
    assert.equal(rows.length, 4);
    let wins = 0, leads = 0, warnings = 0;
    for (const [i, [target, { ratios, aa, verdict }]] of expectedRows.entries()) {
      const [name, first, second, decision] = rows[i].children;
      assert.equal(name.textContent.toLowerCase(), target);
      for (const [j, cell] of [first, second].entries()) {
        const [ratio, count] = ratios[j];
        const [amount, groups, meter] = cell.children;
        assert.equal(amount.textContent, ratio + "×");
        assert.equal(groups.textContent, count + "/10");
        assert.equal(meter.value, Number(ratio));
        assert.ok(meter.max >= meter.value);
        assert.equal(el("study-scale").textContent, "当前表满格 " + meter.max + "×");
        wins += count;
      }
      if (aa) {
        assert.ok(el("study-warning").textContent.includes(name.textContent + "（" + aa.join(" / ") + "）"));
        warnings++;
      }
      assert.equal(decision.textContent, { Git: "本库领先", "—": "未决", MoonJSON: "对方领先" }[verdict]);
      if (verdict === "Git") leads++;
      if (verdict === "—") undecided++;
      checked++;
    }
    assert.equal(el("study-score").textContent, leads + "/4 端本库领先 · " + wins + "/80 组更快");
    assert.equal(el("study-warning").hidden, !warnings);
    flagged += warnings;
  }
}
assert.deepEqual([checked, flagged, undecided], [36, 15, 0]);
assert.equal(el.stops, 0);
el("locations").events.get("click")();
assert.equal(el.stops, 1);
assert.equal(el("study-sample").value, "locations");
assert.equal(el("study-mode").value, "first");
console.log("Browser launch: 6 preset links, 13 fallbacks, 36 comparison cells, 15 warnings, 0 undecided PASS");

for (const name of ["locations", "payments", "endpoints"]) {
  const ui = launch("#example=" + name, name);
  const send = (id, event = "click") => ui(id).events.get(event)();
  const done = () => ui.worker.onmessage({ data: { kind: "ready" } });
  const rows = () => ui("output").textContent.trim().split("\n").map(line => JSON.parse(line));
  const original = samples[name];
  assert.equal(ui("compare").hidden, false);
  assert.equal(ui("original")["aria-pressed"], "true");
  send("alternate");
  assert.equal(ui.stops, 1); // Supersede the original query before it finishes.
  done();
  // No completed original query yet, so no before/after value is valid.
  assert.doesNotMatch(ui("metrics").textContent, /→/);
  const variant = ui("query").value;
  assert.notEqual(variant, original.query);
  assert.equal(ui("alternate")["aria-pressed"], "true");
  assert.equal(ui("study-query").textContent, original.query);
  assert.equal(ui("document").value, original.document);
  if (name === "payments") {
    assert.deepEqual(rows().map(row => row.result.length), [1, 1, 2]);
    assert.equal(rows()[1].result[0].service, "repay-api");
    ui("mode").value = "nodes";
    send("mode", "change");
    done();
    const node = rows()[1].result[0];
    assert.equal(node.path, "$['spans'][0]");
    const second = ui("items").children[1];
    const hit = second.children.find(child => child.className === "hit");
    hit.children.find(child => child.className === "path").events.get("click")();
    done();
    assert.equal(ui("compare").hidden, true);
    assert.deepEqual(JSON.parse(ui("output").textContent), [node]);
    send("back");
    done();
    assert.equal(ui("query").value, variant);
    assert.equal(ui("document").value, original.document);
    assert.equal(ui("mode").value, "nodes");
    assert.equal(ui("compare").hidden, false);
    assert.equal(ui("alternate")["aria-pressed"], "true");
  } else if (name === "locations") {
    const hits = JSON.parse(ui("output").textContent);
    assert.deepEqual(hits.map(hit => hit.value), ["素描本", "橡皮", "素描本", "墨水"]);
  } else {
    assert.deepEqual(JSON.parse(ui("output").textContent), [
      { path: "$['test']['edge']['endpoints'][2]", value: { url: "http://text.example", tls: "false" } },
    ]);
  }
  send("original");
  done();
  assert.equal(ui("query").value, original.query);
  assert.equal(ui("original")["aria-pressed"], "true");
  const counts = { locations: [2, 4], payments: [3, 4], endpoints: [2, 1] };
  const [start, end] = counts[name];
  assert.ok(ui("metrics").textContent.includes(end + " → " + start + " 个匹配"));
  send("alternate");
  done();
  assert.ok(ui("metrics").textContent.includes(start + " → " + end + " 个匹配"));
  if (name === "payments") {
    const changes = ui("items").children.filter(row => row.className === "record changed");
    assert.equal(changes.length, 1);
    const [count, jump] = changes[0].children[0].children;
    assert.equal(count.textContent, "第 2 行 · 0 → 1 个匹配");
    assert.equal(jump["aria-label"], "定位原文第 2 行");
  }
  send("go-study");
  assert.equal(ui("study").open, true);
  assert.equal(ui("study-heading").focused, true);
  assert.equal(ui("query").value, variant);
  ui("mode").value = "paths";
  send("mode", "change");
  done();
  send("original");
  done();
  assert.ok(ui("metrics").textContent.includes(end + " → " + start + " 个匹配"));
  assert.equal(ui("trace").hidden, name !== "payments");
  if (name === "payments") assert.deepEqual(rows()[1].result, []);

  // A second toggle cancels the first. Neither a late error nor a late
  // result from the superseded Worker may overwrite the current query.
  send("alternate");
  const stale = ui.worker;
  send("original");
  stale.onerror();
  assert.equal(ui("metrics").textContent, "加载中");
  done();
  const settled = ui("output").textContent;
  assert.doesNotMatch(ui("metrics").textContent, /→/);
  stale.onmessage({ data: { kind: "ready" } });
  stale.onerror();
  assert.equal(ui("output").textContent, settled);
  assert.equal(ui("query").value, original.query);

  for (const mode of ["first", "exists", "check"]) {
    ui("mode").value = mode;
    send("mode", "change");
    done();
    send("original");
    done();
    assert.doesNotMatch(ui("metrics").textContent, /→/);
    send("alternate");
    done();
    assert.equal(ui.request.review, undefined);
    assert.equal(ui("trace").hidden, true);
    assert.doesNotMatch(ui("metrics").textContent, /→/);
  }
  for (const key of ["document", "query", "format"]) {
    send(name);
    const draft = { document: "{}", query: "$.draft", format: original.format === "json" ? "jsonl" : "json" };
    ui(key).value = draft[key];
    send(key, key === "format" ? "change" : "input");
    assert.equal(ui("compare").hidden, true);
    const active = ui.worker;
    send("alternate");
    assert.equal(ui(key).value, draft[key]);
    assert.equal(ui.worker, active);
  }
  ui("example").value = "store";
  send("example", "change");
  assert.equal(ui("compare").hidden, true);
}
console.log("Three contrast queries: worker execution, path replay, return, draft protection PASS");
