#!/usr/bin/env python3
"""Run the documented catalog, trace and endpoint examples through the real CLI."""
from pathlib import Path
import argparse
import os
import tempfile

from query_cli_smoke import ROOT, TARGETS, q
from query_jsonl_smoke import BatchSuite, rows

PRODUCTS = "$.products[?@.price < 100 && @.stock > 0].name"
PAYMENTS = '$.spans[?@.level == "ERROR" && match(@.service, "pay-.*")]'
ENDPOINTS = "$..endpoints[?@.tls == false]"


def exercise(suite):
    suite.build()
    examples = suite.repo / "examples"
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
    for source in (["--json"] if suite.target == "wasm-gc" else ["--json", "--file", "--stdin"]):
        for label, path, expr, mode, expected in [
            ("catalog", catalog, PRODUCTS, "values", ["素描本", "素描本"]),
            ("locations", catalog, PRODUCTS, "nodes", products),
            ("payments", traces, PAYMENTS, "values", payments),
            ("endpoints", settings, ENDPOINTS, "nodes", endpoints),
        ]:
            args = ["--query", expr, "--mode", mode, source]
            data = None
            if source == "--file":
                args.append(str(path.relative_to(suite.repo)))
            elif source == "--stdin":
                data = path.read_bytes()
            else:
                args.append(path.read_text(encoding="utf-8"))
            if label == "payments":
                suite.verify(label + source, ["--jsonl", *args], expected, data=data)
            else:
                suite.success(label + source, args, expected, data=data)

    nested = '{"categories":[{"products":[{"price":1,"stock":1,"name":"笔"}]}]}'
    for label, expr, expected in [
        ("root-only", PRODUCTS, []), ("nested", "$..products[?@.price < 100 && @.stock > 0].name", ["笔"])
    ]:
        suite.success(label, ["--query", expr, "--json", nested, "--mode", "values"], expected)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, default=ROOT)
    parser.add_argument("--target", choices=TARGETS)
    args = parser.parse_args()
    counts = {}
    with tempfile.TemporaryDirectory(prefix="jsonpath-examples-") as tmp:
        for target in ([args.target] if args.target else TARGETS):
            suite = BatchSuite(target, args.library.resolve(), os.getenv("MOON_BIN", "moon"),
                               os.getenv("MOONRUN_BIN", "moonrun"), os.getenv("NODE_BIN", "node"),
                               Path(tmp))
            exercise(suite)
            counts[target] = suite.passed
    print(q({"examples_passed": sum(counts.values()), "targets": counts, "status": "PASS"}))


if __name__ == "__main__":
    main()
