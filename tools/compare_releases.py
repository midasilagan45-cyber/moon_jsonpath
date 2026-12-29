#!/usr/bin/env python3
"""Compare pinned packages on every CTS case and five example documents."""
import argparse
import datetime
import hashlib
import io
import json
from pathlib import Path
import platform
import subprocess
import zipfile

from bench_support import LOCK, OWN, PEER, ROOT, archives, build, dependency, fresh, install, verified
from check_distribution import VERSION, install_distribution
from check_examples import cases
from json_value_equal import json_value_equal, read_json
from query_jsonl_smoke import parse_lines

CTS_DIGEST = "9041d15d892e65c6ded600581abed3c2fa988c3987e4dff91db90e5a2eede858"
TARGETS = ("js", "wasm", "wasm-gc", "native")
ARCHIVE = ROOT / "docs" / "release-comparison-data.zip"
ARCHIVE_SHA256 = "d37ff66cb9759580f2bcb3c11183b1e3529f9f548b1d88284dcbb9f22babe422"
RUNNER = ROOT / "tools" / "compare_cases.mbt.in"


def corpus():
    # Only read the original public JSON from the existing BSD-2 reproduction kit.
    path = ROOT / "docs" / "full-rfc9535-comparison-repro.zip"
    with zipfile.ZipFile(path) as kit:
        data = verified(kit.read("third_party/cts.json"), CTS_DIGEST, "cts.json")
    tests = json.loads(data)["tests"]
    if len(tests) != 753 or sum(1 for t in tests if t.get("invalid_selector")) != 270:
        raise ValueError("Unexpected CTS partition")
    return tests


def scenarios():
    """Check locations independently of either engine, one JSON document per query."""
    tests = []
    for label, path, query, mode, expected in cases(ROOT):
        if label == "catalog":
            continue  # locations checks both values and paths for the same input
        raw = path.read_text(encoding="utf-8")
        if mode == "nodes":
            tests.append(dict(name=label, selector=query, document=json.loads(raw),
                              result=[n["value"] for n in expected],
                              result_paths=[n["path"] for n in expected]))
        elif label == "payments":
            positions = [[1], [], [0, 1]]
            lines = raw.removesuffix("\n").split("\n")
            for i, (line, row, indexes) in enumerate(zip(lines, expected, positions, strict=True)):
                tests.append(dict(name=f"{label}-{i + 1}", selector=query, document=json.loads(line),
                                  result=row["result"], result_paths=[f"$['spans'][{j}]" for j in indexes]))
        else:
            raise ValueError(f"Unexpected scenario {label}")
    if len(tests) != 5:
        raise ValueError("Expected three scenarios and five documents")
    return tests


def alternatives(case):
    if case.get("invalid_selector"):
        return []
    if "result" in case:
        return [[case["result"], case["result_paths"]]]
    # Pair each permitted order with its corresponding locations.
    return list(zip(case["results"], case["results_paths"], strict=True))


def generate(tests):
    # Neither release sees the expected output. Invalid selectors are parse-only.
    source = ["// Generated from the JSONPath CTS. See third_party/jsonpath-cts.", "///|", "fn main {"]
    for i, case in enumerate(tests):
        source.append("  {")
        for name, obj in [("query", case["selector"]), ("doc", case.get("document"))]:
            text = json.dumps(obj, separators=(",", ":"), ensure_ascii=True)
            source.extend([f"    let {name} =", "      #|" + text])
        syntax_only = "true" if case.get("invalid_selector") else "false"
        source.extend([f"    run_case({i}, {syntax_only}, query, doc)", "  }"])
    return "\n".join(source + ["}", ""])


def outcome(actual, case):
    if case.get("invalid_selector"):
        if actual not in ("accepted", "rejected"):
            raise ValueError("Expected a syntax-only observation")
        return "ok" if actual == "rejected" else "accepted_invalid"
    if actual == "rejected":
        return "rejected_valid"
    if (not isinstance(actual, dict) or set(actual) != {"values", "paths", "consistent"}
            or type(actual["consistent"]) is not bool or not isinstance(actual["values"], list)
            or not isinstance(actual["paths"], list) or not all(isinstance(p, str) for p in actual["paths"])):
        raise ValueError("Invalid result observation")
    if not actual["consistent"]:
        return "value_api_mismatch"
    options = alternatives(case)
    pair = [actual["values"], actual["paths"]]
    if any(json_value_equal(pair, list(option)) for option in options):
        return "ok"
    if any(json_value_equal(actual["values"], values) for values, _ in options):
        return "path_mismatch"
    return "value_mismatch"


def report(rows, tests, offset=0):
    if len(rows) != len(tests):
        raise ValueError(f"Expected {len(tests)} results, got {len(rows)}")
    totals = {"own": 0, "peer": 0}
    differences = []
    for i, (row, case) in enumerate(zip(rows, tests, strict=True), start=offset):
        if (not isinstance(row, dict) or set(row) != {"id", "own", "peer"}
                or type(row["id"]) is not int or row["id"] != i):
            raise ValueError(f"Unexpected case order or result shape at {i}")
        outcomes = {arm: outcome(row[arm], case) for arm in totals}
        for arm in totals:
            totals[arm] += outcomes[arm] == "ok"
        if any(status != "ok" for status in outcomes.values()):
            differences.append(dict(id=i, name=case["name"], selector=case["selector"],
                                    **outcomes, expected=alternatives(case), observed=row))
    return dict(count=len(rows), **totals, exceptions=differences)


def evaluate(data, cts, samples):
    # str.splitlines() would split strings containing U+2028 or U+2029.
    rows = parse_lines(data.decode("utf-8"))
    return dict(cts=report(rows[:len(cts)], cts),
                examples=report(rows[len(cts):], samples, offset=len(cts)),
                sha256=hashlib.sha256(data).hexdigest())


def verify_recorded(current, recorded):
    # Deliberately stricter than CTS semantics, including the recorded order
    # of object members and even the spelling of the serialized numbers.
    if not current or any(t not in recorded or not json_value_equal(row, recorded[t])
                          for t, row in current.items()):
        raise ValueError("Results differ from the saved run. Compare the JSONL files and SDK versions.")


def display(targets, own=None):
    print("own", own or dependency(OWN), "peer", dependency(PEER))
    for target, parts in targets.items():
        for label in ("cts", "examples"):
            r = parts[label]
            print(target, label, f'own {r["own"]}/{r["count"]}', f'peer {r["peer"]}/{r["count"]}',
                  "exceptions", [row["id"] for row in r["exceptions"]])
    if any(t[part]["own"] != t[part]["count"] for t in targets.values() for part in ("cts", "examples")):
        raise SystemExit("Local library release did not match all expectations")


def runner():
    return RUNNER.read_text(encoding="utf-8").encode("utf-8")


def replay(path=ARCHIVE):
    # Never execute packaged code. Only re-score recorded API observations.
    cts = corpus()
    data = verified(path.read_bytes(), ARCHIVE_SHA256, path.name)
    with zipfile.ZipFile(io.BytesIO(data)) as kit:
        saved = read_json(kit.read("report.json"))
        samples = read_json(kit.read("examples.json"))
        program = generate(cts + samples).encode("utf-8")
        if (saved["cts_sha256"] != CTS_DIGEST or saved["versions"] != {k: list(v) for k, v in LOCK.items()}
                or saved["runner_sha256"] != hashlib.sha256(runner()).hexdigest()
                or saved["source_sha256"] != hashlib.sha256(program).hexdigest()
                or set(saved["targets"]) != set(TARGETS)):
            raise ValueError("Unexpected release, target, harness or fixture")
        actual = {t: evaluate(kit.read(t + ".jsonl"), cts, samples) for t in TARGETS}
        if not json_value_equal(actual, saved["targets"]):
            raise ValueError("Archived report differs from independently scored observations")
        return actual


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", choices=(*TARGETS, "all"), help="Execution backend (default js)")
    parser.add_argument("--offline", action="store_true", help="Require existing verified Mooncakes cache")
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--distribution", type=Path, help="Use the exact pinned current release ZIP")
    source.add_argument("--repacked", type=Path, help="Verify all pinned files in a local SDK rebuild")
    parser.add_argument("--match-archive", action="store_true",
                        help="Also require identical raw output and verdicts for the selected targets")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--out", type=Path, help="New report and build directory outside this repo")
    mode.add_argument("--replay", action="store_true", help="Re-score all saved results using Python alone")
    args = parser.parse_args()
    archive = args.distribution or args.repacked
    if args.replay:
        if args.target or args.offline or args.match_archive or archive:
            parser.error("--replay checks all stored targets without rebuilding")
        print("Re-scoring recorded output. No MoonBit process is started.")
        display(replay())
        return
    out = fresh(args.out)
    cts = corpus()
    samples = scenarios()
    versions = dict(LOCK)
    if archive:
        library, actual = install_distribution(out, archive, repacked=bool(args.repacked))
        packages = archives(out, args.offline)
        versions[OWN] = (VERSION, actual)
    else:
        packages = archives(out, args.offline, include_own=True)
    own = f"{OWN}@{versions[OWN][0]}"
    project = out / "comparison"
    project.mkdir()
    install(project, packages)
    (project / "moon.mod").write_text(
        'name = "audit/full-cts-peer"\nversion = "0.0.1"\n'
        f'import {{ "{own}", "{dependency(PEER)}", }}\n')
    (project / "moon.pkg").write_text(
        'import {\n  "moonbitlang/core/json",\n'
        f'  "{OWN}" @own,\n  "{PEER}/path" @peer,\n}}\n'
        'pkgtype(kind: "executable")\n')
    (project / "main.mbt").write_bytes(runner())
    (project / "generated.mbt").write_bytes(generate(cts + samples).encode("utf-8"))
    if archive:
        subprocess.run(["moon", "work", "init", ".", str(library)],
                       cwd=project, check=True, timeout=60)
    requested = TARGETS if args.target == "all" else [args.target or "js"]
    sdk = subprocess.check_output(["moon", "version", "--all"], text=True).splitlines()
    summary = dict(versions=versions, cts_sha256=CTS_DIGEST, runner_sha256=hashlib.sha256(runner()).hexdigest(),
                   source_sha256=hashlib.sha256((project / "generated.mbt").read_bytes()).hexdigest(),
                   sdk=[line.split(" /", 1)[0] for line in sdk],
                   node=subprocess.check_output(["node", "-v"], text=True).strip() if "js" in requested else None,
                   platform=f"{platform.system()} {platform.machine()}",
                   date=datetime.date.today().isoformat(), targets={})
    for target in requested:
        cmd = build(project, target, "full-cts-peer")
        proc = subprocess.run(cmd, cwd=project, capture_output=True, timeout=240, check=True)
        if proc.stderr:
            raise RuntimeError(proc.stderr.decode()[-1500:])
        (out / f"{target}.jsonl").write_bytes(proc.stdout)
        summary["targets"][target] = evaluate(proc.stdout, cts, samples)
    (out / "report.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    display(summary["targets"], own)
    if args.match_archive:
        verify_recorded(summary["targets"], replay())
        print("Recorded output hashes and verdicts match all selected targets.")


if __name__ == "__main__":
    main()
