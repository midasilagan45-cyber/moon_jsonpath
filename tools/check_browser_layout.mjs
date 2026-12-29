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
  for (const width of [320, 360, 390, 541, 760, 761, 851, 1024, 1280, 1366, 1920]) {
    await size(width);
    for (const keyboard of [false, true]) {
      const link = page.locator("#trace-rows .trace-link");
      assert.equal(await link.textContent(), "repay-api");
      if (keyboard) {
        await page.locator("#trace-open").focus();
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
    layouts, "layouts,", returns, "replays with return, keyboard scroll, no external HTTP(S) requests or errors observed on tested pages");
} finally {
  await browser.close();
}
