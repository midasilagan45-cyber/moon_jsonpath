#!/usr/bin/env python3
"""实跑三种等价筛选，核对输出并计数。代码行数不能推算开发工时。"""
import argparse
from difflib import SequenceMatcher
import json
from pathlib import Path
import re
import subprocess
import sys

from bench_support import LOCK, OWN, PEER, ROOT, archives, build, dependency, fresh, install
from check_examples import PAYMENTS
from json_value_equal import json_value_equal, read_json
from query_cli_smoke import Suite, TARGETS, check

ARMS = ("std", "own", "peer")
RULES = ("match", "search")
GUIDE = ROOT / "docs/developer-workflow.md"


def documents():
    path = ROOT / "examples/payment-traces.jsonl"
    sample = [read_json(line) for line in path.read_bytes().splitlines()]
    check(len(sample) == 3, "需要原始三行支付日志")
    extra = [{}, {"spans": None}, {"spans": []},
             {"spans": [None, False, 0, [], {}, {"service": "pay-x"}, {"level": "ERROR"}]}]
    for name in [None, True, 12, [], {}, "pay-", "pay-支付", "pay-😀", "PAY-X",
                 "pay-a\nx", "pay-a\r", "前缀pay-x", "pay-\u2028api", "pay-api"]:
        hit = {"level": "ERROR", "service": name, "payload": [False, 1, None]}
        extra.append({"spans": [hit, dict(hit, level="WARN"), hit]})
    return sample + extra


def expected(doc, rule):
    test = re.compile(r"pay-[^\r\n]*")
    accept = test.fullmatch if rule == "match" else test.search
    return [row for row in (doc.get("spans") or [])
            if isinstance(row, dict) and row.get("level") == "ERROR"
            and isinstance(row.get("service"), str) and accept(row["service"])]


def functions():
    blocks = re.findall(r"^```moonbit\n(.*?)^```$", GUIDE.read_text(encoding="utf-8"), re.M | re.S)
    check(len(blocks) == 3, "指南应包含三个函数")
    for arm, original in zip(ARMS, blocks):
        if arm == "std":
            old = 'name.has_prefix("pay-") &&\n    !name.contains_any(chars="\\r\\n")'
            new = 'name.contains("pay-")'
        else:
            old, new = "match(@.service", "search(@.service"
        check(original.count(old) == 1 and original.count("fn pick(") == 1, f"{arm} 示例结构发生变化")
        for i, code in enumerate((original, original.replace(old, new))):
            name = f"{arm}_{i}"
            yield name, code.replace("fn pick(", "fn " + name + "(")


def program(docs):
    # Each document is a MoonBit raw line with only ASCII JSON source.
    lines = "\n".join("  run(\n    #|" + json.dumps(d, ensure_ascii=True) + "\n  )" for d in docs)
    calls = []
    for arm in ARMS:
        for i in range(2):
            expr = ("" if arm == "std" else "try! ") + f"{arm}_{i}(doc)"
            calls.append("Json::array(" + expr + ")")
    return """///|
fn run(line : String) -> Unit {
  let doc = try! @json.parse(line)
  println(Json::array([""" + ", ".join(calls) + """]).stringify())
}

///|
fn main {
""" + lines + "\n}\n"


def source_lines(path):
    text = path.read_text(encoding="utf-8")
    return [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith("//")]


def metric(before, after):
    common = sum(block.size for block in SequenceMatcher(None, before, after, autojunk=False).get_matching_blocks())
    return {"lines": [len(before), len(after)], "removed": len(before) - common,
            "added": len(after) - common,
            "chars": [sum(map(len, source)) for source in (before, after)]}


def setup(project, packages, docs):
    project.mkdir()
    install(project, packages)
    (project / "moon.mod").write_text(
        'name = "compare/workflow"\nversion = "0.0.1"\n'
        f'import {{ "{dependency(OWN)}", "{dependency(PEER)}", }}\n', encoding="utf-8")
    (project / "moon.pkg").write_text(
        'import {\n  "moonbitlang/core/json",\n'
        f'  "{OWN}" @jp,\n  "{PEER}/path" @peer,\n}}\n'
        'pkgtype(kind: "executable")\n', encoding="utf-8")
    (project / "main.mbt").write_text(program(docs), encoding="utf-8")
    for name, code in functions():
        (project / f"{name}.mbt").write_text("///|\n" + code, encoding="utf-8")
    subprocess.run(["moon", "fmt"], cwd=project, check=True, timeout=90)
    metrics = {}
    for arm in ARMS:
        pair = []
        for i in range(2):
            name = f"{arm}_{i}"
            pair.append([line.replace("fn " + name + "(", "fn pick(")
                         for line in source_lines(project / f"{name}.mbt")])
        metrics[arm] = metric(*pair)
    return metrics


def verify_rows(output, oracle):
    rows = [read_json(line) for line in output.splitlines()]
    check(len(rows) == len(oracle), "输出行数不符")
    for line, (row, want) in enumerate(zip(rows, oracle), 1):
        check(isinstance(row, list) and len(row) == 6, f"第 {line} 行需要六组结果")
        for i, values in enumerate(row):
            check(json_value_equal(values, want[i % 2]),
                  f"第 {line} 行 {ARMS[i // 2]} {RULES[i % 2]} 的返回值不符")


def verify_cli(target, out, docs, oracle):
    suite = Suite(target, ROOT, "moon", "moonrun", "node", out)
    suite.build()
    data = "\n".join(json.dumps(d, ensure_ascii=True) for d in docs) + "\n"
    path = out / "requests.jsonl"
    path.write_text(data, encoding="utf-8")
    source = ["--json", data] if target == "wasm-gc" else ["--file", str(path)]
    for i, rule in enumerate(RULES):
        query = PAYMENTS.replace("match(", rule + "(")
        rc, output, err = suite.invoke(["--jsonl", "--query", query, "--mode", "matches", *source])
        check(rc == 0 and not err, f"{target} CLI {rule} · {rc} {err[:200]}")
        got = [read_json(line) for line in output.encode("utf-8").splitlines()]
        check(json_value_equal(got, [hit for row in oracle for hit in row[i]]),
              f"{target} CLI {rule} 逐条命中与独立对照不符")
        (out / f"{target}-{rule}.jsonl").write_text(output, encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="仓库外尚不存在的目录")
    parser.add_argument("--offline", action="store_true", help="只使用已缓存的固定发行包")
    parser.add_argument("--target", choices=(*TARGETS, "all"), default="js")
    args = parser.parse_args()
    out = fresh(args.out)
    docs = documents()
    oracle = [[expected(d, rule) for rule in RULES] for d in docs]
    project = out / "workflow"
    measures = setup(project, archives(out, args.offline, include_own=True), docs)
    targets = TARGETS if args.target == "all" else [args.target]
    for target in targets:
        proc = subprocess.run(build(project, target, "workflow"), cwd=project, capture_output=True,
                              timeout=120, check=True)
        check(not proc.stderr, f"{target} 运行诊断 · {proc.stderr[:250]!r}")
        verify_rows(proc.stdout, oracle)
        (out / f"{target}.jsonl").write_bytes(proc.stdout)
        verify_cli(target, out, docs, oracle)
        print(f"{target} · {len(docs)} 份输入 × 3 种写法 × 2 条规则 · 全部一致 · Git CLI 2/2")
    summary = {"checks": len(docs) * len(ARMS) * len(RULES) * len(targets),
               "cli_runs": len(RULES) * len(targets),
               "hits": {rule: [len(pair[i]) for pair in oracle] for i, rule in enumerate(RULES)},
               "packages": [dependency(OWN), dependency(PEER)], "targets": list(targets),
               "documents": len(docs), "metrics": measures,
               "sdk": subprocess.check_output(["moon", "version"], text=True).strip()}
    (out / "report.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    for arm, m in measures.items():
        print(f"{arm} · 行数 {m['lines']} · 删除 {m['removed']} 行 · 新增 {m['added']} 行 · 字符 {m['chars']}")


if __name__ == "__main__":
    # Only this standalone comparison tracks the 0.4.0 examples. Older
    # benchmark replays retain the original 0.3.3 lock.
    LOCK[OWN] = ("0.4.0", "be3bead56c024c93f063c135a2ae5fd5aeac9124ae82da6eacc6231f0a704776")
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"复核失败 · {error}")
