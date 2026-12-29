#!/usr/bin/env python3
"""Render the README comparison from the same verified records as the text report."""
from html import escape
from math import ceil

from report_scenarios import ROOT, once_study

DEST = ROOT / "docs" / "payment-comparison.svg"
TARGETS = (("js", "JS"), ("wasm", "Wasm"), ("wasm-gc", "Wasm-GC"), ("native", "Native"))
MODES = (("direct", "直接查询"), ("first", "逐份编译再查"), ("prepared", "预编译后复用"))


def chart():
    primary, _, first, _ = once_study()
    cells = {(r["target"], r["case"]): r for r in primary[1] + first[1] if r["case"].endswith("-payments")}
    wins = sum(n for r in cells.values() for _, n in r["ratios"])
    scale = ceil(max(x for r in cells.values() for x, _ in r["ratios"]))
    flags = sum(r["flag"] for r in cells.values())
    width = 210
    out = [
        '<svg xmlns="http://www.w3.org/2000/svg" width="960" height="384" viewBox="0 0 960 384" role="img" aria-labelledby="title desc">',
        '<title id="title">支付日志的四端查询耗时对照</title>',
        f'<desc id="desc">MoonJSON 0.8.0 耗时除以本库耗时。每轮十组，显示两轮中位比。本库在 {wins}/240 组更快。</desc>',
        '<rect width="960" height="384" rx="20" fill="#102c38"/>',
        '<g font-family="system-ui,Segoe UI,Microsoft YaHei,PingFang SC,sans-serif" fill="#f0fbfa">',
    ]

    def text(x, y, content, size=16, weight=500, color="#f0fbfa", end=False):
        anchor = ' text-anchor="end"' if end else ""
        out.append(f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{color}"{anchor}>'
                   f'{escape(content)}</text>')

    text(28, 42, "支付日志 · 四端实测", 26, 700)
    text(28, 70, "MoonJSON 0.8.0 耗时 ÷ 本库 Git 版耗时，越大越快", 16, 400, "#c1d7de")
    text(930, 43, f"{wins} / 240", 30, 750, "#80edca", True)
    text(930, 69, "本库用时更短的组数", 15, 400, "#c1d7de", True)
    out.append('<path stroke="#365464" d="M28 88H932 M28 330H932"/>')
    text(28, 116, "目标", 16, 600, "#c1d7de")
    for i, (_, label) in enumerate(MODES):
        text(168 + 272 * i, 116, label, 16, 650)
    for j, (key, target) in enumerate(TARGETS):
        y = 145 + j * 47
        text(28, y + 8, target, 17, 600)
        for i, (mode, _) in enumerate(MODES):
            x = 168 + 272 * i
            row = cells[key, mode + "-payments"]
            for k, ((ratio, _), color) in enumerate(zip(row["ratios"], ("#80edca", "#9dceff"), strict=True)):
                text(x + k * 96, y, f"{ratio:.3f}×", 17, 600, color)
                by = y + 7 + k * 6
                out.append(f'<rect x="{x}" y="{by}" width="{width}" height="4" rx="2" fill="#294958"/>')
                out.append(f'<rect x="{x}" y="{by}" width="{ratio * width / scale:.2f}" height="4" rx="2" fill="{color}"/>')
            if row["flag"]:
                text(x + width, y, "†", 17, 600, "#ffcb87", True)
    text(28, 361, "第一轮", 15, 600, "#80edca")
    text(97, 361, "第二轮", 15, 600, "#9dceff")
    text(173, 361, f"每轮 10 组中位比 · 满格 {scale}× · 只查值，排除文件与 JSON 解析", 15, 400, "#c1d7de")
    text(930, 361, f"† {flags} 项同版对照波动", 15, 500, "#ffcb87", True)
    return "\n".join([*out, "</g>", "</svg>", ""])


if __name__ == "__main__":
    DEST.write_bytes(chart().encode("utf-8"))
    print(DEST.relative_to(ROOT))
