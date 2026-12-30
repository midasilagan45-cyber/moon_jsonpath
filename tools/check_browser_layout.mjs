// Optional browser check. Use an existing Playwright + Chromium install.
// Serve only a locally built preview in memory, or open an extracted ZIP.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [folder, flag] = process.argv.slice(2);
if (!folder || (flag && flag !== "--offline")) {
  throw new Error("Usage: node tools/check_browser_layout.mjs SITE_DIRECTORY [--offline]");
}
const { chromium } = createRequire(import.meta.url)("playwright-core");
const root = resolve(folder);
const offline = flag === "--offline";
const origin = "https://preview.invalid";
const url = offline ? pathToFileURL(join(root, "index.html")).href : origin + "/index.html";
const widths = [
  320, 336, 360, 375, 390, 412, 480, 540, 541, 560, 621, 720, 750, 760, 761, 800,
  850, 851, 900, 901, 975, 1024, 1100, 1101, 1152, 1200, 1280, 1366, 1440, 1600, 1920, 2560,
];
const views = [
  ["index.html", "payments"],
  ["index.html#example=locations", "locations"],
  ["index.html#example=endpoints", "endpoints"],
  ["iregexp.html", "pay-\\p{L}+"],
  ["iregexp.html#example=unicode", "𠮷"],
];
const browser = await chromium.launch();
const errors = [];
let layouts = 0, returns = 0;
try {
  const page = await browser.newPage({ locale: "zh-CN", hasTouch: true, reducedMotion: "reduce", offline });
  page.on("pageerror", error => errors.push(String(error)));
  page.on("request", request => {
    const target = new URL(request.url());
    if (/^https?:$/.test(target.protocol) && (offline || target.origin !== origin)) errors.push(target.href);
  });
  if (!offline) {
    await page.route("**/*", route => {
      const { origin: host, pathname } = new URL(route.request().url());
      const file = pathname.slice(1);
      if (host !== origin || !/^[a-z0-9-]+\.(html|css|mjs)$/.test(file)) return route.abort();
      const type = file.endsWith(".mjs") ? "javascript" : file.split(".").pop();
      return route.fulfill({ path: join(root, file), contentType: "text/" + type + "; charset=utf-8" });
    });
  }
  // The decorated view is optional. It must exactly mirror the source
  // or leave the native editor visible, also after a resize.
  let mirrors = 0, edits = 0;
  const frame = () => page.evaluate(() => new Promise(done =>
    requestAnimationFrame(() => requestAnimationFrame(() => done()))));
  const checkSource = async () => {
    await frame();
    const state = await page.evaluate(() => {
      const src = document.querySelector("#document"), mirror = document.querySelector("#source-view");
      const fit = mirror.clientWidth === src.clientWidth && Math.abs(mirror.scrollHeight - src.scrollHeight) <= 1;
      const plain = getComputedStyle(src).color !== "rgba(0, 0, 0, 0)";
      return {
        exact: src.value === mirror.textContent, inert: mirror.inert && mirror.ariaHidden === "true",
        fit, active: !mirror.hidden && getComputedStyle(mirror).visibility === "visible",
        plain, focused: document.activeElement === src, scroll: Math.abs(src.scrollTop - mirror.scrollTop),
      };
    });
    assert.ok(state.inert && state.exact);
    assert.equal(state.active, state.fit);
    assert.equal(state.plain, !state.active || state.focused);
    if (state.active) {
      assert.ok(state.scroll <= 1);
      mirrors++;
    }
  };
  const ready = () => page.waitForFunction(() =>
    /^(查询完成|已检查)/.test(document.getElementById("status").textContent));
  const size = width => page.setViewportSize({ width, height: width < 760 ? 844 : 800 });
  for (const [view, expected] of views) {
    // Fragment changes intentionally preserve drafts. Test a fresh launch.
    await page.goto("about:blank");
    await page.goto(new URL(view, url).href);
    await ready();
    if (view.startsWith("iregexp")) {
      assert.equal(await page.locator("#pattern").inputValue(), expected, view);
    } else {
      assert.equal(await page.locator('.scenario[aria-pressed="true"]').getAttribute("id"), expected, view);
    }
    for (const width of widths) {
      await size(width);
      if (view.startsWith("index")) await checkSource();
      const issues = await page.evaluate(() => {
        const problems = [];
        if (document.documentElement.scrollWidth > innerWidth) problems.push("page overflow");
        if (document.getAnimations().length) problems.push("motion with reduced motion enabled");
        const parts = "header, nav, h1, .trace-panel, #trace :is(th, td), .scenario, .bar, #notice, " +
          ".pane-title, #execute, #presets, .regex :is(th, td), .intro, footer";
        for (const el of document.querySelectorAll(parts)) {
          if (el.clientWidth && el.scrollWidth > el.clientWidth + 1) problems.push(el.id || el.className || el.tagName);
        }
        const query = document.getElementById("query");
        if (query && query.scrollHeight > query.clientHeight + 1) problems.push("preset query scrolls");
        return problems;
      });
      assert.deepEqual(issues, [], view + " at " + width + "px: " + issues.join(", "));
      layouts++;
    }
  }

  await page.goto(url);
  await ready();
  const input = page.locator("#document");
  const original = await input.inputValue();
  for (const width of [320, 390, 1366]) {
    await size(width);
    await page.locator("#trace-export").click();
    for (const [kind, marker] of [["code", "fn main"], ["cli", "moonx "], ["test", "assert_eq"]]) {
      await page.locator("#pick-" + kind).click();
      assert.ok((await page.locator("#recipe-source").inputValue()).includes(marker));
      assert.ok(await page.locator("#recipe").evaluate(el => el.open && el.scrollWidth <= el.clientWidth + 1));
    }
    await page.keyboard.press("Escape");
    await page.locator("#recipe").waitFor({ state: "hidden" });
  }
  for (const width of [320, 360, 390, 541, 760, 761, 851, 1024, 1280, 1366, 1920]) {
    await size(width);
    for (const keyboard of [false, true]) {
      const link = page.locator("#trace-rows .trace-link");
      assert.equal(await link.textContent(), "repay-api");
      if (keyboard) {
        await page.locator("#trace-open").focus();
        await page.keyboard.press("Tab");
        assert.ok(await page.locator("#trace-export").evaluate(el => document.activeElement === el));
        await page.keyboard.press("Tab");
        assert.ok(await link.evaluate(el => document.activeElement === el));
        await page.keyboard.press("Enter");
      } else {
        await link.tap();
      }
      await ready();
      assert.equal(await input.inputValue(), original.split("\n")[1]);
      assert.equal(await page.locator("#query").inputValue(), "$['spans'][0]");
      assert.equal(await page.locator("#scene-title").textContent(), "第 2 行 · repay-api");
      assert.equal(JSON.parse(await page.locator("#output").textContent())[0].value.service, "repay-api");
      for (const id of ["scene-title", "back"]) {
        const bounds = await page.locator("#" + id).boundingBox();
        assert.ok(bounds && bounds.y >= 0 && bounds.y + bounds.height <= page.viewportSize().height, id + " at " + width);
      }
      assert.equal(await page.evaluate(() => document.activeElement.id), "back");
      if (keyboard) await page.keyboard.press("Enter");
      else await page.locator("#back").tap();
      await ready();
      assert.equal(await input.inputValue(), original);
      assert.equal(await page.evaluate(() => document.activeElement.id), "original");
      returns++;
    }
  }
  const query = page.locator("#query");
  const extra = page.locator("#source-view .marked .json-focus");
  for (const width of [320, 360, 390, 480, 540, 541, 690, 760, 761, 810, 850, 851, 920, 1024, 1180, 1366, 1536]) {
    await size(width);
    assert.equal(await extra.textContent(), '"repay-api"');
    assert.equal(await page.locator("#source-view .marked").getAttribute("data-line"), "02");
    const prev = await query.inputValue();
    await query.evaluate(el => {
      scrollTo(0, 0);
      el.focus({ preventScroll: true });
      el.setSelectionRange(2, 2);
    });
    await frame();
    const before = await query.boundingBox();
    await page.keyboard.type("x");
    await frame();
    const after = await query.boundingBox();
    assert.ok(Math.abs(after.y - before.y) <= 1, "query moved on edit at " + width);
    assert.equal(await query.inputValue(), prev.slice(0, 2) + "x" + prev.slice(2));
    assert.equal(await page.evaluate(() => document.activeElement.id), "query");
    assert.equal(await page.locator("#trace-rows tr, #source-view .line, #items .record").count(), 0);
    assert.ok(await page.locator("#source-view").isHidden());
    await page.keyboard.press("Backspace");
    await page.keyboard.press("Control+Enter");
    await ready();
    assert.equal(await query.inputValue(), prev);
    await checkSource();
    edits++;
  }
  // Preview is text only, including exact numbers, markup, whitespace and the final newline.
  await size(390);
  const custom = '{ "金额" : 9007199254740993, "rate": -3.51E+2, "raw":"<img src=x>" }\n';
  const run = async text => {
    await input.fill(text);
    await page.locator("#run").click();
    await ready();
    assert.equal(await input.inputValue(), text);
  };
  await query.fill("$.rate");
  await run(custom);
  await checkSource();
  assert.equal(await page.locator("#source-view img, #source-view .marked").count(), 0);
  assert.equal(await page.locator("#source-view .json-scalar").allTextContents().then(v => v.join(" ")),
    "9007199254740993 -3.51E+2");
  await input.focus();
  await checkSource();
  await page.locator("#query").focus();
  await page.emulateMedia({ forcedColors: "active" });
  assert.ok(await input.evaluate(el => getComputedStyle(el).color !== "rgba(0, 0, 0, 0)"));
  await page.emulateMedia({ forcedColors: "none" });
  // A font or wrapping mismatch must restore the native text. A new fit can recover.
  await page.locator("#source-view").evaluate(el => el.style.width = "50%");
  await size(540);
  await checkSource();
  await page.locator("#source-view").evaluate(el => el.style.removeProperty("width"));
  await size(390);
  await checkSource();
  let jumps = 0;
  for (const width of [320, 390, 760, 851, 1366]) {
    await size(width);
    const rows = Array.from({ length: 24 }, (_, n) =>
      JSON.stringify({ id: n + 1, message: "🌓支付排障".repeat(width === 760 ? 90 : 15) }));
    const text = rows.join("\n") + "\n";
    await query.fill("$.id");
    await run(text);
    const raw = await page.locator("#output").textContent();
    const native = text.length > 8192;
    assert.equal(await page.locator("#source-view").isHidden(), native);
    for (const line of [24, 1, 12]) {
      const jump = page.getByRole("button", { name: "定位原文第 " + line + " 行", exact: true });
      if (line === 1) await jump.tap();
      else {
        await jump.focus();
        await page.keyboard.press("Enter");
      }
      await frame();
      const selected = await input.evaluate(el => ({
        text: el.value.slice(el.selectionStart, el.selectionEnd), active: document.activeElement === el,
        offset: el.scrollTop, range: el.scrollHeight - el.clientHeight,
      }));
      assert.ok(selected.active);
      assert.equal(selected.text, rows[line - 1]);
      if (line === 24) assert.ok(selected.offset > selected.range / 2, "selection below viewport");
      if (line === 1) assert.ok(selected.offset < selected.range / 2, "selection above viewport");
      assert.equal(await query.inputValue(), "$.id");
      assert.equal(await input.inputValue(), text);
      assert.equal(await page.locator("#output").textContent(), raw);
      if (!native) await checkSource();
      const back = page.locator("#line-back");
      assert.equal(await back.textContent(), "第 " + line + " 行 · 返回结果");
      if (line === 12) {
        const before = await input.boundingBox();
        await page.keyboard.type("x");
        await frame();
        const after = await input.boundingBox();
        assert.ok(Math.abs(before.y - after.y) <= 1, "source moved while editing at " + width);
        assert.equal(await page.evaluate(() => document.activeElement.id), "document");
        assert.ok(await back.isHidden());
        assert.equal(await page.locator("#items").textContent(), "");
      } else {
        await back.click();
        assert.ok(await jump.evaluate(el => el === document.activeElement));
      }
      jumps++;
    }
  }
  // Never recode an exact payload or allocate hundreds of cards to support a jump.
  await size(320);
  await query.fill("$[*]");
  const big = "[9007199254740993]";
  for (const count of [2, 256]) {
    const lines = Array(count).fill("[]");
    if (count === 2) lines[0] = big;
    await run(lines.join("\n"));
    const raw = await page.locator("#output").textContent();
    if (count === 2) assert.equal(raw, '{"line":1,"result":' + big + '}\n{"line":2,"result":[]}\n');
    assert.equal(await page.locator("#items .record").count(), 0);
    const number = page.locator("#raw-line");
    assert.equal(await number.getAttribute("max"), String(count));
    await number.fill(String(count + 1));
    assert.equal(await number.evaluate(el => el.validity.rangeOverflow), true);
    await number.fill(String(count));
    await number.press("Enter");
    assert.equal(await input.evaluate(el => el.value.slice(el.selectionStart, el.selectionEnd)), "[]");
    assert.equal(await input.evaluate(el => el.selectionStart), lines.join("\n").lastIndexOf("[]"));
    await page.locator("#line-back").click();
    assert.equal(await page.evaluate(() => document.activeElement.id), "raw-open");
    assert.equal(await page.locator("#output").textContent(), raw);
  }
  await input.fill(original + "{");
  await page.locator("#run").click();
  await page.locator("#locate").click();
  assert.ok(await page.locator("#lookup").isHidden());
  assert.equal(await input.evaluate(el => el.value.slice(el.selectionStart, el.selectionEnd)), "{");
  assert.ok(await page.locator("#source-view").isHidden());
  await page.locator("#payments").click();
  await ready();
  // The output ordinal is independent of the physical input line.
  await page.goto("about:blank");
  await page.goto(url + "#example=payments&view=matches");
  await ready();
  const hits = page.locator("#match-toggle"), rawNumber = page.locator("#raw-line");
  const matched = (await page.locator("#output").textContent()).trimEnd().split("\n").map(JSON.parse);
  assert.deepEqual(matched.map(x => x.service), ["pay-db", "pay-api", "pay-queue"]);
  const oldQuery = await query.inputValue();
  for (const width of [320, 390, 480, 541, 760, 851, 920, 1366]) {
    await size(width);
    assert.equal(await page.locator("#mode").inputValue(), "matches");
    const notice = page.locator("#notice");
    const before = await notice.boundingBox();
    await hits.tap();
    await ready();
    const after = await notice.boundingBox();
    assert.ok(Math.abs(after.height - before.height) <= 1, "toggle reflow at " + width);
    assert.deepEqual((await page.locator("#output").textContent()).trimEnd().split("\n")
      .map(s => JSON.parse(s).result.length), [1, 0, 2]);
    await hits.focus();
    await page.keyboard.press("Enter");
    await ready();
    assert.equal(await input.inputValue(), original);
    assert.equal(await query.inputValue(), oldQuery);
    assert.equal(await page.locator("#items .record").count(), 3);
    assert.equal(await page.locator(".record-heading").evaluateAll(els =>
      els.every(el => el.scrollWidth <= el.clientWidth + 1)), true);
    const jump = page.getByRole("button", { name: "定位原文第 3 行，命中 2", exact: true });
    await jump.tap();
    assert.equal(await input.evaluate(el => el.value.slice(el.selectionStart, el.selectionEnd)), original.split("\n")[2]);
    await page.locator("#line-back").click();
    assert.ok(await jump.evaluate(el => document.activeElement === el));
  }
  await size(320);
  await query.fill("$[*]");
  const many = "[" + Array(110).fill("1").join(",") + "]";
  await run("[]\n" + many + "\n[]\n[9007199254740993]");
  assert.match(await page.locator("#metrics").textContent(), /输入 4 行 · 111 个匹配/);
  assert.equal(await page.locator("#items .record").count(), 0);
  assert.equal(await rawNumber.getAttribute("max"), "111");
  assert.equal(await page.locator("#output").textContent(), "1\n".repeat(110) + "9007199254740993\n");
  for (const [ordinal, expected] of [[110, many], [111, "[9007199254740993]"]]) {
    await rawNumber.fill(String(ordinal));
    await rawNumber.press("Enter");
    assert.equal(await input.evaluate(el => el.value.slice(el.selectionStart, el.selectionEnd)), expected);
    await page.locator("#line-back").click();
  }
  await run("[]\n[]");
  assert.equal(await page.locator("#output").textContent(), "");
  assert.ok(await page.locator("#copy").isDisabled());
  assert.ok(await page.locator("#lookup").isHidden());
  await input.fill("[1]\n{");
  await page.locator("#run").click();
  await page.locator("#locate").waitFor();
  assert.ok(await page.locator("#copy").isDisabled());
  assert.ok(await page.locator("#lookup").isHidden());
  await page.locator("#payments").click();
  await ready();
  // The scrollable card list must also be usable without a pointer.
  await size(390);
  await input.fill(Array(24).fill(original.split("\n")[0]).join("\n"));
  await page.locator("#run").click();
  await ready();
  await page.locator("#copy").focus();
  await page.keyboard.press("Tab");
  const results = page.getByRole("region", { name: "查询明细，可上下滚动" });
  assert.ok(await results.evaluate(el => el === document.activeElement));
  await page.keyboard.press("PageDown");
  await page.waitForFunction(() => document.querySelector(".result-body").scrollTop > 0);
  assert.deepEqual(errors, []);
  console.log("PASS Chromium", browser.version(), offline ? "offline" : "local",
    layouts, "layouts,", returns, "replays with return,", mirrors, "aligned previews,", edits, "stable edits,",
    jumps, "source jumps, 8 match-mode switches with return, 111-hit lookup, keyboard scroll, no external HTTP(S) requests or errors observed on tested pages");
} finally {
  await browser.close();
}
