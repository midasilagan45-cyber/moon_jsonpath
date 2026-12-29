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

from bench_filters import ARMS, committed, consumer, measure, order, source as export_source
from json_value_equal import read_json
from report_scenarios import compare, source_hashes
from bench_support import ROOT, OWN, LOCK, archives, build, fresh

TARGETS = ("js", "wasm", "wasm-gc", "native")
MODES = ("direct", "twin", "reuse", "peer")
CHANGES = ("old", "old-reuse", "new", "new-reuse")
REPS = 4000
ARCHIVES = {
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
    """Five disjoint workloads. The last two require the general NFA."""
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


def versions(revision, delta=False):
    if revision == LOCK[OWN][0] and not delta:
        return {key: list(v) for key, v in LOCK.items()}
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", revision):
        raise ValueError("Invalid source revision")
    # In the release-vs-source comparison both consumers import only /iregexp.
    if delta:
        return {OWN: list(LOCK[OWN])}
    return {key: list(v) for key, v in LOCK.items() if key != OWN}


def replay(path, revision=None):
    if path.name in ARCHIVES:
        if path.stat().st_size > 2_000_000 or hashlib.sha256(path.read_bytes()).hexdigest() != ARCHIVES[path.name]:
            raise ValueError(f"Changed reference archive: {path.name}")
        print("Verified SHA-256", path.name, ARCHIVES[path.name])
    with gzip.open(path, "rb") as f:
        raw = f.read(2_000_001)
    if len(raw) > 2_000_000:
        raise ValueError("Unexpected archive size")
    data = read_json(raw)
    if revision is not None and data["library"] != library_id(revision):
        raise ValueError("Different standalone I-Regexp build inputs")
    delta = data["format"] == 2
    extra = data["format"] == 3
    cases = timed_extra() if extra else fixture() + (additional_cases() if delta else [])
    if (type(data["format"]) is not int or data["format"] not in (1, 2, 3)
            or (extra and data["library"] == LOCK[OWN][0])
            or data["fingerprint"] != fingerprint(cases)
            or data["versions"] != versions(data["library"], delta)):
        raise ValueError("Changed benchmark sources or packages")
    table = evaluate(data["groups"], cases, data["targets"], delta)
    print("I-Regexp", data["library"], data["sdk"], data["node"], data["machine"], "CPU", data["cpu"])
    print("列 A/B 表示用时比。括号内为每轮 B 严格更快的组数，末列给出两轮判定。")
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
    cases = timed_extra() if args.extra else fixture() + (additional_cases() if args.delta else [])
    targets = list(TARGETS) if args.target == "all" else [args.target]
    packages = archives(out, args.offline, include_own=not args.local, include_peer=not args.delta)
    revision, library = LOCK[OWN][0], None
    if args.local or args.delta:
        revision, library = committed(), out / "source"
        export_source(revision, library)
        revision = library_id(revision)
    source = program(cases)
    if args.delta:
        project(out / "old", packages, source, False)
        project(out / "new", packages, source, False, library)
    else:
        project(out / "own", packages, source, False, library)
        project(out / "peer", packages, source, True)
    data = dict(format=3 if args.extra else 2 if args.delta else 1, fingerprint=fingerprint(cases),
                versions=versions(revision, args.delta), library=revision,
                sdk=subprocess.check_output(["moon", "version"], text=True).strip(),
                node=subprocess.check_output(["node", "--version"], text=True).strip(),
                machine=platform.machine(), cpu=cpu, targets=targets, groups=[])
    for target in targets:
        cmd = commands(out, target, args.delta)
        for phase in range(2):
            for name, _, _, _, expected in cases:
                for group in range(10):
                    row = {arm: measure(cmd[arm], name, REPS, sum(expected), cpu)
                           for arm in positions(phase, group, args.delta)}
                    data["groups"].append([target, name, phase, group, row])
                print("measured", target, phase + 1, name, flush=True)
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
    parser.add_argument("--offline", action="store_true", help="Use cached packages")
    parser.add_argument("--target", choices=(*TARGETS, "all"), default="js")
    parser.add_argument("--cpu", type=int, help="An allowed CPU, default to the first available")
    parser.add_argument("--check-source", metavar="COMMIT", help="Compare replay inputs with a Git revision")
    args = parser.parse_args()
    if args.check_source and not args.replay:
        parser.error("--check-source requires --replay")
    if args.extra:
        args.local = True
    if args.replay and (args.delta or args.local):
        parser.error("The replay file determines the comparison")
    if args.replay:
        replay(args.replay, args.check_source)
    else:
        run(args)


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="backslashreplace")
    try:
        main()
    except (OSError, TypeError, ValueError, KeyError, OverflowError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"I-Regexp benchmark failed: {error}")
