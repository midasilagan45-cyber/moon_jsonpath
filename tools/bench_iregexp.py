#!/usr/bin/env python3
"""Benchmark standalone I-Regexp and replay paired observations without rebuilding."""
import argparse
import gzip
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import re
from statistics import median
import subprocess
import sys

from bench_filters import ARMS, committed, consumer, measure, order, sha, source as export_source
from json_value_equal import read_json
from report_scenarios import compare, source_hashes
from bench_support import ROOT, OWN, LOCK, archives, artifact, build, fresh

TARGETS = ("js", "wasm", "wasm-gc", "native")
MODES = ("direct", "twin", "reuse", "peer")
CHANGES = ("old", "old-reuse", "new", "new-reuse")
REPS = 4000
ARCHIVES = {
    "iregexp-runs.json.gz": "b1170522592a8e8cab256a5ae1f037fb0868ac6db3d2ecf3f929fcc4c80f011e",
    "iregexp-services.json.gz": "3e0269d99c11ccff72f6382cddfa1b6cd3d0f56780f6d03feb9ff11134be1b9b",
    "iregexp-controls.json.gz": "bb9595b14fbf2c172245db91dcf572c53fcdf7e16a0cc6571f64ac4b63b53603",
    "iregexp-extra.json.gz": "2d209f90afb6c3e9bf90b822ddb4ba4e7bc7c09895b30bf0863ece3ad371165f",
    "iregexp-changes.json.gz": "42d5562166963593bc59ef222972e11aa99652cedff700c6660b7e6452d6132d",
    "iregexp-git.json.gz": "3cf4f377ed784cdac4d8e2fd836ed932e527fdf3b6466f8e078e4a8b6e065736",
    "iregexp-releases.json.gz": "3aa63b0a944009e7dd4e4ca542d7ad2d99616e2e8cf0b53bf57678fc6b0aab46",
}
TEMPLATE = ROOT / "tools/bench_iregexp.mbt.in"
OWN_ADAPTER = """///|
fn projection(pattern : String, find : Bool) -> (String) -> Bool {
  if @env.get_env_var("REUSE").unwrap_or("") == "1" {
    let regex = try! @lib.compile(pattern)
    if find { return fn(text) { regex.search(text) } }
    return fn(text) { regex.full_match(text) }
  }
  if find { return fn(text) { try! @lib.search(pattern, text) } }
  fn(text) { try! @lib.full_match(pattern, text) }
}
"""
PEER_ADAPTER = """///|
fn projection(pattern : String, find : Bool) -> (String) -> Bool {
  if find { return fn(text) { try! @lib.finds(pattern[:], text[:]) } }
  fn(text) { try! @lib.matches(pattern[:], text[:]) }
}
"""


def fixture():
    """The two rules are fixed. Derive expectations without either MoonBit library."""
    path = ROOT / "examples/payment-traces.jsonl"
    texts = [span["service"] for line in path.read_bytes().splitlines()
             for span in json.loads(line)["spans"]]
    if len(texts) != 7:
        raise ValueError("Expected seven service names from the original three requests")
    texts += ["pay-支付", "pay-42", "pay-𐐀", "pay-😀", "pay-", "", "PAY-API", "pay-x\n",
              "pay-\r", "pay-é", "前缀pay-中", "pay-abc9", "gateway"]
    cases = []
    for label, pattern in [("simple", "pay-.*"), ("letters", r"pay-\p{L}+")]:
        for find in (False, True):
            expected = []
            for text in texts:
                if label == "simple":
                    ok = "pay-" in text if find else re.fullmatch(r"pay-[^\r\n]*", text) is not None
                elif find:
                    ok = any(text.startswith("pay-", i) and text[i + 4:i + 5].isalpha()
                             for i in range(len(text)))
                else:
                    ok = text.startswith("pay-") and text[4:].isalpha()
                expected.append(ok)
            name = label + ("-search" if find else "-full")
            cases.append([name, pattern, find, texts, expected])
    return cases


def additional_cases():
    """Five historical IDs. The two fallback labels describe the original implementation."""
    def case(name, pattern, search, texts, check):
        return [name, pattern, search, texts, [check(text) for text in texts]]

    digits = ["", "foo", "id:", "id:2", "id:00", "id:२", "id:3.2", "id:𐒡", "id:字", "id:0\n",
              "pre-id:1", "id:-1", "id:９８", "0", "id:42", "id:1２", "id:8a", "id: ",
              "id:123456789", "ID:0"]
    overlap = ["", "a", "aaa", "baab", "aaaa3", "aaaa!", "aab", "aa2", "aa٣", "zaa中", "baaa",
               "aaa中", "aa\n", "aabaa6", "aa1", "ABaaZZ", "aaaa:", "aaaa", "aaaaa", "abcbaa?"]
    dots = ["", "🌐", "🌐.z", "🌐1", "🌐\r", "🌐\n", "🌐\u2028", "🌐黄", "xy🌐.", "🌐a\nb",
            "--", "🌐.🌐", "🌐Q", "🌐🚀", "🌐123", "🌐_", "🌐很长的后缀", "🌐 .\r", "x🌐中", "🌐e\u0301"]
    choices = ["", "red", "blue", "blue-1", "foo-blue-6", "red-32", "red-３", "RED-4", "ref", "red-",
               "blue-x", "blue-33", "xxx", "red-42", "red-00", "red-xblue-1", "blue🙂",
               "some red-2 issue", "yellow", "blue-599"]
    ranges = ["aa", "xx", "xx:", "abc", "3", "333", "3.3", "9a", "foo", "boo", "x-", "xx:foo",
              "🍵", "aa:bar", "foo:bar", "🌊", "7:9", "a", "aaa:", "xab:1"]
    return [
        case("num-full", r"id:\p{Nd}+", False, digits,
             lambda s: s.startswith("id:") and s[3:].isdecimal()),
        case("overlap-search", r"aa\P{L}+", True, overlap,
             lambda s: any(s[i:i + 2] == "aa" and not s[i + 2].isalpha() for i in range(len(s) - 2))),
        case("dot-full", "🌐.+", False, dots, lambda s: re.fullmatch("🌐[^\r\n]+", s) is not None),
        case("fallback-search", "(red|blue)-[0-9]+", True, choices,
             lambda s: re.search("(red|blue)-[0-9]+", s) is not None),
        case("fallback-full", "[a-z]{1,3}:[a-z]+", False, ranges,
             lambda s: re.fullmatch("[a-z]{1,3}:[a-z]+", s) is not None),
    ]


def timed_extra():
    """All previously separate cases with identical per-text results.

    The correctness report keeps dot-full. Its results differ, so timings
    for that entire workload are excluded on every backend.
    """
    return [case for case in additional_cases() if case[0] != "dot-full"]


def controls():
    """Two historical workloads, four different inputs, then three general-engine controls."""
    def case(name, pattern, search, texts):
        # These particular rules use the same ASCII subset in I-Regexp and Python.
        expr = re.compile(pattern, re.ASCII)
        check = expr.search if search else expr.fullmatch
        return [name, pattern, search, texts, [bool(check(text)) for text in texts]]

    return [row for row in timed_extra() if row[0].startswith("fallback-")] + [
        case("edge-code", "[A-Z][0-9]{2,5}/[a-z]+", False, [
            "", "X", "Z01/id", "Z1234/ok", "Z3/ok", "AZ123/name", "A12/", "X34/a", "A1/name", "C00000/path",
            "D00/tmp\n", "X001/汉", "B1/端", "A98/a-b", "Z000000/more", "B87/X", "c12/test", "E55/abc",
            "Q36/abc77", "Y9999/end"]),
        case("verb", "(GET|PATCH|PUT)/v[0-9]{1,3}", True, [
            "", "GET", "POST/v4", "GET/v123", "PATCH/v1", "PUT/v0", "PUT/v11", "🌐PATCH/v54", "POST/v77",
            "PUT/v3333", "GET/v-3", "GET/v2/", "GETGET/v2", "GET1", "PATCH/v", "xGET/v3", "PUT/v９９",
            "PUT/v2\n", "PUT/v+2", "GET/a"]),
        case("tag", "(a|aa|ab|abb)b[0-9]+", True, [
            "", "a", "aaa", "aab", "ab1", "abb1", "abbb1", "aaaaab5", "b5", "abc123", "😀abb3", "aabX", "aabb1",
            "aab０", "aabc1", "aaaa1", "xxab1/2", "abab42", "baab7", "zab2"]),
        case("deep", "(request|response)-[0-9]+", True, [
            "", "request-12", "request-0", "response-99", "request-3A", "reply-9", "Xrequest-55", "Request-11",
            "response-", "retry", "resp" * 40, "request-" * 16 + "1", "re" * 80, "response" * 10, "x" * 128,
            "request-A" * 8, "request-3" * 12, "a" * 80 + "response-99", "resp" * 25 + "request-0", "request-" + "3" * 72]),
        case("late", "service-number-prefix-[a-z]{1,3}a", False, ["service-number-prefix-" + suffix for suffix in (
            "", "a", "abc", "def", "dda", "xa", "aabc", "abcda", "a-a", "aa", "000", "~aa", "x", "Y",
            "aaaa", "aba", "cxa", "xyza", "zzzz", "字a")]),
        case("split", "(red|blue)-[0-9]+x", True, [
            "", "red", "blue", "blue-1x", "foo-blue-6", "red-32x", "red-３x", "RED-4", "ref", "red-", "blue-x",
            "blue-33", "xxx", "red-42x", "red-00", "red-xblue-1x", "blue🙂", "some red-2x issue", "yellow", "blue-599x"]),
        case("wrong-class", "[A-Za-z][A-Za-z0-9_]*", False, [
            "", "aa", "ABC", "9x", "Z", "T2", "_q", "a_b", "char-5", "z_y0", "a1b2", "A1", "🌐", "姓名", "name",
            "Name23", "SERVER", "$", "a a", "name\n"]),
    ]


def workloads(kind):
    if type(kind) is not int or kind not in (1, 2, 3, 4):
        raise ValueError("Invalid benchmark format")
    if kind == 4:
        return controls()
    if kind == 3:
        return timed_extra()
    return fixture() + (additional_cases() if kind == 2 else [])


def program(cases, reps=REPS):
    payload = json.dumps(cases, ensure_ascii=True, separators=(",", ":"))
    return TEMPLATE.read_text(encoding="utf-8").replace("__REPS__", str(reps)).replace("__PAYLOAD__", payload)


def project(path, packages, source, peer, library=None):
    consumer(path, library, packages, peer)
    if not peer:
        manifest = path / "moon.pkg"
        data = manifest.read_text(encoding="utf-8").replace(f'"{OWN}" @lib', f'"{OWN}/iregexp" @lib')
        if f'"{OWN}/iregexp" @lib' not in data:
            raise ValueError("Missing standalone import")
        manifest.write_text(data, encoding="utf-8")
    (path / "adapter.mbt").write_text(PEER_ADAPTER if peer else OWN_ADAPTER, encoding="utf-8")
    (path / "main.mbt").write_text(source, encoding="utf-8")


def commands(out, target, delta=False):
    if delta:
        commands = {}
        for arm in ("old", "new"):
            binary = build(out / arm, target, "four-target-warm")
            commands[arm] = ["env", "REUSE=0", *binary]
            commands[arm + "-reuse"] = ["env", "REUSE=1", *binary]
        return commands
    own = build(out / "own", target, "four-target-warm")
    peer = build(out / "peer", target, "four-target-warm")
    return {arm: ["env", "REUSE=1" if arm == "reuse" else "REUSE=0", *(peer if arm == "peer" else own)]
            for arm in MODES}


def positions(phase, group, delta=False):
    labels = dict(zip(ARMS, CHANGES if delta else MODES, strict=True))
    return [labels[k] for k in order(phase, group)]


def digest(data):
    return hashlib.sha256(data.encode("utf-8")).hexdigest()


def fingerprint(cases):
    return [digest(s) for s in (program(cases), OWN_ADAPTER, PEER_ADAPTER)]


def evaluate(groups, cases, targets, delta=False):
    """Validate each scheduled observation before reducing any timings."""
    if not (targets == list(TARGETS) or targets in [[t] for t in TARGETS]):
        raise ValueError("Invalid target list")
    if len(groups) != len(targets) * len(cases) * 20:
        raise ValueError("Incomplete run")
    table = {}
    i = 0
    for target in targets:
        by_case = {name: [[], []] for name, *_ in cases}
        for phase in range(2):
            for name, _, _, _, flags in cases:
                for group in range(10):
                    record = groups[i]
                    i += 1
                    if (type(record) is not list or len(record) != 5
                            or record[:4] != [target, name, phase, group]
                            or any(type(x) is not int for x in record[2:4])):
                        raise ValueError("Invalid schedule")
                    row = record[4]
                    if type(row) is not dict or list(row) != positions(phase, group, delta):
                        raise ValueError("Unexpected order or missing arm")
                    for values in row.values():
                        if (type(values) is not list or len(values) != 6
                                or values[:2] != [REPS, sum(flags) * REPS]
                                or any(type(v) is not int for v in (values[0], values[1], values[5]))
                                or not all(type(v) in (float, int) and math.isfinite(v) and v > 0
                                           for v in values)):
                            raise ValueError("Invalid counts or timing")
                    by_case[name][phase].append(row)
        for name, phases in by_case.items():
            table[target, name] = result(phases, delta)
    return table


def result(phases, delta=False):
    def pair(a, b):
        return [compare(rows, a, b) for rows in phases]

    def wins(data):
        return all(r >= 1.05 and w >= 8 for r, w in data)

    def assess(a, b):
        left, right = pair(a, b), pair(b, a)
        return {"ratio": left, "winner": b if wins(left) else a if wins(right) else "-"}

    if delta:
        data = {"old/new": assess("old", "new"), "old-reuse/new-reuse": assess("old-reuse", "new-reuse")}
    else:
        aa = pair("direct", "twin")
        data = {"peer/direct": assess("peer", "direct"), "direct/reuse": assess("direct", "reuse"),
                "aa": aa, "flag": any(r < 0.9 or r > 1.1 for r, _ in aa)}
    for field, index in (("us", 2), ("rss_kib", 5)):
        data[field] = {arm: median(g[arm][index] for phase in phases for g in phase)
                       for arm in (CHANGES if delta else MODES)}
    return data


def library_id(revision):
    # The replay may live in a later documentation commit. Identify the
    # standalone source by raw Git blobs, excluding tests and unused packages.
    if not re.fullmatch(r"HEAD|[0-9a-f]{7,40}", revision):
        raise ValueError("Expected HEAD or a Git revision")
    inputs = {name: sha for name, sha in source_hashes(revision).items()
              if name == "moon.mod" or name.startswith("iregexp/")}
    if not {"moon.mod", "iregexp/moon.pkg", "iregexp/nfa.mbt"} <= inputs.keys():
        raise ValueError("Missing I-Regexp source")
    return "sha256:" + digest(json.dumps(inputs, sort_keys=True, separators=(",", ":")))


def versions(revision, delta=False, baseline=None):
    if revision == LOCK[OWN][0] and not delta:
        return {key: list(v) for key, v in LOCK.items()}
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", revision):
        raise ValueError("Invalid source revision")
    if baseline is not None:
        if not delta or not re.fullmatch(r"sha256:[0-9a-f]{64}", baseline):
            raise ValueError("Invalid baseline revision")
        if baseline == revision:
            raise ValueError("Baseline and candidate have identical I-Regexp inputs")
        return {"old": baseline, "new": revision}
    # In the release-vs-source comparison both consumers import only /iregexp.
    if delta:
        return {OWN: list(LOCK[OWN])}
    return {key: list(v) for key, v in LOCK.items() if key != OWN}


def native_objects(out, delta):
    sides = ("old", "new") if delta else ("own", "peer")
    return {side: sha(artifact(out / side / "_build/native/release/build", "four-target-warm.o"))
            for side in sides}


def validated(path, revision=None, check_baseline=None):
    if path.name in ARCHIVES:
        if path.stat().st_size > 2_000_000 or hashlib.sha256(path.read_bytes()).hexdigest() != ARCHIVES[path.name]:
            raise ValueError(f"Changed reference archive: {path.name}")
    with gzip.open(path, "rb") as f:
        raw = f.read(2_000_001)
    if len(raw) > 2_000_000:
        raise ValueError("Unexpected archive size")
    data = read_json(raw)
    if revision is not None and data["library"] != library_id(revision):
        raise ValueError("Different standalone I-Regexp build inputs")
    kind = data["format"]
    cases = workloads(kind)
    delta = kind in (2, 4)
    baseline = data["versions"]["old"] if kind == 4 else None
    if check_baseline is not None and baseline != library_id(check_baseline):
        raise ValueError("Different standalone I-Regexp baseline inputs")
    if ((kind == 4 and not isinstance(baseline, str))
            or (kind == 3 and data["library"] == LOCK[OWN][0])
            or data["fingerprint"] != fingerprint(cases)
            or data["versions"] != versions(data["library"], delta, baseline)):
        raise ValueError("Changed benchmark sources or packages")
    table = evaluate(data["groups"], cases, data["targets"], delta)
    # Earlier formats predate the Native object probe. New controls need
    # both hashes even for a local replay before the archive is published.
    if "native_objects" in data or (kind == 4 and "native" in data["targets"]):
        objects = data.get("native_objects")
        if ("native" not in data["targets"] or not isinstance(objects, dict)
                or set(objects) != ({"old", "new"} if delta else {"own", "peer"})
                or any(not re.fullmatch(r"[0-9a-f]{64}", h) for h in objects.values())):
            raise ValueError("Missing or invalid Native object digests")
    return data, table


def replay(path, revision=None, check_baseline=None):
    data, table = validated(path, revision, check_baseline)
    delta = data["format"] in (2, 4)
    if path.name in ARCHIVES:
        print("Verified SHA-256", path.name, ARCHIVES[path.name])
    print("I-Regexp", data["library"], data["sdk"], data["node"], data["machine"], "CPU", data["cpu"])
    if data["format"] == 4:
        print("Baseline", data["versions"]["old"])
    print("A/B = time ratio (groups where B was strictly faster). Winner requires both rounds.")
    for (target, case), cell in table.items():
        def render(key):
            item = cell[key]
            return "/".join(f"{r:.3f}({w})" for r, w in item["ratio"]) + " " + item["winner"]
        labels = ("old/new", "old-reuse/new-reuse") if delta else ("peer/direct", "direct/reuse")
        times = " ".join(f"{arm}={us:.3f}" for arm, us in cell["us"].items())
        print(target, case, *(f"{key} {render(key)}" for key in labels),
              "A/A!" if cell.get("flag") else "", "us/batch", times)
    print("processes", len(data["groups"]) * 4, "cells", len(table),
          "" if delta else f"A/A flags {sum(s['flag'] for s in table.values())}")
    return table


def run(args):
    if sys.platform != "linux":
        raise ValueError("Timing requires Linux")
    cpus = os.sched_getaffinity(0)
    cpu = min(cpus) if args.cpu is None else args.cpu
    if cpu not in cpus:
        raise ValueError("Select an available CPU with --cpu")
    out = fresh(args.out)
    kind = 4 if args.controls else 3 if args.extra else 2 if args.delta else 1
    cases = workloads(kind)
    targets = list(TARGETS) if args.target == "all" else [args.target]
    delta = kind in (2, 4)
    baseline, before = None, None
    if args.controls:
        baseline = library_id(args.controls)
        before = out / "baseline"
        export_source(args.controls, before)
        packages = {}
    else:
        packages = archives(out, args.offline, include_own=not args.local, include_peer=not delta)
    revision, library = LOCK[OWN][0], None
    if args.local or delta:
        revision, library = committed(), out / "source"
        export_source(revision, library)
        revision = library_id(revision)
    dependencies = versions(revision, delta, baseline)
    source = program(cases)
    if delta:
        project(out / "old", packages, source, False, before)
        project(out / "new", packages, source, False, library)
    else:
        project(out / "own", packages, source, False, library)
        project(out / "peer", packages, source, True)
    data = dict(format=kind, fingerprint=fingerprint(cases),
                versions=dependencies, library=revision,
                sdk=subprocess.check_output(["moon", "version"], text=True).strip(),
                node=subprocess.check_output(["node", "--version"], text=True).strip(),
                machine=platform.machine(), cpu=cpu, targets=targets, groups=[])
    for target in targets:
        cmd = commands(out, target, delta)
        if target == "native":
            data["native_objects"] = native_objects(out, delta)
        for phase in range(2):
            for name, _, _, _, expected in cases:
                for group in range(10):
                    row = {arm: measure(cmd[arm], name, REPS, sum(expected), cpu)
                           for arm in positions(phase, group, delta)}
                    data["groups"].append([target, name, phase, group, row])
                print("measured", target, phase + 1, name, flush=True)
        if target == "native" and data["native_objects"] != native_objects(out, delta):
            raise ValueError("Native object changed during measurement")
    path = out / "timings.json.gz"
    with path.open("xb") as f:
        f.write(gzip.compress(json.dumps(data, separators=(",", ":")).encode(), mtime=0))
    replay(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--out", type=Path, help="A fresh directory outside the repository")
    group.add_argument("--replay", type=Path, help="Recompute ratios from timings.json.gz")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--local", action="store_true", help="Compare committed HEAD with MoonJSON")
    mode.add_argument("--delta", action="store_true", help="Compare HEAD with 0.3.3 on nine workloads")
    mode.add_argument("--extra", action="store_true", help="Compare HEAD with MoonJSON on four additional workloads")
    mode.add_argument("--controls", metavar="COMMIT", help="Compare HEAD with a prior Git revision on nine controls")
    parser.add_argument("--offline", action="store_true", help="Use cached packages")
    parser.add_argument("--target", choices=(*TARGETS, "all"), default="js")
    parser.add_argument("--cpu", type=int, help="An allowed CPU, default to the first available")
    parser.add_argument("--check-source", metavar="COMMIT", help="Compare replay inputs with a Git revision")
    parser.add_argument("--check-baseline", metavar="COMMIT", help="Verify the old Git inputs on a controls replay")
    args = parser.parse_args()
    if (args.check_source or args.check_baseline) and not args.replay:
        parser.error("Source checks require --replay")
    if args.controls is not None and not args.controls:
        parser.error("--controls requires a Git revision")
    if args.extra:
        args.local = True
    if args.replay and (args.delta or args.local or args.controls):
        parser.error("The replay file determines the comparison")
    if args.replay:
        replay(args.replay, args.check_source, args.check_baseline)
    else:
        run(args)


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="backslashreplace")
    try:
        main()
    except (OSError, TypeError, ValueError, KeyError, OverflowError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"I-Regexp benchmark failed: {error}")
