#!/usr/bin/env python3
"""Run the catalog, JSON Lines and TLS examples through the real MoonBit CLI."""
from pathlib import Path
import argparse
import os
import subprocess
import sys
import tempfile

from json_value_equal import json_value_equal, read_json
from query_cli_smoke import ROOT, TARGETS, check, q
from query_jsonl_smoke import BatchSuite, parse_lines, rows

PRODUCTS = "$.products[?@.price < 100 && @.stock > 0].name"
PAYMENTS = '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]'
ENDPOINTS = "$..endpoints[?@.tls == false]"


def cases(repo):
    examples = repo / "examples"
    catalog = examples / "catalog.json"
    traces = examples / "payment-traces.jsonl"
    settings = examples / "environments.json"
    products = [{"path": f"$['products'][{i}]['name']", "value": "素描本"} for i in (0, 3)]
    payments = rows(
        [{"level": "ERROR", "service": "pay-db", "code": "timeout"}],
        [],
        [{"level": "ERROR", "service": "pay-api", "code": "rejected"},
         {"level": "ERROR", "service": "pay-queue", "code": "full"}],
    )
    endpoints = [
        {"path": "$['prod']['services'][1]['endpoints'][0]",
         "value": {"url": "http://old.example", "tls": False}},
        {"path": "$['test']['edge']['endpoints'][3]",
         "value": {"url": "http://test.example", "tls": False}},
    ]
    return [
        ("catalog", catalog, PRODUCTS, "values", ["素描本", "素描本"]),
        ("locations", catalog, PRODUCTS, "nodes", products),
        ("payments", traces, PAYMENTS, "values", payments),
        ("endpoints", settings, ENDPOINTS, "nodes", endpoints),
    ]


def cli_args(repo, path, expr, mode, source):
    args = ["--query", expr, "--mode", mode, source]
    data = None
    if source == "--file":
        args.append(str(path.relative_to(repo)))
    elif source == "--stdin":
        data = path.read_bytes()
    else:
        args.append(path.read_text(encoding="utf-8"))
    if path.suffix == ".jsonl":
        args.insert(0, "--jsonl")
    return args, data


def matches(records):
    return [hit for row in records for hit in row["result"]]


def exercise(suite):
    suite.build()
    for source in (["--json"] if suite.target == "wasm-gc" else ["--json", "--file", "--stdin"]):
        for label, path, expr, mode, expected in cases(suite.repo):
            args, data = cli_args(suite.repo, path, expr, mode, source)
            if label == "payments":
                suite.verify(label + source, args, expected, data=data)
                args, data = cli_args(suite.repo, path, expr, "matches", source)
                suite.verify("matches" + source, args, matches(expected), data=data)
            else:
                suite.success(label + source, args, expected, data=data)

    nested = '{"categories":[{"products":[{"price":1,"stock":1,"name":"笔"}]}]}'
    for label, expr, expected in [
        ("root-only", PRODUCTS, []), ("nested", "$..products[?@.price < 100 && @.stock > 0].name", ["笔"])
    ]:
        suite.success(label, ["--query", expr, "--json", nested, "--mode", "values"], expected)


def demo(suite):
    source = "--json" if suite.target == "wasm-gc" else "--file"
    print(f"moon_jsonpath  /  {suite.target} release  /  cmd/query {source}", flush=True)
    suite.build()
    titles = {
        "locations": "01  同名商品在哪两处？",
        "payments": "02  哪些请求出现了支付错误？",
        "endpoints": "03  哪些配置显式关闭了 TLS？",
    }
    checked = []
    for label, path, expr, mode, expected in cases(suite.repo):
        if label == "catalog":  # The nodes view also includes the names.
            continue
        args, data = cli_args(suite.repo, path, expr, mode, source)
        rc, out, err = suite.invoke(args, data)
        check(rc == 0 and not err, f"{label}: exit {rc}, stderr {err[:400]!r}, stdout {out[:200]!r}")
        actual = parse_lines(out) if label == "payments" else read_json(out)
        check(json_value_equal(actual, expected), f"{label}: unexpected CLI output {out[:600]!r}")
        print(f"\n{titles[label]}    {path.name} · {mode}\n    {expr}")
        if label == "payments":
            for record in actual:
                print(f"    L{record['line']}  {q(record['result'])}")
            args, data = cli_args(suite.repo, path, expr, "matches", source)
            rc, out, err = suite.invoke(args, data)
            check(rc == 0 and not err, f"matches: exit {rc}, stderr {err[:400]!r}")
            check(json_value_equal(parse_lines(out), matches(expected)), f"unexpected matches {out[:600]!r}")
            print("    改用 --mode matches，每个命中的 span 单独输出一行")
            for line in out.split("\n")[:-1]:
                print("    " + line)
        else:
            for node in actual:
                print(f"    {node['path']}  →  {q(node['value'])}")
        checked.append(label)
    check(checked == list(titles), f"missing or repeated demo scenarios: {checked}")
    print("\n独立 I-Regexp  /  examples/iregexp  /  pay-\\p{L}+")
    cmd = [suite.moon, "run", "--quiet", "--target", suite.target, "--frozen", "--deny-warn", "examples/iregexp"]
    run = subprocess.run(cmd, cwd=suite.repo, capture_output=True, text=True, encoding="utf-8", timeout=180)
    check(run.returncode == 0 and not run.stderr,
          f"I-Regexp: exit {run.returncode}, stderr {run.stderr[:500]!r}")
    check(run.stdout.splitlines() == [
        "pay-api  full_match=true  search=true",
        "pay-支付  full_match=true  search=true",
        "repay-api  full_match=false  search=true",
        "pay-42  full_match=false  search=false",
    ], f"unexpected I-Regexp output: {run.stdout[:500]!r}")
    print(run.stdout, end="")
    print("\n3/3  真实 CLI 输出与独立正则示例均已核对。详见 docs/worked-examples.md")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, default=ROOT)
    parser.add_argument("--target", choices=TARGETS)
    parser.add_argument("--demo", action="store_true", help="show three verified examples (default target: js)")
    args = parser.parse_args()
    counts = {}
    if args.demo and not args.target:
        args.target = "js"
    targets = [args.target] if args.target else TARGETS
    with tempfile.TemporaryDirectory(prefix="jsonpath-examples-") as tmp:
        for target in targets:
            suite = BatchSuite(target, args.library.resolve(), os.getenv("MOON_BIN", "moon"),
                               os.getenv("MOONRUN_BIN", "moonrun"), os.getenv("NODE_BIN", "node"),
                               Path(tmp))
            if args.demo:
                demo(suite)
                return
            exercise(suite)
            required = 7 if target == "wasm-gc" else 17
            check(suite.passed == required, f"{target}: expected {required} example checks, got {suite.passed}")
            counts[target] = suite.passed
    print(q({"examples_passed": sum(counts.values()), "targets": counts, "status": "PASS"}))


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as exc:
        sys.exit(f"Example failed: {exc}")
