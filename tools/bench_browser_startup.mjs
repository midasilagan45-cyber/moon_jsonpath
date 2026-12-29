// Optional, local-only comparison of a modular preview and its staged pages.
// Use the same trusted build for both sides. Supply Playwright as for check_browser_layout.mjs.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { gzipSync } from "node:zlib";

const [dest, ...extra] = process.argv.slice(2);
if (!dest || extra.length) throw new Error("Usage: node tools/bench_browser_startup.mjs STAGED_DIRECTORY");
const { chromium } = createRequire(import.meta.url)("playwright-core");
const source = fileURLToPath(new URL("../web/", import.meta.url));
const views = [
  ["index.html", "worker.mjs", "style.css", "app.mjs", "evaluate.mjs", "samples.mjs", "engine.mjs"],
  ["iregexp.html", "iregexp-worker.mjs", "style.css", "iregexp.css", "iregexp.mjs", "iregexp-engine.mjs"],
];
const inventory = {};
const bodies = new Map();
for (const [side, path] of [["source", source], ["pages", resolve(dest)]]) {
  for (const files of views) {
    for (const file of side === "pages" ? files.slice(0, 2) : files) {
      const data = readFileSync(join(path, file));
      const key = "/" + side + "/" + file;
      bodies.set(key, gzipSync(data, { level: 6 }));
      inventory[key] = createHash("sha256").update(data).digest("hex");
    }
  }
}

let delay = 0;
const server = createServer((req, res) => {
  const body = bodies.get(req.url);
  if (!body || req.method !== "GET") {
    res.writeHead(404).end();
    return;
  }
  const type = req.url.endsWith("mjs") ? "javascript" : req.url.split(".").at(-1);
  const send = () => {
    res.writeHead(200, {
      "Content-Type": "text/" + type + "; charset=utf-8",
      "Content-Encoding": "gzip", "Content-Length": body.length, "Cache-Control": "no-store",
    });
    res.end(body);
  };
  if (delay) setTimeout(send, delay);
  else send();
});

async function measure(browser, side, files) {
  const origin = "http://127.0.0.1:" + server.address().port + "/" + side + "/";
  const context = await browser.newContext({
    locale: "zh-CN", viewport: { width: 1366, height: 850 }, reducedMotion: "reduce", serviceWorkers: "block",
  });
  try {
    const page = await context.newPage();
    const errors = [], requests = [];
    page.on("pageerror", e => errors.push(e.message));
    page.on("request", req => requests.push(req.method() + " " + req.url()));
    page.on("requestfailed", req => errors.push(req.url()));
    await page.addInitScript(() => {
      const observer = new MutationObserver(() => {
        if (/^(查询完成|已检查 \d+ 行)/.test(document.getElementById("status")?.textContent)) {
          window.firstResult = performance.now();
          observer.disconnect();
        }
      });
      observer.observe(document, { subtree: true, childList: true, characterData: true });
    });
    await page.goto(origin + files[0]);
    await page.waitForFunction(() =>
      window.firstResult && performance.getEntriesByName("first-contentful-paint").length);
    if (files[0] === "index.html") {
      assert.match(await page.locator("#metrics").textContent(), /3 行 · 3 个匹配/);
      assert.equal(await page.locator(".extra .trace-link").textContent(), "repay-api");
    } else {
      assert.equal(await page.locator("#counts").textContent(), "整串 2 · 子串 4");
    }
    const expected = side === "pages" ? files.slice(0, 2) : files;
    assert.deepEqual(requests.sort(), expected.map(f => "GET " + origin + f).sort());
    assert.deepEqual(errors, []);
    return await page.evaluate(() => [
      Math.round(window.firstResult),
      Math.round(performance.getEntriesByName("first-contentful-paint")[0].startTime),
    ]);
  } finally {
    await context.close();
  }
}

const browser = await chromium.launch();
const rows = [];
try {
  await new Promise((ok, fail) => server.once("error", fail).listen(0, "127.0.0.1", ok));
  for (delay of [0, 90]) {
    for (let group = 0; group < 10; ++group) {
      for (const files of (group % 2 ? [...views].reverse() : views)) {
        const row = { delay, group, page: files[0] };
        for (const side of (group % 2 ? ["pages", "source"] : ["source", "pages"])) {
          row[side] = await measure(browser, side, files);
        }
        rows.push(row);
      }
    }
  }
  console.log(JSON.stringify({
    chromium: browser.version(), node: process.version, platform: process.platform,
    fields: ["first_result_ms", "first_contentful_paint_ms"], inventory, rows,
  }, null, 2));
} finally {
  await browser.close();
  server.close();
}
