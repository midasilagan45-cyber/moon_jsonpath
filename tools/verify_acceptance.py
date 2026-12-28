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
from json_value_equal import json_value_equal
import query_io_boundary_smoke as io_boundary
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import time

TARGETS = ("js", "wasm", "wasm-gc", "native")
ROOT = Path(__file__).resolve().parent.parent
COUNT = re.compile(r"Total tests:[ \t]*([0-9]+), passed:[ \t]*([0-9]+), failed:[ \t]*([0-9]+)\.")


def test_summaries(output):
    rows = []
    for line in output.splitlines():
        line = line.strip()
        if line.startswith("Total tests:"):
            match = COUNT.fullmatch(line)
            if match is None:
                return []
            rows.append(match.groups())
    return rows

# Per-target floors include live mutation and string-conjunction regressions.
# Keep CLI minima separate from the MoonBit test counts.
REGULAR_MIN = 301
FULL_MIN = 4728
CLI_MIN = dict(zip(TARGETS, (63, 65, 56, 63)))
JSONL_MIN = dict(zip(TARGETS, (51, 53, 39, 51)))
LEXER_MIN = dict(zip(TARGETS, (14, 14, 13, 14)))
NUMERIC_MIN = dict(zip(TARGETS, (162, 162, 144, 162)))
OUTPUT_FULL_MIN = dict(zip(TARGETS, (20, 18, 13, 18)))
IO_BOUNDARY_COUNTS = {target: 56 for target in io_boundary.TARGETS}


def count(value) -> bool:
    return type(value) is int and value >= 0


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate key in report: {key}")
        result[key] = value
    return result


def json_rows(output: str, first_key: str) -> list[dict]:
    # The subprocess tools write one JSON object per summary line; other
    # diagnostic/human-oriented output is not interpreted as a summary.
    return [json.loads(line, object_pairs_hook=unique_object)
            for line in output.splitlines()
            if line.startswith('{"' + first_key + '"')]


def target_counts_ok(counts, minima: dict, total) -> bool:
    return (isinstance(counts, dict) and set(counts) == set(TARGETS)
            and count(total)
            and all(count(counts[t]) and counts[t] >= minima[t] for t in TARGETS)
            and sum(counts.values()) == total)


def target_passes(rows: list[dict], require_all_passed: bool = False) -> dict | None:
    result = {}
    for row in rows:
        t = row.get("target")
        if t not in TARGETS or t in result or not count(row.get("passed")):
            return None
        if require_all_passed and (not count(row.get("total"))
                                   or not count(row.get("failed"))
                                   or row["failed"] != 0 or row["total"] != row["passed"]):
            return None
        result[t] = row["passed"]
    return result


def test_counts_ok(total: int, passed: int, failed: int, full: bool) -> bool:
    return total >= (FULL_MIN if full else REGULAR_MIN) and passed == total and failed == 0


def output_host() -> tuple[bool, bool]:
    posix = os.name == "posix"
    try:
        full = posix and sys.platform.startswith("linux") and stat.S_ISCHR(os.stat("/dev/full").st_mode)
    except OSError:
        full = False
    return posix, full


def output_minima(posix: bool, full: bool) -> dict:
    if full:
        return OUTPUT_FULL_MIN.copy()
    counts = dict.fromkeys(TARGETS, 6 if posix else 2)
    counts["js"] += 2  # Long output chains across records and within one record.
    return counts


def io_boundary_evidence_ok(out: Path, work: Path) -> bool:
    """Require complete, independently checked raw file/stdin evidence."""
    try:
        summary = json.loads((out / "summary.json").read_text(encoding="utf-8"),
                             object_pairs_hook=unique_object)
        rows = [json.loads(line, object_pairs_hook=unique_object)
                for line in (out / "results.jsonl").read_text(encoding="utf-8").splitlines()]
        if (not isinstance(summary, dict)
                or summary.get("status") != "pass"
                or summary.get("cases") != io_boundary.EXPECTED_CASES
                or summary.get("total") != io_boundary.EXPECTED_TOTAL
                or summary.get("fixture_manifest_sha256") != io_boundary.FIXTURE_MANIFEST_SHA256
                or summary.get("failure") != [] or summary.get("matrix_errors") != []
                or summary.get("counts") != {t: {"pass": n, "total": n} for t, n in IO_BOUNDARY_COUNTS.items()}
                or not all(isinstance(row, dict) and row.get("status") == "pass" for row in rows)
                or io_boundary.matrix_errors(io_boundary.fixtures(), rows)):
            return False
        artifacts = {}
        for target in IO_BOUNDARY_COUNTS:
            ext = {"js": "js", "native": "exe", "wasm": "wasm"}[target]
            artifacts[target] = sha(work / f"_build/{target}/release/build/cmd/query/query.{ext}")
            if not (out / f"build-{target}.log").is_file():
                return False
        return summary.get("artifact_sha256") == artifacts
    except (OSError, ValueError, TypeError, KeyError, RuntimeError, AttributeError):
        return False


def consumer_evidence_ok(out: Path, work: Path, output: str, workflows: bool) -> bool:
    """Require each real consumer target's markers and retained artifacts."""
    try:
        lines = output.splitlines()
        logs = out / "logs"
        if not (logs / "workspace.log").stat().st_size:
            return False
        if workflows:
            expected = json.loads((out / "expected-report.json").read_text(encoding="utf-8"))
            if not isinstance(expected, dict) or not expected:
                return False
            for t in TARGETS:
                if lines.count(f"{t}: external audit application check/build/run/report OK") != 1:
                    return False
                if any(not (logs / f"{kind}-{t}.log").stat().st_size for kind in ("check", "build", "run")):
                    return False
                if not json_value_equal(json.loads((out / f"report-{t}.json").read_text(encoding="utf-8")), expected):
                    return False
            return True
        for t in TARGETS:
            if lines.count(f"{t}: check/build/run/CLI OK") != 1:
                return False
            if any(not (logs / f"consumer-{kind}-{t}.log").stat().st_size for kind in ("check", "build", "run")):
                return False
            if (logs / f"consumer-run-{t}.log").read_text(encoding="utf-8").splitlines().count("CONSUMER_SMOKE_OK") != 1:
                return False
            demo = (logs / f"library-cli-{t}.log").read_text(encoding="utf-8")
            if "MoonBit 语言实战" not in demo or "Matches (4)" not in demo or "Error :" in demo:
                return False
        interfaces = ("pkg.generated.mbti", "iregexp/pkg.generated.mbti")
        expected_sha = [f"{sha(work / path)}  {path}" for path in interfaces]
        return (lines.count("All four external consumer and demo targets passed; public declarations unchanged.") == 1
                and bool((logs / "library-info.log").stat().st_size)
                and (logs / "interfaces.sha256").read_text(encoding="utf-8").splitlines() == expected_sha)
    except (OSError, ValueError, TypeError):
        return False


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
    posix, full_device = output_host()
    report = {"status": "running", "mode": "full" if a.cts else "regular", "steps": [], "checks": {}, "matrix": {},
              "expected_minima": {"tests_per_target": FULL_MIN if a.cts else REGULAR_MIN,
                                  "cli": CLI_MIN, "jsonl": JSONL_MIN, "lexer": LEXER_MIN,
                                  "document_numeric": NUMERIC_MIN, "output_write": output_minima(posix, full_device),
                                  "io_boundary": IO_BOUNDARY_COUNTS},
              "cli_target_counts": {}}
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
            counts = test_summaries(output)
            e.require(f"test-summary-{target}", len(counts) == 1)
            total, passed, failed = map(int, counts[0])
            report["matrix"][target] = {"total": total, "passed": passed, "failed": failed}
            e.require(f"test-counts-{target}", test_counts_ok(total, passed, failed, bool(a.cts)))
        cmd = [sys.executable, str(work / "tools/query_cli_smoke.py"), "--library", str(work), "--moon", moon, "--moonrun", moonrun, "--node", node]
        cli = e.run("query-cli", cmd, work)
        summaries = json_rows(cli, "total_passed")
        cli_counts = target_passes([row for row in json_rows(cli, "target") if row.get("status") == "SUMMARY"])
        e.require("cli-process-matrix", len(summaries) == 1 and summaries[0].get("status") == "PASS"
                  and summaries[0].get("targets") == list(TARGETS)
                  and target_counts_ok(cli_counts, CLI_MIN, summaries[0].get("total_passed")))
        report["cli_processes"] = summaries[0]["total_passed"]
        report["cli_target_counts"]["cli"] = cli_counts
        # Keep established single-document, JSONL, lexer, numeric and real
        # output-fault groups separately comparable; no aggregate can hide a
        # missing/reduced target. Future legitimate new cases remain allowed.
        batch_cmd = [sys.executable, str(work / "tools/query_jsonl_smoke.py"), "--library", str(work),
                     "--moon", moon, "--moonrun", moonrun, "--node", node]
        batch = e.run("query-jsonl", batch_cmd, work)
        batch_summary = json_rows(batch, "jsonl_passed")
        e.require("jsonl-process-matrix", len(batch_summary) == 1 and batch_summary[0].get("status") == "PASS"
                  and target_counts_ok(batch_summary[0].get("targets"), JSONL_MIN, batch_summary[0].get("jsonl_passed")))
        report["jsonl_cli_processes"] = batch_summary[0]["jsonl_passed"]
        report["cli_target_counts"]["jsonl"] = batch_summary[0]["targets"]
        lexer_cmd = [sys.executable, str(work / "tools/query_lexer_span_smoke.py"), "--library", str(work),
                     "--moon", moon, "--moonrun", moonrun, "--node", node]
        lexer_cli = e.run("query-lexer-spans", lexer_cmd, work)
        lexer_summary = json_rows(lexer_cli, "lexer_cli_passed")
        e.require("lexer-cli-process-matrix", len(lexer_summary) == 1 and lexer_summary[0].get("status") == "PASS"
                  and target_counts_ok(lexer_summary[0].get("targets"), LEXER_MIN, lexer_summary[0].get("lexer_cli_passed")))
        report["lexer_cli_processes"] = lexer_summary[0]["lexer_cli_passed"]
        report["cli_target_counts"]["lexer"] = lexer_summary[0]["targets"]
        doc_num_cmd = [sys.executable, str(work / "tools/query_document_numeric_holdout.py"),
                       "--library", str(work), "--work", str(out / "document-numeric"),
                       "--manifest", str(out / "document-numeric" / "manifest.json"),
                       "--moon", moon, "--moonrun", moonrun, "--node", node, "--expect-pass"]
        doc_num = e.run("query-document-numbers", doc_num_cmd, work)
        numeric_rows = json_rows(doc_num, "summary")
        doc_num_summary = [row for row in numeric_rows if "target" not in row]
        numeric_counts = target_passes([row for row in numeric_rows if "target" in row], require_all_passed=True)
        e.require("document-numeric-cli-process-matrix", len(doc_num_summary) == 1
                  and all(row.get("summary") is True for row in numeric_rows)
                  and count(doc_num_summary[0].get("passed"))
                  and count(doc_num_summary[0].get("failed"))
                  and doc_num_summary[0]["failed"] == 0
                  and doc_num_summary[0]["passed"] == doc_num_summary[0].get("total")
                  and target_counts_ok(numeric_counts, NUMERIC_MIN, doc_num_summary[0].get("total")))
        report["document_numeric_cli_processes"] = doc_num_summary[0]["passed"]
        report["cli_target_counts"]["document_numeric"] = numeric_counts
        output_cmd = [sys.executable, str(work / "tools/query_output_write_smoke.py"), "--library", str(work),
                      "--moon", moon, "--moonrun", moonrun, "--node", node]
        output_cli = e.run("query-output-write", output_cmd, work)
        output_summary = json_rows(output_cli, "output_write_cli_passed")
        e.require("output-write-cli-matrix", len(output_summary) == 1 and output_summary[0].get("status") == "PASS"
                  and output_summary[0].get("posix_pipe") is posix
                  and output_summary[0].get("full_device") is full_device
                  and target_counts_ok(output_summary[0].get("targets"), output_minima(posix, full_device),
                                       output_summary[0].get("output_write_cli_passed")))
        report["output_write_cli_processes"] = output_summary[0]["output_write_cli_passed"]
        report["cli_target_counts"]["output_write"] = output_summary[0]["targets"]
        # Wasm-GC does not expose file/stdin; the cross-chunk audit therefore
        # has its own three-target matrix, rather than a fake four-target pass.
        boundary_out = out / "io-boundary"
        e.run("query-io-boundary", [sys.executable, "-O", str(work / "tools/query_io_boundary_smoke.py"),
                                   "--library", str(work), "--workdir", str(boundary_out),
                                   "--moon", moon, "--moonrun", moonrun, "--node", node], work)
        e.require("io-boundary-cli-process-matrix", io_boundary_evidence_ok(boundary_out, work))
        report["io_boundary_cli_processes"] = io_boundary.EXPECTED_TOTAL
        report["cli_target_counts"]["io_boundary"] = IO_BOUNDARY_COUNTS.copy()
        for script, dirname in (("consumer_smoke.py", "consumer"), ("consumer_workflows.py", "audit-application")):
            output = e.run(dirname, [sys.executable, str(work / "tools" / script), "--library", str(work), "--workdir", str(out / dirname), "--moon", moon], work)
            e.require(f"{dirname}-four-target-evidence", consumer_evidence_ok(out / dirname, work, output, dirname == "audit-application"))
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
