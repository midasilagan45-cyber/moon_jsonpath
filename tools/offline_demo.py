#!/usr/bin/env python3
"""Build the static site and two file:// demos from the same MoonBit JS modules."""

import argparse
import base64
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import zipfile


ARCHIVE = "moon-jsonpath-offline.zip"
NOTICES = (
    "LICENSE", "NOTICE", "third_party/moonbit-core/LICENSE", "third_party/moonbit-core/NOTICE",
    "third_party/jsonpath-cts/LICENSE", "third_party/jsonpath-cts/NOTICE", "third_party/unicode/LICENSE.txt",
)
INSTRUCTIONS = """moon_jsonpath · 浏览器离线演示

请先完整解压，再用支持 Web Worker 的现代浏览器打开 index.html 或 iregexp.html。
无需安装 MoonBit、Node.js 或本地服务器。两页都在浏览器中运行，切换页面不会保留编辑内容。
请用示例或合成数据。点击指向 GitHub 的源码、数字出处和文档链接需要联网。

1. 打开 index.html。三笔模拟请求命中 1、0、2 条。点击“回查第 2 行原文”查看 repay-api。
   返回上次查询，点击“search 子串”，三行命中数变成 1、1、2。
2. 选择“商品筛选”。两个素描本的名字相同，规范化路径能区分原始位置。
3. 打开 iregexp.html。pay-支付 整串匹配，repay-api 只有子串匹配。
   也可改动规则和文本，检查自己的服务名。

发布与源码 https://github.com/midasilagan45-cyber/moon_jsonpath
许可与第三方声明见本目录 LICENSE、NOTICE 和 third_party。
"""


def replace_one(text, before, after):
    if text.count(before) != 1:
        raise ValueError(f"Expected one occurrence of {before!r}")
    return text.replace(before, after)


def digest(source):
    return base64.b64encode(sha256(source.encode("utf-8")).digest()).decode("ascii")


def classic_engine(engine, name):
    # A file: origin cannot reliably launch module Workers. Convert only
    # the export list, retaining the function bodies emitted by moonc.
    matches = list(re.finditer(r"^export\s*\{([^{}]+)\}\s*;?\s*$", engine, re.M))
    if len(matches) != 1:
        raise ValueError("Expected one MoonBit ES export list")
    aliases = re.findall(r"(?:^|,)\s*([\w$]+)\s+as\s+" + name + r"\s*(?=,|$)", matches[0].group(1))
    if len(aliases) != 1:
        raise ValueError(f"Missing or ambiguous export {name}")
    return replace_one(engine, matches[0].group(0), f"const {name} = {aliases[0]};")


def source(root, name):
    return (root / name).read_text(encoding="utf-8")


def execution_module(root, regex):
    # There are two small, fixed import graphs. No eval, remote code, bundler
    # dependency or change to the online worker lifecycle.
    prefix = "iregexp-" if regex else ""
    engine = source(root, prefix + "engine.mjs")
    worker = source(root, prefix + "worker.mjs")
    if regex:
        body = replace_one(worker, 'import { run_iregexp } from "./iregexp-engine.mjs";', "")
        engine = classic_engine(engine, "run_iregexp")
    else:
        evaluator = replace_one(source(root, "evaluate.mjs"),
                                'import { run_jsonpath_text } from "./engine.mjs";', "")
        body = replace_one(worker, 'import { evaluate } from "./evaluate.mjs";', evaluator)
        engine = classic_engine(engine, "run_jsonpath_text")
    if not regex:
        body = replace_one(body, "export function evaluate(", "function evaluate(")
    if re.search(r"^\s*export\b", engine + "\n" + body, re.M):
        raise ValueError("Unexpected remaining export")
    return "\n".join(['"use strict";', engine, body])


def render(root, regex, *, offline):
    """Share UI assets, policy hashes and Worker code across both deliveries."""
    page = source(root, "iregexp.html" if regex else "index.html")
    entry = "iregexp.mjs" if regex else "app.mjs"
    script = source(root, entry)
    css = source(root, "style.css")
    if regex:
        page = replace_one(page, '<link rel="stylesheet" href="iregexp.css">', "")
        css += "\n" + source(root, "iregexp.css")
    else:
        script = replace_one(script, 'import { samples, comparisons } from "./samples.mjs";',
                             source(root, "samples.mjs"))
        script = replace_one(script, 'import { makeRecipe, recipeProject } from "./recipes.mjs";',
                             source(root, "recipes.mjs"))
    worker = execution_module(root, regex)
    if any(re.search(r"^\s*import\b", part, re.M) for part in (script, worker)):
        raise ValueError("Unexpected import in bundled page")
    filename = "iregexp-worker.mjs" if regex else "worker.mjs"
    worker_source = "'self'"
    if offline:
        script = replace_one(script, f'new Worker("./{filename}", {{ type: "module" }})', 'new Worker(localWorker)')
        # A page owns one Blob URL. Each query still receives a new Worker.
        encoded = json.dumps(worker, ensure_ascii=False)
        script = ('const localWorker = URL.createObjectURL(new Blob([' + encoded
                  + '], {type: "text/javascript"}));\n' + script)
        worker_source = "blob:"
    if re.search(r"</script\b|<!--", script, re.I) or re.search(r"</style\b", css, re.I):
        raise ValueError("Unsafe inline resource delimiter")
    policy = (f"default-src 'none'; script-src 'sha256-{digest(script)}'; "
              f"style-src 'sha256-{digest(css)}'; worker-src {worker_source}; connect-src 'none'; "
              "base-uri 'none'; form-action 'none'; object-src 'none'")
    meta = re.findall(r'<meta http-equiv="Content-Security-Policy" content="[^"]+">', page)
    if len(meta) != 1:
        raise ValueError("Expected the online page content policy")
    page = replace_one(page, meta[0], f'<meta http-equiv="Content-Security-Policy" content="{policy}">')
    page = replace_one(page, '<link rel="stylesheet" href="style.css">', f"<style>{css}</style>")
    if offline:
        page = page.replace('href="./"', 'href="index.html"').replace('href="./#', 'href="index.html#')
        page = replace_one(page, "<title>", "<title>离线 · ")
        page = replace_one(page, "本地计算，输入不上传", "离线计算，输入不上传")
    else:
        # Only the staged site can serve the download.
        link = f'<a href="{ARCHIVE}" download>下载离线包 ↓</a>'
        page = replace_one(page, "</footer>", f"  {link}\n    </footer>")
    page = replace_one(page, f'<script type="module" src="{entry}"></script>',
                       f'<script type="module">{script}</script>')
    return page, filename, worker


def offline_page(root, regex):
    return render(root, regex, offline=True)[0]


def stage_pages(web, dest):
    # One response for the UI, one for its dedicated same-origin Worker.
    for regex in (False, True):
        page, filename, worker = render(web, regex, offline=False)
        name = "iregexp.html" if regex else "index.html"
        for file, text in ((name, page), (filename, worker)):
            with (dest / file).open("x", encoding="utf-8", newline="\n") as f:
                f.write(text)


def package(root, target, *, web=None):
    members = {name: (root / name).read_bytes() for name in NOTICES}
    if not all(data.strip() for data in members.values()):
        raise ValueError("Empty license or notice")
    members["README.txt"] = INSTRUCTIONS.encode("utf-8-sig")
    for name in ("index.html", "iregexp.html"):
        members[name] = offline_page(web or root, name == "iregexp.html").encode("utf-8")
    with zipfile.ZipFile(target, "x") as z:
        for name, content in sorted(members.items()):
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            z.writestr(info, content, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(target) as z:
        if sorted(z.namelist()) != sorted(members) or any(z.read(k) != v for k, v in members.items()):
            raise ValueError("Different offline files after compression")
    print(f"{target.name} · {len(members)} files · {target.stat().st_size} bytes")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("staged", type=Path, help="New site directory with all license notices")
    args = cli.parse_args()
    target = args.staged / ARCHIVE
    web = Path(__file__).resolve().parents[1] / "web"
    package(args.staged, target, web=web)
    stage_pages(web, args.staged)
    with zipfile.ZipFile(target) as z:
        pages = [z.read(s).decode("utf-8") for s in ("index.html", "iregexp.html")]
    subprocess.run(["node", str(Path(__file__).with_name("test_offline_workers.mjs")), str(args.staged)],
                   input=json.dumps(pages, ensure_ascii=False).encode("utf-8"), check=True, timeout=60)
