#!/usr/bin/env python3
"""Verify a committed MoonBit JSONPath checkout without changing it or downloading data.

Run the regular four-target matrix by default. Provide both pinned upstream
fixtures for the complete independent corpus. All evidence is kept in a fresh
external directory, even on failure; the original checkout is never built.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time

TARGETS = ("js", "wasm", "wasm-gc", "native")
ROOT = Path(__file__).resolve().parent.parent
COUNT = re.compile(r"Total tests:\s*(\d+), passed:\s*(\d+), failed:\s*(\d+)\.")


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def git(repo: Path, *args: str) -> bytes:
    return subprocess.check_output(["git", "-C", str(repo), *args], stderr=subprocess.STDOUT)


def snapshot(repo: Path, destination: Path, revision: str) -> None:
    archive = git(repo, "archive", "--format=tar", revision)
    destination.mkdir()
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:") as tar:
        for entry in tar.getmembers():
            rel = PurePosixPath(entry.name)
            target = destination.joinpath(*rel.parts).resolve()
            if (rel.is_absolute() or ".." in rel.parts or "\\" in entry.name
                    or target != destination and destination not in target.parents
                    or not (entry.isdir() or entry.isfile())):
                raise ValueError(f"unsafe or unsupported archive entry: {entry.name}")
            if entry.isdir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with tar.extractfile(entry) as source, target.open("xb") as output:
                    shutil.copyfileobj(source, output)
                target.chmod(entry.mode & 0o777)


class Evidence:
    def __init__(self, path: Path, timeout: int, report: dict):
        self.path = path
        self.timeout = timeout
        self.report = report

    def write(self) -> None:
        (self.path / "report.json").write_text(
            json.dumps(self.report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )

    def run(self, label: str, argv: list[str], cwd: Path) -> str:
        log = self.path / f"{label}.log"
        step = {"name": label, "log": log.name, "status": "running"}
        self.report["steps"].append(step)
        self.write()
        start = time.monotonic()
        with log.open("wb") as output:
            output.write(("argv: " + json.dumps(argv, ensure_ascii=False) + "\n").encode())
            output.flush()
            try:
                p = subprocess.run(argv, cwd=cwd, stdout=output, stderr=subprocess.STDOUT,
                                   timeout=self.timeout, check=False)
                step["returncode"] = p.returncode
                step["status"] = "pass" if p.returncode == 0 else "fail"
            except (OSError, subprocess.TimeoutExpired) as exc:
                step["status"] = "fail"
                step["error"] = str(exc)
            finally:
                step["seconds"] = round(time.monotonic() - start, 3)
                self.write()
        if step["status"] != "pass":
            raise RuntimeError(f"{label} failed; see {log}")
        print(f"PASS {label} ({step['seconds']:.2f}s)", flush=True)
        return log.read_text(encoding="utf-8", errors="replace")

    def require(self, label: str, condition: bool) -> None:
        self.report["checks"][label] = bool(condition)
        self.write()
        if not condition:
            raise RuntimeError(f"validation assertion failed: {label}")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--library", type=Path, default=ROOT)
    p.add_argument("--out", type=Path, help="new evidence directory outside checkout (default: temp directory retained)")
    p.add_argument("--cts", type=Path, help="pinned jsonpath-compliance-test-suite cts.json")
    p.add_argument("--unicode", type=Path, help="pinned Unicode 17 DerivedGeneralCategory.txt")
    p.add_argument("--timeout", type=int, default=900, help="seconds per build/test/tool (default: 900)")
    p.add_argument("--moon", default=os.environ.get("MOON_BIN", "moon"))
    p.add_argument("--moonrun", default=os.environ.get("MOONRUN_BIN", "moonrun"))
    p.add_argument("--node", default=os.environ.get("NODE_BIN", "node"))
    a = p.parse_args()
    if bool(a.cts) != bool(a.unicode):
        p.error("provide both --cts and --unicode for full verification, or neither")
    if a.timeout <= 0:
        p.error("--timeout must be positive")
    repo = a.library.resolve()
    out = a.out.resolve() if a.out else Path(tempfile.mkdtemp(prefix="jsonpath-acceptance-"))
    if repo == out or repo in out.parents:
        p.error("--out must be outside the source checkout")
    if a.out:
        out.mkdir(parents=True, exist_ok=False)
    report = {"status": "running", "mode": "full" if a.cts else "regular", "steps": [], "checks": {}, "matrix": {}}
    e = Evidence(out, a.timeout, report)
    e.write()
    print(f"Evidence: {out}", flush=True)
    try:
        rev = git(repo, "rev-parse", "HEAD").decode().strip()
        report["revision"] = rev
        report["source_has_uncommitted_tracked_changes"] = bool(git(repo, "status", "--porcelain", "--untracked-files=no").strip())
        work = out / "checkout"
        snapshot(repo, work, rev)
        # Each external command uses a direct argv, never a shell. The source
        # tree comes exclusively from committed HEAD, not ignored test files.
        moon = shutil.which(a.moon) or str(Path(a.moon).resolve())
        moonrun = shutil.which(a.moonrun) or str(Path(a.moonrun).resolve())
        node = shutil.which(a.node) or str(Path(a.node).resolve())
        e.run("sdk-version", [moon, "version", "--all"], work)
        e.run("format", [moon, "fmt", "--check"], work)
        before = {str(path.relative_to(work)): sha(path) for path in work.rglob("*") if path.is_file() and "_build" not in path.relative_to(work).parts}
        if a.cts:
            cts, ucd = a.cts.resolve(strict=True), a.unicode.resolve(strict=True)
            report["fixture_sha256"] = {"cts": sha(cts), "unicode": sha(ucd)}
            generators = [["make_cts_tests.py", str(cts)]]
            generators += [[path.name] for path in sorted((work / "tools").glob("make_*holdout.py"))]
            generators += [["make_iregexp_unicode_oracle.py", str(ucd)], ["make_unicode_table.py", str(ucd)], ["make_mixed_barrier_oracle.py"]]
            for number, (script, *args) in enumerate(generators):
                e.run(f"generate-{number:02d}-{Path(script).stem}", [sys.executable, str(work / "tools" / script), *args], work)
            e.require("generated_unicode_table_matches_committed", sha(work / "iregexp/unicode_data.mbt") == before["iregexp/unicode_data.mbt"])
        for target in TARGETS:
            params = ["--target", target, "--frozen", "-j", "1"]
            e.run(f"check-{target}", [moon, "check", "--deny-warn", *params], work)
            output = e.run(f"test-{target}", [moon, "test", "--deny-warn", *params], work)
            counts = COUNT.findall(output)
            e.require(f"test-summary-{target}", len(counts) == 1)
            total, passed, failed = map(int, counts[0])
            report["matrix"][target] = {"total": total, "passed": passed, "failed": failed}
            e.require(f"test-counts-{target}", total >= (3429 if a.cts else 193) and passed == total and failed == 0)
        cmd = [sys.executable, str(work / "tools/query_cli_smoke.py"), "--library", str(work), "--moon", moon, "--moonrun", moonrun, "--node", node]
        cli = e.run("query-cli", cmd, work)
        summaries = [json.loads(line) for line in cli.splitlines() if line.startswith('{"total_passed":')]
        e.require("cli-process-matrix", len(summaries) == 1 and summaries[0]["total_passed"] >= 240 and summaries[0]["status"] == "PASS" and tuple(summaries[0]["targets"]) == TARGETS)
        report["cli_processes"] = summaries[0]["total_passed"]
        # Keep the established single-document CLI matrix separately comparable.
        batch_cmd = [sys.executable, str(work / "tools/query_jsonl_smoke.py"), "--library", str(work),
                     "--moon", moon, "--moonrun", moonrun, "--node", node]
        batch = e.run("query-jsonl", batch_cmd, work)
        batch_summary = [json.loads(line) for line in batch.splitlines() if line.startswith('{"jsonl_passed":')]
        e.require("jsonl-process-matrix", len(batch_summary) == 1 and batch_summary[0]["jsonl_passed"] >= 100
                  and batch_summary[0]["status"] == "PASS" and tuple(batch_summary[0]["targets"]) == TARGETS)
        report["jsonl_cli_processes"] = batch_summary[0]["jsonl_passed"]
        # Lexer-specific process cases remain additional to the original 240
        # and JSON Lines 138 cases; expected counts are per target.
        lexer_cmd = [sys.executable, str(work / "tools/query_lexer_span_smoke.py"), "--library", str(work),
                     "--moon", moon, "--moonrun", moonrun, "--node", node]
        lexer_cli = e.run("query-lexer-spans", lexer_cmd, work)
        lexer_summary = [json.loads(line) for line in lexer_cli.splitlines() if line.startswith('{"lexer_cli_passed":')]
        minima = {"js": 13, "wasm": 14, "wasm-gc": 13, "native": 14}
        e.require("lexer-cli-process-matrix", len(lexer_summary) == 1 and lexer_summary[0]["status"] == "PASS"
                  and tuple(lexer_summary[0]["targets"]) == TARGETS
                  and all(lexer_summary[0]["targets"][t] >= minima[t] for t in TARGETS)
                  and lexer_summary[0]["lexer_cli_passed"] == sum(lexer_summary[0]["targets"].values()))
        report["lexer_cli_processes"] = lexer_summary[0]["lexer_cli_passed"]
        # Independent document-side numbers and real transport integration;
        # keep this new matrix separate from the established 432 processes.
        doc_num_cmd = [sys.executable, str(work / "tools/query_document_numeric_holdout.py"),
                       "--library", str(work), "--work", str(out / "document-numeric"),
                       "--manifest", str(out / "document-numeric" / "manifest.json"),
                       "--moon", moon, "--moonrun", moonrun, "--node", node, "--expect-pass"]
        doc_num = e.run("query-document-numbers", doc_num_cmd, work)
        doc_num_summary = [json.loads(line) for line in doc_num.splitlines()
                           if line.startswith('{"summary": true') and '"target"' not in line]
        e.require("document-numeric-cli-process-matrix", len(doc_num_summary) == 1
                  and doc_num_summary[0]["total"] == 612
                  and doc_num_summary[0]["passed"] == 612
                  and doc_num_summary[0]["failed"] == 0)
        report["document_numeric_cli_processes"] = doc_num_summary[0]["passed"]
        # Output delivery faults are separate from parser/evaluator cases.
        output_cmd = [sys.executable, str(work / "tools/query_output_write_smoke.py"), "--library", str(work),
                      "--moon", moon, "--moonrun", moonrun, "--node", node]
        output_cli = e.run("query-output-write", output_cmd, work)
        output_summary = [json.loads(line) for line in output_cli.splitlines() if line.startswith('{"output_write_cli_passed":')]
        e.require("output-write-cli-matrix", len(output_summary) == 1 and output_summary[0]["status"] == "PASS"
                  and tuple(output_summary[0]["targets"]) == TARGETS
                  and output_summary[0]["output_write_cli_passed"] == sum(output_summary[0]["targets"].values())
                  and all(v >= 2 + (3 if output_summary[0]["posix_pipe"] else 0)
                          for v in output_summary[0]["targets"].values()))
        # On Linux/POSIX, all expected fault cases (including host-specific
        # unsupported checked writer) must really be run, never silently skipped.
        if output_summary[0]["full_device"]:
            minima = {"js": 12, "wasm": 13, "wasm-gc": 10, "native": 13}
            e.require("output-write-real-enospc", all(output_summary[0]["targets"][t] >= minima[t] for t in TARGETS))
        report["output_write_cli_processes"] = output_summary[0]["output_write_cli_passed"]
        for script, dirname in (("consumer_smoke.py", "consumer"), ("consumer_workflows.py", "audit-application")):
            e.run(dirname, [sys.executable, str(work / "tools" / script), "--library", str(work), "--workdir", str(out / dirname), "--moon", moon], work)
        e.require("committed_snapshot_content_unchanged", all((work / path).is_file() and sha(work / path) == digest for path, digest in before.items()))
        report["status"] = "pass"
        e.write()
        print(json.dumps({"status": "pass", "report": str(out / "report.json"), "revision": rev, "matrix": report["matrix"], "cli_processes": report["cli_processes"]}, ensure_ascii=False), flush=True)
        return 0
    except (OSError, ValueError, RuntimeError, KeyError, tarfile.TarError, subprocess.CalledProcessError) as exc:
        report["status"] = "fail"
        report["error"] = str(exc)
        e.write()
        print(f"FAIL {exc}\nEvidence: {out / 'report.json'}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
