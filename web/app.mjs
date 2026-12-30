import { samples, comparisons } from "./samples.mjs";
import { makeRecipe, recipeProject } from "./recipes.mjs";

const examples = {
  ...samples,
  store: {
    document: { store: { book: [
      { title: "Systems", price: 9.5 }, { title: "Networks", price: 28 }, { title: "Databases", price: 12 },
    ] } },
    query: "$.store.book[?@.price < 15].title",
  },
  config: {
    document: { services: [{ id: "api", owner: "team-a" }, { id: "worker", owner: null }, { id: "legacy" }] },
    query: "$.services[?@.owner == null].id",
  },
  logs: {
    document: [
      { level: "INFO", message: "ready" },
      { level: "ERROR", message: "disk full" },
      { level: "WARN", message: "slow" },
    ],
    query: "$[?match(@.level, 'ERROR|WARN')].message",
  },
  union: { document: { events: ["A", "B", "C", "D", "E"].map(id => ({ id })) }, query: "$.events[4,0,4,-1].id" },
};
const tips = {
  locations: "价格低于 100 且有库存。点击路径，分别回查两个同名商品。",
  payments: "只保留支付服务的 ERROR 记录。第二行的 repay-api 不满足整串匹配。",
  endpoints: "只匹配布尔值 false。字符串、空值和缺少 tls 的配置都不会命中。",
  store: "将价格上限改为 30，观察命中数量变化。",
  config: "字段缺失和 JSON null 有不同的含义。",
  logs: "使用 I-Regexp 同时匹配 ERROR 与 WARN。",
  union: "重复索引会产生重复结果，顺序保留。",
};

// The engine evaluates both variants. Keep the measured query and its
// timings separate from interactive edits, even when the sample is the same.
const contrasts = {
  locations: {
    labels: ["低价且有货", "只看价格"],
    query: "$.products[?@.price < 100].name",
    tip: "去掉库存条件，看看库存为零和未标库存的商品会怎样。",
  },
  payments: {
    labels: ["match 整串", "search 子串"],
    query: '$.spans[?@.level == "ERROR" && search(@.service, "pay-.*")]',
    tip: "第二行也包含 pay-。切换到节点模式，点击路径回查原始记录。",
  },
  endpoints: {
    labels: ["布尔值 false", '字符串 "false"'],
    query: '$..endpoints[?@.tls == "false"]',
    tip: "字符串和布尔值类型不同。比较两次命中的 URL 和路径。",
  },
};
const sampleLabels = { locations: "商品筛选", payments: "支付排障", endpoints: "配置审计" };
const targetLabels = { js: "JS", wasm: "Wasm", "wasm-gc": "Wasm-GC", native: "Native" };
const modeLabels = { direct: "直接查询", prepared: "预编译后复用", first: "逐份编译再查" };
const calls = {
  direct: "每份文档直接调用 query_values 和 select，均传入表达式。",
  prepared: "先调用 prepare_values 和 compile，只计重复执行的时间。",
  first: "每份文档重新调用 prepare_values 和 compile，再执行一次，两步都计时。",
};

function installStudy(document, $, open) {
  const sample = $("study-sample"), mode = $("study-mode");
  mode.value = "direct";
  sample.value = "locations";

  function render() {
    const key = sample.value, method = mode.value;
    const data = comparisons[method + "-" + (key === "locations" ? "catalog" : key)];
    const rows = Object.values(data);
    const scale = Math.ceil(Math.max(...rows.flatMap(row => row.ratios.map(([r]) => Number(r)))));
    const warnings = [];
    $("study-scale").textContent = "当前表满格 " + scale + "×";
    $("study-name").textContent = sampleLabels[key] + " · " + modeLabels[method] + " · 固定样本";
    $("study-call").textContent = calls[method];
    $("study-query").textContent = samples[key].query;
    $("study-rows").replaceChildren();
    let wins = 0, leads = 0;
    for (const [target, row] of Object.entries(data)) {
      const tr = document.createElement("tr");
      const heading = document.createElement("th");
      heading.scope = "row";
      heading.textContent = targetLabels[target];
      tr.append(heading);
      for (const [ratio, count] of row.ratios) {
        wins += count;
        const cell = document.createElement("td");
        const bar = document.createElement("meter");
        bar.setAttribute("aria-hidden", "true");
        bar.max = scale;
        bar.value = Number(ratio);
        const amount = document.createElement("b");
        amount.textContent = ratio + "×";
        const groups = document.createElement("span");
        groups.textContent = count + "/10";
        cell.append(amount, groups, bar);
        tr.append(cell);
      }
      const verdict = document.createElement("td");
      if (row.verdict === "Git") leads++;
      verdict.textContent = { Git: "本库领先", MoonJSON: "对方领先", "—": "未决" }[row.verdict];
      verdict.className = row.verdict === "Git" ? "lead" : "";
      tr.append(verdict);
      $("study-rows").append(tr);
      if (row.aa) warnings.push(targetLabels[target] + "（" + row.aa.join(" / ") + "）");
    }
    $("study-score").textContent = leads + "/4 端本库领先 · " + wins + "/80 组更快";
    $("study-warning").hidden = warnings.length === 0;
    $("study-warning").textContent = warnings.length
      ? "旧版 6329212 同一程序重复运行有波动 · " + warnings.join("、") + "。至少一轮比值超出 0.9–1.1，请留意测量噪声。"
      : "";
  }

  for (const control of [sample, mode]) control.addEventListener("change", render);
  $("study").open = open;
  return key => {
    if (Object.hasOwn(samples, key)) sample.value = key;
    render();
  };
}

function serialize(result) {
  if (result.exact !== undefined) return result.exact;
  if (result.jsonl) {
    if (result.mode === "matches") {
      return result.result.map(row => row.result.length ? row.result.join("\n") + "\n" : "").join("");
    }
    return result.result.map(row => JSON.stringify(row) + "\n").join("");
  }
  return display(result.ok ? result.result : result.error);
}

// Limit expansion before allocating indentation. Each structural character
// adds at most one newline and two spaces per open container. Counting even
// brackets in strings is conservative. Card inputs total at most 32768 units.
function display(value, card = false) {
  const compact = JSON.stringify(value);
  if (compact.length > 16384) return compact;
  const opens = compact.match(/[\[{]/g)?.length ?? 0;
  const budget = card ? 8 * compact.length : 262144;
  if ((2 + 2 * opens) * compact.length > budget) return compact;
  return JSON.stringify(value, null, 2);
}

export function startPlayground({ document, location, navigator, Worker, ResizeObserver, setTimeout, clearTimeout }) {
  const $ = id => document.getElementById(id);
  let active = null;
  let serial = 0;
  let current;
  let traceHit = null;
  let previous = null;
  let output = "";
  let lastCounts = null;
  let resultVersion = 0;
  let completed = null;
  let recipeKind = "";
  let previewId = 0;
  const recipes = {
    code: ["MoonBit 代码", "main.mbt", "按开头注释安装依赖并设置 moon.pkg。保存为 main.mbt，运行 moon run --target js ."],
    cli: ["终端命令", "query.sh", "需 MoonBit SDK，首次运行需联网。粘贴到 Bash 可能留下命令历史，请先脱敏。"],
    test: ["回归测试", "query_wbtest.mbt", "按开头注释配置依赖。保存为 query_wbtest.mbt，运行 moon test --target js。期望值取自本次运行，请先核对。"],
  };

  function renderRecipe(kind) {
    if (!completed) return;
    const { request, result } = completed;
    const [name, file, help] = recipes[kind];
    recipeKind = kind;
    previewId++;
    $("recipe-title").textContent = file + " · " + request.mode;
    $("recipe-help").textContent = help;
    $("recipe-status").textContent = "";
    $("recipe-copy").textContent = "复制" + name;
    $("recipe-source").value = makeRecipe(kind, request, result);
    $("recipe-source").scrollTop = $("recipe-source").scrollLeft = 0;
    for (const key of Object.keys(recipes)) $("pick-" + key).setAttribute("aria-pressed", String(key === kind));
    if (!$("recipe").open) $("recipe").showModal();
  }

  function discardRecipe() {
    previewId++;
    $("recipe-source").value = "";
    $("recipe-status").textContent = "";
    if ($("recipe").open) $("recipe").close();
  }

  for (const key of Object.keys(recipes)) {
    $("emit-" + key).addEventListener("click", () => renderRecipe(key));
    $("pick-" + key).addEventListener("click", () => renderRecipe(key));
  }
  $("trace-export").addEventListener("click", () => renderRecipe("code"));
  $("recipe-close").addEventListener("click", discardRecipe);
  $("recipe").addEventListener("cancel", discardRecipe);
  $("recipe-copy").addEventListener("click", async () => {
    const id = previewId, field = $("recipe-source");
    try {
      await navigator.clipboard.writeText(field.value);
      if (id === previewId) $("recipe-status").textContent = "已复制";
    } catch {
      if (id !== previewId) return;
      field.focus();
      field.select();
      $("recipe-status").textContent = "已全选，请手动复制";
    }
  });
  function downloadRecipe(name, blob) {
    const link = document.createElement("a");
    link.download = name;
    link.href = URL.createObjectURL(blob);
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
  }
  $("recipe-download").addEventListener("click", () => {
    const text = $("recipe-source").value;
    downloadRecipe(recipes[recipeKind][1], new Blob([text + (text.endsWith("\n") ? "" : "\n")],
      { type: "text/plain;charset=utf-8" }));
  });
  $("recipe-project").addEventListener("click", () => {
    if (completed) downloadRecipe("jsonpath-check.zip", recipeProject(completed.request, completed.result));
  });

  const offlineHelp = location?.protocol === "file:"
    ? "请完整解压并用支持本地 Worker 的浏览器打开，或改用在线版。" : "";
  function status(message, error = false) {
    $("status").textContent = message;
    $("status").className = error ? "error" : "";
  }

  function input() {
    return {
      document: $("document").value, query: $("query").value,
      mode: $("mode").value, format: $("format").value,
    };
  }

  function fill(data) {
    $("document").value = data.document;
    $("query").value = data.query;
    $("mode").value = data.mode;
    $("format").value = data.format;
    $("document").scrollTop = 0;
    $("query").scrollTop = 0;
  }

  function clearResult() {
    resultVersion++;
    completed = null;
    discardRecipe();
    for (const key of Object.keys(recipes)) $("emit-" + key).disabled = true;
    $("recipe-hint").textContent = "成功执行后即可生成";
    traceHit = null;
    $("trace").hidden = true;
    $("trace-name").textContent = "";
    $("trace-title").textContent = "";
    $("trace-open").textContent = "";
    $("trace-rows").replaceChildren();
    sourceSize?.disconnect();
    $("source-view").hidden = true;
    $("source-view").replaceChildren();
    // Keep the query editor in place when the comparison disappears.
    // A selected row still uses the shorter replay view.
    $("intro").className = current === "payments" && !previous ? "trace-panel with-guide" : "intro";
    $("intro").hidden = false;
    $("scene-title").textContent = "JSONPath 实验台";
    $("scene-copy").textContent = "选择场景，修改查询，直接查看匹配的值与位置。";
    output = "";
    clearLocation();
    $("lookup").hidden = true;
    matchLines = null;
    $("raw-line").max = "";
    $("output").textContent = "";
    $("output").hidden = true;
    $("items").replaceChildren();
    $("items").hidden = false;
    $("locate").hidden = true;
    $("locate").onclick = null;
    $("copy").disabled = true;
    $("view").disabled = true;
    $("view").hidden = true;
    $("view").textContent = "原始输出";
  }

  function stop() {
    if (active) {
      clearTimeout(active.timer);
      active.worker.terminate();
      active = null;
    }
    $("run").disabled = false;
    $("trace-wait").hidden = true;
    $("intro").hidden = !$("trace").hidden;
  }

  function selectPath(path, line, replay = null) {
    const source = input();
    previous ??= {
      ...source, focusOnReturn: replay?.focusOnReturn,
      file: $("filename").textContent, tip: $("tip").textContent,
    };
    $("back").hidden = false;
    if (line !== undefined) {
      source.document = source.document.split("\n")[line - 1];
      $("filename").textContent = "原始第 " + line + " 行";
    }
    fill({ ...source, query: path, format: "json", mode: "nodes" });
    $("tip").textContent = "按路径回查原文，返回可恢复上次查询。";
    run(false, replay);
  }

  function append(parent, tag, value, className = "") {
    const el = document.createElement(tag);
    el.className = className;
    el.textContent = value;
    parent.append(el);
    return el;
  }

  // Only the unedited payment sample has a known rule about service names.
  // Compare paths within each JSONL record. Paths can repeat across records.
  function drawTrace([strict, loose]) {
    if (!strict.ok || !loose.ok || !strict.jsonl || !loose.jsonl ||
        strict.result.length !== loose.result.length || loose.count !== strict.count + 1) return;
    let extra = null;
    const rows = [];
    for (const [index, row] of loose.result.entries()) {
      const kept = strict.result[index];
      if (row.line !== kept.line) return;
      const paths = new Set(kept.result.map(node => node.path));
      for (const node of row.result) {
        if (paths.delete(node.path)) continue;
        if (extra || !node.value.service.includes("pay-") || node.value.service.startsWith("pay-")) return;
        extra = { line: row.line, path: node.path, service: node.value.service };
      }
      if (paths.size) return;
      rows.push({ line: row.line, hits: row.result, kept: kept.result.length });
    }
    if (!extra) return;
    $("trace-title").textContent = loose.count + " 条命中，为什么只留 " + strict.count + " 条？";
    $("trace-name").textContent = extra.service;
    $("trace-open").textContent = "回查第 " + extra.line + " 行原文 →";
    for (const { line, hits, kept } of rows) {
      const tr = append($("trace-rows"), "tr", "", line === extra.line ? "extra" : "");
      append(tr, "th", String(line).padStart(2, "0")).scope = "row";
      const names = append(tr, "td", "");
      for (const { path, value } of hits) {
        if (line === extra.line && path === extra.path) {
          const link = append(names, "button", value.service, "trace-link");
          link.type = "button";
          link.setAttribute("aria-label", value.service + "，回查第 " + line + " 行原文");
          link.addEventListener("click", openTrace);
        } else {
          append(names, "span", value.service);
        }
      }
      append(tr, "td", hits.length);
      append(tr, "td", kept);
    }
    traceHit = extra;
    $("intro").hidden = true;
    $("trace").hidden = false;
  }

  function openTrace() {
    updateContrast();
    if (!traceHit || $("compare").hidden) return;
    const choice = $("query").value === samples.payments.query ? "original" : "alternate";
    selectPath(traceHit.path, traceHit.line, { ...traceHit, focusOnReturn: choice });
    $("back").focus({ preventScroll: true });
    $("scene-title").scrollIntoView({ block: "start" });
    $("back").scrollIntoView({ block: "nearest" });
  }
  $("trace-open").addEventListener("click", openTrace);

  // Only decorate small, already serialized previews. Never parse a
  // number again, split a quoted string, or turn data into HTML.
  let highlightBudget = 0;
  function drawValue(parent, text) {
    if (!highlightBudget || text.length > 1024) {
      append(parent, "pre", text);
      return;
    }
    highlightBudget = highlight(append(parent, "pre", ""), text, highlightBudget);
  }

  function highlight(pre, text, budget, focus = null) {
    const tokens = /"(?:[^"\\]|\\.)*"|true|false|null|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?/g;
    let start = 0;
    for (const { 0: token, index } of text.matchAll(tokens)) {
      if (index > start) pre.append(text.slice(start, index));
      start = index + token.length;
      let end = start;
      while (text[end] === " " || text[end] === "\t") end++;
      const kind = text[end] === ":" ? "key" : token[0] === '"' ? "string" : "scalar";
      append(pre, "span", token, token === focus ? "json-focus" : "json-" + kind);
      if (--budget === 0) break;
    }
    if (start < text.length) pre.append(text.slice(start));
    return budget;
  }

  // Mirror short, validated inputs only. Never round-trip through JSON.parse.
  const editor = $("document"), view = $("source-view");
  function syncSource() {
    if (view.hidden) return;
    // A resize can change line wrapping. Restore the native preview until
    // the gutter, text and scrollable area fit again.
    const fits = view.clientWidth > 0 && view.clientWidth === editor.clientWidth &&
      Math.abs(view.scrollHeight - editor.scrollHeight) <= 1;
    view.setAttribute("data-fit", String(fits));
    if (!fits) return;
    view.scrollTop = editor.scrollTop;
    view.scrollLeft = editor.scrollLeft;
  }
  editor.addEventListener("scroll", syncSource);
  const sourceSize = typeof ResizeObserver === "function" ? new ResizeObserver(syncSource) : null;

  function drawSource() {
    const text = editor.value;
    if (!sourceSize || !text || text.length > 8192) return;
    const lines = text.split("\n");
    if (lines.length > 99) return;
    let budget = 512;
    for (const [i, line] of lines.entries()) {
      if (i) view.append("\n");
      if (!line && i === lines.length - 1) break;
      const marked = traceHit?.line === i + 1;
      const row = append(view, "span", "", marked ? "line marked" : "line");
      row.setAttribute("data-line", String(i + 1).padStart(2, "0"));
      budget = highlight(row, line, budget, marked ? JSON.stringify(traceHit.service) : null);
      if (!budget) return;
    }
    view.setAttribute("data-final-lf", String(text.endsWith("\n")));
    // Check geometry after layout and before paint. A synchronous read here
    // would force a second layout while the result is still being built.
    view.setAttribute("data-fit", "false");
    view.hidden = false;
    sourceSize.observe(editor);
  }

  function drawMatches(parent, nodes, mode, line) {
    if (!nodes.length) append(parent, "p", "没有匹配的节点", "empty");
    for (const [index, node] of nodes.entries()) {
      const path = mode === "nodes" ? node.path : node;
      const hit = append(parent, "div", "", "hit");
      append(hit, "strong", "匹配 " + String(index + 1).padStart(2, "0"));
      if (mode === "nodes") drawValue(hit, display(node.value, true));
      const link = append(hit, "button", path, "path");
      link.type = "button";
      link.title = "只查询这个位置";
      if (path.length > 1024) {
        link.disabled = true;
        link.title = "路径超过演示查询长度限制";
      } else {
        link.addEventListener("click", () => selectPath(path, line));
      }
    }
  }

  // Keep a return path to the initiating control only while it is visible.
  let returnTo = null;
  let matchLines = null;
  function clearLocation() {
    returnTo = null;
    $("filename").hidden = false;
    $("line-back").hidden = true;
    $("line-back").textContent = "";
  }
  $("line-back").addEventListener("click", () => {
    const target = returnTo;
    clearLocation();
    if (!target) return;
    target.focus();
    target.scrollIntoView({ block: "nearest" });
  });
  $("lookup").addEventListener("submit", e => {
    e.preventDefault();
    if ($("lookup").hidden) return;
    const number = $("raw-line").valueAsNumber;
    if (!Number.isInteger(number) || number < 1) return;
    if (!matchLines) return selectLine(number, $("raw-open"));
    // Output lines count hits. Multiple hits can come from one request.
    const row = matchLines.find(item => item.end >= number);
    if (row) selectLine(row.line, $("raw-open"));
  });

  function selectLine(line, origin = null) {
    const lines = editor.value.split("\n");
    if (!Number.isInteger(line) || line < 1 || line > lines.length) return;
    if (origin) {
      returnTo = origin;
      $("filename").hidden = true;
      $("line-back").textContent = "第 " + line + " 行 · 返回结果";
      $("line-back").hidden = false;
    }
    const from = lines.slice(0, line - 1).reduce((sum, text) => sum + text.length + 1, 0);
    // Focusing a collapsed caret reveals the start even when the whole
    // range is longer than the viewport. Keep that end active.
    editor.setSelectionRange(from, from);
    editor.focus();
    editor.setSelectionRange(from, from + lines[line - 1].length, "backward");
    editor.scrollIntoView({ block: "center" });
  }

  function recordHeading(label, line, ordinal = 0) {
    const block = append($("items"), "div", "", "record");
    const heading = append(block, "div", "", "record-heading");
    append(heading, "strong", label);
    const jump = append(heading, "button", "定位原文", "source-jump");
    jump.type = "button";
    jump.setAttribute("aria-label", "定位原文第 " + line + " 行" + (ordinal ? "，命中 " + ordinal : ""));
    const version = resultVersion;
    jump.addEventListener("click", () => {
      if (version === resultVersion && !$("items").hidden) selectLine(line, jump);
    });
    return block;
  }

  function draw(result, before) {
    output = serialize(result);
    $("output").textContent = output;
    $("copy").disabled = !result.ok || !output;
    const nodes = result.mode === "nodes" || result.mode === "paths";
    const perHit = result.mode === "matches";
    const canPreview = result.ok && result.exact === undefined && (nodes || result.jsonl) && result.count <= 100 &&
      output.length <= 32768 && (!result.jsonl || perHit || result.result.length <= 100);
    $("output").hidden = canPreview;
    $("items").hidden = !canPreview;
    $("view").disabled = !canPreview || !output;
    $("view").hidden = !canPreview || !output;
    // The original JSONL output can contain exact values that must never
    // be converted through JavaScript numbers. Index lines independently.
    if (result.ok && result.jsonl && output) {
      if (perHit) {
        let end = 0;
        matchLines = result.result.map(row => {
          end += row.result.length;
          return { line: row.line, end };
        });
      }
      $("raw-line").setAttribute("aria-label", perHit ? "命中序号" : "原文行号");
      $("raw-unit").textContent = perHit ? "条命中" : "行";
      $("raw-line").max = String(perHit ? result.count : result.result.length);
      $("raw-line").value = "1";
      $("lookup").hidden = canPreview;
    }
    if (!canPreview) return;
    highlightBudget = 512;
    if (!result.jsonl) {
      drawMatches($("items"), result.result, result.mode);
      return;
    }
    if (!result.result.length) append($("items"), "p", "输入为空，没有记录", "empty");
    else if (perHit && !result.count) append($("items"), "p", "没有匹配的值，逐条输出为空", "empty");
    let ordinal = 0;
    for (const row of result.result) {
      const prev = before?.lines?.get(row.line);
      const count = nodes || perHit || result.mode === "values" ? row.result.length : null;
      const changed = prev !== undefined && prev !== count;
      if (perHit) {
        for (const text of row.result) {
          ordinal++;
          const label = "命中 " + ordinal + " · 来自第 " + row.line + " 行";
          const block = recordHeading(label, row.line, ordinal);
          if (changed) block.className = "record changed";
          drawValue(block, text);
        }
        continue;
      }
      let label = "第 " + row.line + " 行";
      if (count !== null) {
        label += " · " + (changed ? prev + " → " : "") + count + " 个匹配";
      }
      const block = recordHeading(label, row.line);
      if (changed) block.className = "record changed";
      if (nodes) {
        drawMatches(block, row.result, result.mode, row.line);
      } else if (result.mode === "values") {
        if (!row.result.length) append(block, "p", "没有匹配的节点", "empty");
        for (const value of row.result) drawValue(block, JSON.stringify(value));
      } else {
        drawValue(block, JSON.stringify(row.result));
      }
    }
  }

  function showError(error) {
    const row = error.line;
    const position = error.kind === "query" && / at (\d+):/.exec(error.message);
    const prefix = row ? "第 " + row + " 行 · " : "";
    status(prefix + "错误 · " + error.kind, true);
    if (!row && !position) return;
    $("locate").hidden = false;
    $("locate").onclick = () => {
      if (row) return selectLine(row);
      // Engine offsets count Unicode scalars. DOM offsets count UTF-16 units.
      const target = $("query");
      const chars = Array.from(target.value);
      const offset = Number(position[1]);
      const from = chars.slice(0, offset).join("").length;
      const to = from + (chars[offset]?.length ?? 0);
      target.focus();
      target.setSelectionRange(from, to);
    };
  }

  function finish(ticket, result, elapsed, review) {
    if (active?.ticket !== ticket) return;
    const { before, replay, request } = active;
    stop();
    draw(result, before);
    if (result.ok) {
      completed = { request, result };
      for (const key of Object.keys(recipes)) $("emit-" + key).disabled = false;
      $("recipe-hint").textContent = "使用本次查询 · 仅在本地生成";
      // Tie the explanation to this successful replay. A failed or
      // cancelled Worker must never restore a stale sample conclusion.
      if (replay) {
        const { line, service } = replay;
        $("scene-title").textContent = "第 " + line + " 行 · " + service;
        $("scene-copy").textContent = "pay- 前面多了 " + service.slice(0, service.indexOf("pay-")) +
          "，只有 search 会命中。";
      }
      const rows = result.jsonl ? (result.mode === "matches" ? "输入 " : "") + result.result.length + " 行 · " : "";
      let matches = result.count + " 个匹配";
      if (result.mode === "check") matches = "语法有效";
      if (result.mode === "first" || result.mode === "exists") {
        matches = result.jsonl ? result.count + " 行有匹配" : result.count ? "有匹配" : "无匹配";
      }
      if (!$("compare").hidden && ["nodes", "paths", "values", "matches"].includes(result.mode)) {
        if (current === "payments" && review) drawTrace(review);
        // Only keep counts for a completed preset. "first" and "exists"
        // count matching lines, not matching nodes.
        lastCounts = {
          count: result.count,
          lines: result.jsonl ? new Map(result.result.map(r => [r.line, r.result.length])) : null,
        };
        if (before && before.count !== result.count) matches = before.count + " → " + matches;
      }
      if (result.mode !== "check") drawSource();
      $("metrics").textContent = rows + matches + " · " + elapsed.toFixed(2) + " ms";
      status(result.exact === undefined ? "查询完成" : "查询完成，已保留引擎输出原文");
    } else {
      $("metrics").textContent = "执行失败";
      showError(result.error);
    }
  }

  function updateContrast() {
    const pair = contrasts[current], sample = samples[current];
    const { document: text, query, format } = input();
    // A textarea normalizes CRLF. Never replace a draft or a selected row.
    const visible = pair && !previous && format === sample.format &&
      text === sample.document.replace(/\r\n?/g, "\n") &&
      (query === sample.query || query === pair.query);
    $("compare").hidden = !visible;
    if (!visible) return;
    const alternate = query === pair.query;
    $("original").textContent = pair.labels[0];
    $("alternate").textContent = pair.labels[1];
    $("original").setAttribute("aria-pressed", String(!alternate));
    $("alternate").setAttribute("aria-pressed", String(alternate));
    $("tip").textContent = alternate ? pair.tip : tips[current];
  }

  for (const id of ["original", "alternate"]) {
    $(id).addEventListener("click", () => {
      updateContrast();
      if ($("compare").hidden) return;
      const query = id === "original" ? samples[current].query : contrasts[current].query;
      if ($("query").value === query) return;
      $("query").value = query;
      $("query").scrollTop = 0;
      run(true);
    });
  }

  $("match-toggle").addEventListener("click", () => {
    if ($("match-toggle").hidden) return;
    $("mode").value = $("mode").value === "matches" ? "values" : "matches";
    run();
  });

  function run(compare = false, replay = null) {
    const batch = $("format").value === "jsonl";
    $("matches").hidden = $("matches").disabled = !batch;
    if (!batch && $("mode").value === "matches") $("mode").value = "values";
    const perHit = $("mode").value === "matches";
    $("match-toggle").hidden = !batch || !(perHit || $("mode").value === "values");
    $("match-toggle").textContent = perHit ? "按请求分组" : "只看命中";
    const before = compare === true ? lastCounts : null;
    lastCounts = null;
    updateContrast();
    stop();
    clearResult();
    const request = input();
    if (current === "payments" && !$("compare").hidden &&
        ["nodes", "paths", "values", "matches"].includes(request.mode)) {
      request.review = [samples.payments.query, contrasts.payments.query];
    }
    if (request.query.length > 1024 || request.document.length > 65536) {
      $("metrics").textContent = "执行失败";
      status("超过演示输入限制", true);
      return;
    }
    let worker;
    try {
      worker = new Worker("./worker.mjs", { type: "module" });
    } catch (e) {
      $("metrics").textContent = "执行失败";
      status("无法启动引擎 · " + (offlineHelp || e.message), true);
      return;
    }
    if (request.review) {
      $("intro").hidden = true;
      $("trace-wait").hidden = false;
    }
    const ticket = ++serial;
    const fail = (kind, message) => finish(ticket, { ok: false, error: { kind, message } }, 0);
    active = { worker, ticket, before, replay, request, phase: "loading",
      timer: setTimeout(() => fail("engine_load_timeout", "引擎资源加载超时。" + (offlineHelp || "请检查网络并重试。")), 20000) };
    $("run").disabled = true;
    $("metrics").textContent = "加载中";
    status("正在加载 MoonBit 引擎…");
    worker.onmessage = ({ data }) => {
      if (active?.ticket !== ticket) return;
      if (data.kind === "ready" && active.phase === "loading") {
        clearTimeout(active.timer);
        active.phase = "running";
        active.timer = setTimeout(() => fail("timeout", "运行超时，请缩小输入或查询范围。"), 3000);
        $("metrics").textContent = "运行中";
        status("正在本地执行 MoonBit 引擎…");
        worker.postMessage({ id: ticket, ...request });
        return;
      }
      if (active.phase === "running" && data.id === ticket) finish(ticket, data.result, data.elapsed, data.review);
    };
    worker.onerror = () => fail("engine_load", "引擎初始化或运行失败。" + (offlineHelp || "请使用 HTTP(S) 打开页面。"));
  }

  function load(name, mode = null) {
    const item = examples[name];
    current = name;
    updateStudy(name);
    previous = null;
    $("back").hidden = true;
    for (const key of Object.keys(samples)) $(key).setAttribute("aria-pressed", String(key === name));
    $("example").value = Object.hasOwn(samples, name) ? "" : name;
    $("filename").textContent = item.file || "示例文档";
    $("tip").textContent = tips[name];
    fill({ ...item, document: typeof item.document === "string" ? item.document : JSON.stringify(item.document, null, 2),
      format: item.format || "json", mode: mode ?? item.mode ?? "nodes" });
    run();
  }

  function edited() {
    lastCounts = null;
    $("compare").hidden = true;
    stop();
    clearResult();
    $("tip").textContent = "按 Ctrl / ⌘ + Enter 执行，或点击执行查询。";
    $("metrics").textContent = "待执行";
    status("输入已修改");
  }

  for (const key of Object.keys(samples)) $(key).addEventListener("click", () => load(key));
  $("example").addEventListener("change", () => {
    if ($("example").value) load($("example").value);
  });
  $("load").addEventListener("click", () => load(current));
  $("back").addEventListener("click", () => {
    if (!previous) return;
    const { focusOnReturn } = previous;
    fill(previous);
    $("filename").textContent = previous.file;
    $("tip").textContent = previous.tip;
    previous = null;
    $("back").hidden = true;
    run();
    if (focusOnReturn && !$("compare").hidden) {
      // Restore synchronously. A late Worker must never move focus out of a draft.
      $(focusOnReturn).focus({ preventScroll: true });
      $(focusOnReturn).scrollIntoView({ block: "nearest" });
    }
  });
  $("document").addEventListener("input", () => {
    $("filename").textContent = "自定义文档";
    edited();
  });
  $("query").addEventListener("input", edited);
  $("mode").addEventListener("change", run);
  $("format").addEventListener("change", () => { edited(); run(); });
  $("run").addEventListener("click", run);
  $("view").addEventListener("click", () => {
    const raw = $("output").hidden;
    clearLocation();
    $("lookup").hidden = !raw || !$("raw-line").max;
    $("items").hidden = raw;
    $("output").hidden = !raw;
    $("view").textContent = raw ? "查看卡片" : "原始输出";
  });
  $("copy").addEventListener("click", async () => {
    if ($("copy").disabled) return;
    const version = resultVersion;
    try {
      await navigator.clipboard.writeText(output);
      if (version === resultVersion) status("已复制结果");
    } catch {
      if (version === resultVersion) {
        if ($("output").hidden) $("view").click();
        status("无法访问剪贴板，请手动选择并复制。", true);
      }
    }
  });
  document.addEventListener("keydown", e => {
    if (!$("recipe").open && !e.isComposing && (e.ctrlKey || e.metaKey) && e.key === "Enter") {
      e.preventDefault();
      run();
    }
  });
  // Resolve a fixed example once. Never read editor contents from URLs or
  // overwrite a draft on a later fragment change.
  const named = Object.keys(samples);
  const report = named.find(key => location?.hash === `#example=${key}&view=bench`);
  const initial = report ?? named.find(key => location?.hash === `#example=${key}`);
  const updateStudy = installStudy(document, $, Boolean(report));
  if (location?.hash === "#example=payments&view=matches") load("payments", "matches");
  else load(initial ?? (location?.hash ? "locations" : "payments"));
  function showStudy() {
    $("study").open = true;
    $("study-heading").focus({ preventScroll: true });
    $("study").scrollIntoView({ block: "start" });
  }
  $("go-study").addEventListener("click", showStudy);
  $("payment-study").addEventListener("click", () => {
    $("study-mode").value = "direct";
    updateStudy("payments");
    showStudy();
  });
  $("payment-study").disabled = false;
  // Until the preset and event handlers exist, an early edit would be lost.
  // The editor is usable immediately, including while its Worker is loading.
  for (const id of ["scenarios", "workspace", "study"]) $(id).inert = false;
  $("go-study").disabled = false;
  if (report) showStudy();
}

if (typeof window !== "undefined") startPlayground(window);
