#!/usr/bin/env python3
"""Run paired, warm, full-value filter benchmarks in fresh external projects."""
import argparse
import hashlib
import io
import json
import math
import os
from pathlib import Path
from statistics import median
import subprocess
import sys
import tarfile
import tempfile
import time

from bench_inputs import INPUTS, fixture
from bench_support import LOCK, ROOT, OWN, PEER, archives, build, dependency, fresh, install

BASE = "9e67a235266def825ce75c7a218de29a40fd27af"
ARMS = ("stable", "stableTwin", "candidate", "peer")
SUITES = {
    "lockfile": ("common", "rare", "missing", "all", "reverse"),
    "openapi": ("required3", "all_ops", "list_ops", "kinds", "response200",
                "arrayrefs", "pod_type", "all_types"),
}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def committed():
    paths = ["*.mbt", ":(glob)**/moon.mod", ":(glob)**/moon.pkg",
             "tools/bench*.py", "tools/bench*.in"]
    dirty = subprocess.check_output(
        ["git", "status", "--untracked-files=all", "--porcelain", "--", *paths], cwd=ROOT)
    if dirty:
        raise ValueError("Commit the library and benchmark sources before measuring HEAD")
    return subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()


def source(revision, dest):
    """Only copy committed MoonBit library sources. Never build in the checkout."""
    try:
        data = subprocess.check_output(["git", "archive", "--format=tar", revision], cwd=ROOT)
    except subprocess.CalledProcessError as exc:
        raise RuntimeError(f"Cannot read {revision}. Use a full clone with the baseline commit.") from exc
    dest.mkdir()
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        for member in archive:
            path = (dest / member.name).resolve()
            if not path.is_relative_to(dest) or not member.isfile():
                continue
            if path.name not in ("moon.mod", "moon.pkg") and path.suffix != ".mbt":
                continue
            if path.name.endswith(("_test.mbt", "_wbtest.mbt")):
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(archive.extractfile(member).read())


def consumer(path, library, packages, peer):
    """Build against a local work member or the requested registry archives only."""
    path.mkdir()
    if library is None:
        install(path, packages)
    else:
        members = json.dumps([str(library), "."], ensure_ascii=False)
        (path / "moon.work").write_text(f"members = {members}\n", encoding="utf-8")
    module = PEER if peer else OWN
    (path / "moon.mod").write_text(
        'name = "audit/four-target-warm"\nversion = "0.0.1"\n'
        f'import {{ "{dependency(module)}", }}\n', encoding="utf-8")
    package = PEER + "/path" if peer else OWN
    (path / "moon.pkg").write_text(
        'import {\n  "moonbitlang/core/bench",\n  "moonbitlang/core/env",\n'
        f'  "moonbitlang/core/json",\n  "{package}" @lib,\n}}\n'
        'pkgtype(kind: "executable")\n', encoding="utf-8")


def project(path, library, packages, data, reps, target):
    peer = library is None
    consumer(path, library, packages, peer)
    prepare, evaluate = ("compile(path[:])", "select") if peer else ("prepare_values(path)", "eval_values")
    (path / "adapter.mbt").write_text(
        "///|\nfn compile_projection(path : String) -> (Json) -> Array[Json] {\n"
        f"  let q = try! @lib.{prepare}\n  fn(doc) {{ q.{evaluate}(doc) }}\n}}\n")
    template = (ROOT / "tools" / "bench_values.mbt.in").read_text(encoding="utf-8")
    (path / "main.mbt").write_text(template.replace("__REPS__", str(reps)), encoding="utf-8")
    (path / "fixture.mbt").write_bytes(data)
    return build(path, target, "four-target-warm")


def order(phase, group):
    # Counterbalance ordinal positions and adjacent pairs, including an A/A control.
    k = ((0, 2, 1, 3)[group % 4] + phase) % 4
    return [ARMS[(k + j) % 4] for j in (0, 1, 3, 2)]


def parse_time(stdout, case, reps, expected):
    name, n, count, value = stdout.strip().split(",")
    us = float(value)
    if (name != case or int(n) != reps or int(count) != expected * reps
            or not math.isfinite(us) or us <= 0):
        raise ValueError(f"Invalid benchmark output for {case}: {stdout!r}")
    return [reps, expected * reps, us]


def measure(cmd, case, reps, expected, cpu):
    # Linux wait4 reports child CPU seconds and peak RSS in KiB, including startup.
    cmd = ["timeout", "--kill-after=5s", "180s", "taskset", "-c", str(cpu), *cmd]
    env = {**os.environ, "SMOKE": "0", "CONTROL_CASE": case}
    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        start = time.monotonic()
        with subprocess.Popen(cmd, stdout=out, stderr=err, env=env) as proc:
            _, status, usage = os.wait4(proc.pid, 0)
            proc.returncode = os.waitstatus_to_exitcode(status)
        elapsed = time.monotonic() - start
        out.seek(0)
        err.seek(0)
        stdout, stderr = out.read().decode(), err.read().decode()
        if proc.returncode or stderr:
            raise RuntimeError(f"{case}: exit {proc.returncode}, {stderr[-1500:]}")
        return [*parse_time(stdout, case, reps, expected), elapsed,
                usage.ru_utime + usage.ru_stime, usage.ru_maxrss]


def summary(groups):
    if len(groups) != 10:
        raise ValueError("Expected ten complete groups")
    return {
        "ratios": {a: median(g[a][2] / g["candidate"][2] for g in groups)
                   for a in ("stable", "stableTwin", "peer")},
        "both_wins": sum(g["candidate"][2] < min(g["stable"][2], g["stableTwin"][2]) for g in groups),
        "wins_vs_peer": sum(g["candidate"][2] < g["peer"][2] for g in groups),
        "median_us": {a: median(g[a][2] for g in groups) for a in ARMS},
        "rss_kib": {a: median(g[a][5] for g in groups) for a in ARMS},
    }


def verify_saved(folder, target, cases, counts, reps):
    """Read back the declared Cartesian product before marking a run complete."""
    raw = folder / "raw.jsonl"
    stats = folder / "summary.jsonl"
    records = [json.loads(line) for line in raw.read_text().splitlines()]
    summaries = [json.loads(line) for line in stats.read_text().splitlines()]
    if len(records) != 20 * len(cases):
        raise ValueError("Incomplete benchmark")
    expected = []
    for phase in range(2):
        for case in cases:
            rows = []
            n = 150000 if case == "pod_type" else reps
            for i in range(10):
                r = records[10 * len(expected) + i]
                identity = (r["target"], r["case"], r["phase"], r["group"])
                if (identity != (target, case, phase, i) or r["order"] != order(phase, i)
                        or list(r["rows"]) != r["order"]):
                    raise ValueError("Mismatched benchmark group")
                for numbers in r["rows"].values():
                    if (len(numbers) != 6 or numbers[:2] != [n, n * counts[case]]
                            or any(type(x) not in (int, float) or not math.isfinite(x) or x <= 0
                                   for x in numbers[2:])):
                        raise ValueError("Invalid measurement")
                rows.append(r["rows"])
            expected.append(dict(target=target, case=case, phase=phase, **summary(rows)))
    if expected != summaries:
        raise ValueError("Summary does not match raw measurements")
    return {f.name: sha(f) for f in (raw, stats)}


def run_groups(folder, target, suite, commands, cases, counts, reps, cpu):
    """Measure sequentially, then validate all saved observations before returning."""
    with (folder / "raw.jsonl").open("x") as raw, (folder / "summary.jsonl").open("x") as stats:
        for phase in range(2):
            for case in cases:
                groups = []
                for group in range(10):
                    sequence = order(phase, group)
                    n = 150000 if case == "pod_type" else reps
                    row = {a: measure(commands[a], case, n, counts[case], cpu) for a in sequence}
                    groups.append(row)
                    record = dict(target=target, case=case, phase=phase, group=group, order=sequence, rows=row)
                    print(json.dumps(record), file=raw, flush=True)
                result = dict(target=target, case=case, phase=phase, **summary(groups))
                print(json.dumps(result), file=stats, flush=True)
                print(suite, case, phase + 1, result["ratios"], "both wins", result["both_wins"], flush=True)
    return verify_saved(folder, target, cases, counts, reps)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="New directory outside the checkout")
    parser.add_argument("--target", choices=("js", "wasm", "wasm-gc", "native"), default="js")
    parser.add_argument("--suite", choices=(*SUITES, "all"), default="lockfile")
    parser.add_argument("--case", choices=sum(SUITES.values(), ()), help="Run just this case")
    parser.add_argument("--data", type=Path, help="Local directory with package-lock.json and/or swagger.json")
    parser.add_argument("--offline", action="store_true", help="Use --data and cached Mooncakes releases")
    parser.add_argument("--cpu", type=int, help="Allowed logical CPU, defaults to first available")
    args = parser.parse_args()
    if not sys.platform.startswith("linux"):
        parser.error("Run on Linux or WSL2 for CPU affinity and peak RSS measurements")
    if args.offline and not args.data:
        parser.error("--offline requires --data")
    allowed = os.sched_getaffinity(0)
    cpu = min(allowed) if args.cpu is None else args.cpu
    if cpu not in allowed:
        parser.error("CPU not available in this environment")
    suites = [s for s in SUITES if args.suite in (s, "all") and (not args.case or args.case in SUITES[s])]
    if not suites:
        parser.error("Case and suite do not match")
    head = committed()
    out = fresh(args.out)
    selection = {s: [args.case] if args.case else list(SUITES[s]) for s in suites}
    scripts = ["bench_filters.py", "bench_support.py", "bench_inputs.py", "bench_values.mbt.in"]
    info = {"base": BASE, "candidate": head, "target": args.target, "cpu": cpu, "peer": dependency(PEER),
            "node": subprocess.check_output(["node", "-v"], text=True).strip() if args.target == "js" else None,
            "moon": subprocess.check_output(["moon", "version", "--all"], text=True).strip()}
    info.update(status="running", cases=selection, rounds=2, groups=10, binaries={}, reports={},
                inputs={s: INPUTS[s] for s in suites},
                packages={k: v for k, v in LOCK.items() if k != OWN},
                scripts={name: sha(ROOT / "tools" / name) for name in scripts})

    def save():
        temp = out / "environment.tmp"
        temp.write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
        temp.replace(out / "environment.json")

    save()
    source(BASE, out / "base")
    source(head, out / "head")
    info["evaluators"] = {key: sha(out / key / "eval.mbt") for key in ("base", "head")}
    if info["evaluators"]["base"] == info["evaluators"]["head"]:
        raise ValueError("No evaluator change against the selected baseline")
    save()
    packages = archives(out, args.offline)
    for suite in suites:
        data, counts = fixture(suite, args.data)
        reps = 2500 if suite == "lockfile" else 250
        folder = out / suite
        folder.mkdir()
        commands = {}
        info["binaries"][suite] = {}
        for arm, library in [("stable", out / "base"), ("candidate", out / "head"), ("peer", None)]:
            cmd = project(folder / arm, library, packages, data, reps, args.target)
            commands[arm] = cmd
            info["binaries"][suite][arm] = sha(Path(cmd[-1]))
            print(arm, info["binaries"][suite][arm], flush=True)
        save()
        commands["stableTwin"] = commands["stable"]
        info["reports"][suite] = run_groups(
            folder, args.target, suite, commands, selection[suite], counts, reps, cpu)
    info["status"] = "complete"
    save()


if __name__ == "__main__":
    main()
