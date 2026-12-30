#!/usr/bin/env python3
"""Check JS slice retention in compiled regexes and the dynamic JSONPath registry."""
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from bench_support import OWN, ROOT, artifact, dependency

TOOLS = ROOT / "tools"
DOCUMENT_BYTES = 24 * 2 * 1024 * 1024


def build(directory):
    members = json.dumps([str(ROOT), "."], ensure_ascii=False)
    (directory / "moon.work").write_text(f"members = {members}\n", encoding="utf-8")
    (directory / "moon.mod").write_text(
        'name = "audit/retain"\nversion = "0.0.1"\n'
        f'import {{ "{dependency(OWN)}", }}\n', encoding="utf-8")
    (directory / "moon.pkg").write_text(
        f'import {{ "{OWN}/iregexp" @re, "{OWN}" @jp, }}\n'
        'supported_targets = "js"\n'
        'options(link: { "js": { "format": "esm" } })\n'
        'pkgtype(kind: "foreign_library")\n', encoding="utf-8")
    (directory / "main.mbt").write_bytes((TOOLS / "iregexp_heap.mbt.txt").read_bytes())
    subprocess.run(["moon", "build", ".", "--frozen", "--deny-warn", "--target", "js",
                    "--release", "-j", "1"], cwd=directory, check=True, timeout=180)
    module = directory / "entry.mjs"
    module.write_bytes(artifact(directory / "_build/js/release/build", "retain.js").read_bytes())
    return module


def measure(module, mode, family):
    raw = subprocess.check_output(
        ["node", "--expose-gc", str(TOOLS / "iregexp_heap.mjs"), str(module), mode, family],
        timeout=90, text=True)
    row = json.loads(raw)
    if (row["mode"] != mode or row["family"] != family or row["documents"] != DOCUMENT_BYTES
            or type(row["growth"]) is not int):
        raise ValueError("Invalid probe response")
    return row["growth"]


def verify(row):
    # Only a coarse leak detector. A runtime that eagerly copies the raw
    # control cannot establish whether our retained plans detach their inputs.
    size = DOCUMENT_BYTES
    if row["raw"] < 0.75 * size or abs(row["copy"]) > 0.10 * size:
        raise ValueError("Heap controls inconclusive. Check Node version and GC behavior.")
    if any(abs(row[mode]) > 0.10 * size for mode in ("regex", "cache")):
        raise ValueError("Compiled regexes or a registry may be retaining document slices")


def main():
    print("Node", subprocess.check_output(["node", "--version"], text=True).strip())
    with TemporaryDirectory(prefix="iregexp-heap-") as tmp:
        module = build(Path(tmp))
        for family in ("prefix", "runs"):
            for run in range(3):
                row = {mode: measure(module, mode, family) for mode in ("raw", "copy", "regex", "cache")}
                print(f"{family} round {run + 1} heap growth after GC (bytes)", row)
                verify(row)


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"JS heap probe: {error}")
