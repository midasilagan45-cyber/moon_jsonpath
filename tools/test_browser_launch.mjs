import assert from "node:assert/strict";
import { startPlayground } from "../web/app.mjs";
import { comparisons, samples } from "../web/samples.mjs";

function launch(hash, expected, report = false) {
  const elements = new Map();
  const createElement = () => ({
    events: new Map(), children: [],
    addEventListener(name, fn) { this.events.set(name, fn); },
    append(...nodes) { this.children.push(...nodes); },
    replaceChildren() { this.children = []; },
    focus({ preventScroll }) { this.focused = preventScroll; },
    scrollIntoView() { this.scrolled = true; },
    setAttribute(key, value) { this[key] = value; },
  });
  const element = id => {
    if (!elements.has(id)) elements.set(id, createElement());
    return elements.get(id);
  };
  element.stops = 0;
  startPlayground({
    document: { getElementById: element, createElement, addEventListener() {} },
    location: Object.freeze({ hash }), Worker: class { terminate() { element.stops++; } },
    setTimeout() {}, clearTimeout() {},
  });
  const sample = samples[expected];
  assert.equal(element("filename").textContent, sample.file, hash);
  assert.equal(element("document").value, sample.document, hash);
  assert.equal(element("query").value, sample.query, hash);
  assert.equal(element("format").value, sample.format, hash);
  assert.equal(element("mode").value, sample.mode, hash);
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

for (const key of Object.keys(samples)) {
  launch("#example=" + key, key);
  launch("#example=" + key + "&view=bench", key, true);
}
for (const hash of [
  "", "#example=__proto__", "#example=constructor", "#example=union", "#query=$.secrets",
  "#example=%70ayments", "#example=payments&query=$", "#example=endpoints&example=payments",
  "#example=payments&document=0", "#example=payments&view=unknown", "#example=payments\n",
  "#example=__proto__&view=bench", "#example=payments&view=bench&query=$",
]) launch(hash, "locations");

const el = launch("#example=payments", "payments");
const select = (id, value) => {
  el(id).value = value;
  el(id).events.get("change")();
};
// Independent readings from the pinned 2972e2f report. A swap between
// direct and prepared still has the same aggregate win and warning counts.
const jsRatios = () => el("study-rows").children[0].children.slice(1, 3)
  .map(cell => cell.children[0].textContent);
assert.deepEqual(jsRatios(), ["2.091×", "2.134×"]);
assert.match(el("study-warning").textContent, /3cbf8d6.*JS（0\.994 \/ 1\.173）/);
select("study-mode", "prepared");
assert.deepEqual(jsRatios(), ["4.646×", "4.806×"]);
assert.equal(el("study-warning").hidden, true);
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
assert.deepEqual([checked, flagged, undecided], [36, 4, 4]);
assert.equal(el.stops, 0);
el("locations").events.get("click")();
assert.equal(el.stops, 1);
assert.equal(el("study-sample").value, "locations");
assert.equal(el("study-mode").value, "first");
console.log("Browser launch: 6 preset links, 13 fallbacks, 36 comparison cells, 4 warnings, 4 undecided PASS");
