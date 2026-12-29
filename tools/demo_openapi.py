#!/usr/bin/env python3
"""在固定版本的 Kubernetes 公开接口说明中找出所有 PATCH /scale 操作。"""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.request import urlopen

from bench_inputs import INPUTS
from bench_support import verified
from query_cli_smoke import ROOT, Suite, check

SOURCE, DIGEST, _ = INPUTS["openapi"]
URL = "https://raw.githubusercontent.com/" + SOURCE
QUERY = '$.paths.*[?match(@.operationId, "patch.*Scale")].operationId'
TARGETS = ("js", "wasm", "native")


def read_spec(path):
    # No cluster access. Verify the complete file before interpreting any data.
    if path:
        with path.open("rb") as f:
            data = f.read(5_000_001)
    else:
        with urlopen(URL, timeout=45) as f:
            data = f.read(5_000_001)
    return verified(data, DIGEST, "Kubernetes swagger.json")


def reference(document):
    """Independent of name matching. Use the HTTP method and path suffix."""
    paths = document["paths"]
    expected = {}
    operations = 0
    for route, item in paths.items():
        for method, op in item.items():
            if not isinstance(op, dict) or "operationId" not in op:
                continue
            operations += 1
            if method == "patch" and route.endswith("/scale"):
                # All routes in this pinned file are simple slash-delimited names.
                check(not any(c in route for c in ("'", "\\", "\n", "\r")), "Unexpected route spelling")
                key = f"$['paths']['{route}']['patch']['operationId']"
                expected[key] = op["operationId"]
    return len(paths), operations, expected


def nodes(suite, path, query):
    rc, out, err = suite.invoke(["--query", query, "--mode", "nodes", "--file", str(path)])
    check(rc == 0 and not err, f"{suite.target}: exit {rc}, stderr {err[:300]!r}, stdout {out[:200]!r}")
    rows = json.loads(out)
    check(isinstance(rows, list) and all(isinstance(r, dict) and set(r) == {"path", "value"}
          and isinstance(r["path"], str) and isinstance(r["value"], str) for r in rows),
          f"{suite.target}: expected a list of located string nodes")
    return rows


def verify(suite, path, expected):
    suite.build()
    found = nodes(suite, path, QUERY)
    check(len(found) == len(expected) and {n["path"]: n["value"] for n in found} == expected,
          f"{suite.target}: the query and independent method/path scan disagree")
    for node in found:
        again = nodes(suite, path, node["path"])
        check(again == [node], f"{suite.target}: failed to reselect {node['path']}")
    return sorted(found, key=lambda n: n["path"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    src = parser.add_mutually_exclusive_group(required=True)
    src.add_argument("--download", action="store_true", help="从 GitHub 下载一次固定版本的公开说明文件")
    src.add_argument("--spec", type=Path, help="使用本地同版本 swagger.json，离线运行")
    parser.add_argument("--target", choices=(*TARGETS, "all"), default="js",
                        help="支持文件输入的 CLI 后端，默认 js")
    args = parser.parse_args()
    original = read_spec(args.spec)
    paths, operations, expected = reference(json.loads(original))
    check((paths, operations, len(expected)) == (534, 1062, 4), "公开文件的路径数、操作数或目标数异常")
    print(f"Kubernetes {SOURCE.split('/')[2][:7]} · {len(original):,} 字节 · {paths} 条路径 · {operations:,} 个操作")
    print(f"SHA-256 {DIGEST}\n{QUERY}")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        path = work / "swagger.json"
        path.write_bytes(original)
        for target in TARGETS if args.target == "all" else (args.target,):
            suite = Suite(target, ROOT, "moon", "moonrun", "node", work)
            found = verify(suite, path, expected)
            print(f"\n{target} · 找到 {len(found)} 个 PATCH /scale · {len(found)} 条路径回查一致")
            for node in found:
                print(f"  {node['value']}\n  {node['path']}")
    print("\n通过 · 完整文件的查询结果与按 HTTP 方法和路由独立筛选的结果一致，规范化路径均可回查")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.SubprocessError, ValueError, RuntimeError) as exc:
        sys.exit(f"OpenAPI 演示失败 · {exc}")
