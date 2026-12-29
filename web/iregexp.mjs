const presets = {
  letters: ["pay-\\p{L}+", "前缀为 pay-，后面至少一个 Unicode 字母。中文也算字母。"],
  any: ["pay-.*", "允许空后缀。点号可匹配除回车和换行外的字符。"],
  ascii: ["pay-[a-z]+", "只接受 a 到 z 的小写英文字母。留意 pay-支付 的变化。"],
};

// The engine reports scalar offsets. Only the input element needs UTF-16.
export function selection(text, offset) {
  const chars = Array.from(text);
  const start = chars.slice(0, offset).join("").length;
  return [start, start + (chars[offset]?.length ?? 0)];
}

export function startRegexDemo({ document, location, navigator, Worker, setTimeout, clearTimeout }) {
  const offlineHelp = location?.protocol === "file:"
    ? "请完整解压并用支持本地 Worker 的浏览器打开，或改用在线版。" : "";
  const $ = id => document.getElementById(id);
  const pattern = $("pattern"), names = $("names"), execute = $("execute");
  const buttons = [...$("presets").querySelectorAll("button")];
  const initial = names.defaultValue;
  let active = null;
  let position = null;

  function message(text, failed = false) {
    $("status").textContent = text;
    $("status").dataset.error = String(failed);
  }

  function stop() {
    const job = active;
    active = null;
    if (job) {
      clearTimeout(job.timer);
      job.worker.terminate();
    }
    execute.textContent = "运行规则";
    document.querySelector(".feedback").setAttribute("aria-busy", "false");
  }

  function reset() {
    stop();
    position = null;
    pattern.removeAttribute("aria-invalid");
    $("where").hidden = true;
    $("sheet").hidden = true;
    $("counts").textContent = "";
    $("rows").replaceChildren();
    let hint = "输入 I-Regexp 模式。字符类外的 ^ 和 $ 是普通字符。";
    for (const button of buttons) {
      const [value, description] = presets[button.dataset.key];
      const selected = pattern.value === value;
      button.setAttribute("aria-pressed", String(selected));
      if (selected) hint = description;
    }
    $("hint").textContent = hint;
  }

  function display(result, inputs) {
    if (!result.ok) {
      if (Number.isInteger(result.offset)) {
        position = selection(pattern.value, result.offset);
        const label = position[0] === pattern.value.length ? "规则末尾" : "第 " + (result.offset + 1) + " 个字符";
        pattern.setAttribute("aria-invalid", "true");
        $("where").hidden = false;
        message(label + " · " + result.message, true);
      } else {
        message(result.message, true);
      }
      return;
    }

    const pairs = result.rows;
    if (!Array.isArray(pairs) || pairs.length !== inputs.length ||
        pairs.some(pair => !Array.isArray(pair) || pair.length !== 2 ||
          pair.some(v => typeof v !== "boolean") || (pair[0] && !pair[1]))) {
      message("引擎返回内容异常，请刷新后重试。", true);
      return;
    }
    let full = 0, found = 0;
    for (const [index, [whole, part]] of pairs.entries()) {
      if (whole) full++;
      if (part) found++;
      const row = document.createElement("tr");
      if (whole !== part) row.className = "different";
      const name = document.createElement("th");
      name.scope = "row";
      name.textContent = inputs[index] || "（空字符串）";
      if (!inputs[index]) name.className = "empty";
      row.append(name);
      for (const hit of [whole, part]) {
        const cell = document.createElement("td");
        cell.textContent = hit ? "✓ 命中" : "未命中";
        cell.className = hit ? "pass" : "miss";
        row.append(cell);
      }
      $("rows").append(row);
    }
    $("counts").textContent = "整串 " + full + " · 子串 " + found;
    $("sheet").hidden = false;
    $("sheet").scrollTop = 0;
    const diff = found === full ? "两种结果一致。" : (found - full) + " 行仅在子串搜索中命中。";
    message("已检查 " + pairs.length + " 行，" + diff);
  }

  function run() {
    reset();
    const rule = pattern.value, text = names.value;
    if (rule.length > 512 || text.length > 16384) {
      message("请将规则缩短到 512 个 UTF-16 码元以内，测试文本不超过 16,384 个。", true);
      return;
    }
    const inputs = text.split("\n");
    if (inputs.length > 64) {
      message("一次最多比较 64 行，空行也计入行数。", true);
      return;
    }
    let worker;
    try {
      worker = new Worker("./iregexp-worker.mjs", { type: "module" });
    } catch {
      message("无法启动独立引擎。" + (offlineHelp || "请从网页服务打开本页。"), true);
      return;
    }
    const job = { worker, ready: false };
    active = job;
    execute.textContent = "停止运行";
    document.querySelector(".feedback").setAttribute("aria-busy", "true");
    message("正在加载正则子包…");
    function fail(text) {
      if (active !== job) return;
      stop();
      message(text, true);
    }
    job.timer = setTimeout(() => fail("加载超时。" + (offlineHelp || "请检查连接后重试。")), 20000);
    worker.onerror = worker.onmessageerror = () => fail("引擎加载或执行失败。" + (offlineHelp || "请重试。"));
    worker.onmessage = ({ data }) => {
      if (active !== job) return;
      if (data?.kind === "ready" && !job.ready) {
        job.ready = true;
        clearTimeout(job.timer);
        job.timer = setTimeout(() => fail("超过 3 秒，已停止。请缩短规则或文本。"), 3000);
        message("正在校验…");
        worker.postMessage({ pattern: rule, text });
      } else if (job.ready && data?.kind === "result" && typeof data.result?.ok === "boolean") {
        stop();
        display(data.result, inputs);
      } else {
        fail("运行未完成，请检查输入并重试。");
      }
    };
  }

  for (const field of [pattern, names]) {
    field.addEventListener("input", () => {
      reset();
      message("内容已更改，请重新运行。");
    });
    field.addEventListener("keydown", e => {
      if (e.key === "Enter" && !e.isComposing && (field === pattern || e.ctrlKey || e.metaKey)) {
        e.preventDefault();
        run();
      }
    });
  }
  for (const button of buttons) button.addEventListener("click", () => {
    pattern.value = presets[button.dataset.key][0];
    run();
  });
  execute.addEventListener("click", () => {
    if (active) {
      stop();
      message("已停止。可修改后重新运行。");
    } else {
      run();
    }
  });
  $("restore").addEventListener("click", () => {
    names.value = initial;
    pattern.value = presets.letters[0];
    run();
  });
  $("where").addEventListener("click", () => {
    if (position) {
      pattern.focus();
      pattern.setSelectionRange(...position);
    }
  });
  $("copy").addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText($("code").textContent);
      $("copy").textContent = "已复制函数";
    } catch {
      document.getSelection().selectAllChildren($("code"));
      $("copy").textContent = "已选中，请手动复制";
    }
  });
  run();
}

if (typeof window !== "undefined") startRegexDemo(window);
