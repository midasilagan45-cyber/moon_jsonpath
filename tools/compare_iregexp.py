#!/usr/bin/env python3
"""Compare actual I-Regexp results before timing. No external Python packages."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

from bench_filters import committed, source
from bench_iregexp import OWN_ADAPTER, PEER_ADAPTER, TARGETS, additional_cases, fixture, library_id, project
from bench_support import LOCK, OWN, PEER, ROOT, archives, build, fresh
from json_value_equal import read_json

REFERENCE = ROOT / "docs/iregexp-results.json"
REFERENCE_SHA256 = "e9b28490321717efef482aaedf1cf7ef6b998bd6e14ee89ab3ac9ddd53916ec5"
ADAPTER_HASHES = [
    "35122f6eb8abc8b01beb8fe3d8bbbb07f6baae84bd92988ef932c6c5ab0175f5",
    "d50cf3e5a3dbffab95f9dc0b809c613ac0032e7151f66d3ff9aa9c5399b8651f",
]

# This is a separate correctness consumer. No expected flags enter either binary.
TEMPLATE = """///|
fn main {
  let input =
    #|__INPUT__
  guard (try! @json.parse(input)) is Json::Array(cases) else { abort("cases") }
  for item in cases {
    guard item is Json::Array([
      Json::String(pattern), find, Json::Array(texts),
    ]) else { abort("case") }
    guard find == Json::boolean(true) || find == Json::boolean(false) else { abort("mode") }
    let apply = projection(pattern, find == Json::boolean(true))
    let mut flags = ""
    for text in texts {
      guard text is Json::String(s) else { abort("text") }
      flags += if apply(s) { "1" } else { "0" }
    }
    println(flags)
  }
}
"""


def probes():
    """Explain one observed mismatch. These cases never count as benchmark wins."""
    rows = []
    for c in "a吉𠮷🌐𐐀":
        texts = [c, c + "x", "!" + c, "", "x", c + "\n"]
        prefix = f"U+{ord(c):04X}"
        for name, pattern, find, want in [
            ("literal", c, False, [s == c for s in texts]),
            ("contains", c, True, [c in s for s in texts]),
            ("one", ".", False, [len(s) == 1 and s not in "\n\r" for s in texts]),
            ("suffix", c + ".+", False,
             [s.startswith(c) and len(s) > 1 and "\n" not in s and "\r" not in s for s in texts]),
        ]:
            rows.append([prefix + "-" + name, pattern, find, texts, want])
    return rows


def encode(cases):
    data = [[pattern, find, texts] for _, pattern, find, texts, _ in cases]
    return TEMPLATE.replace("__INPUT__", json.dumps(data, ensure_ascii=True, separators=(",", ":")))


def expected(cases):
    return ["".join("1" if value else "0" for value in flags) for *_, flags in cases]


def decode(rows, cases):
    if not isinstance(rows, list) or len(rows) != len(cases):
        raise ValueError("Unexpected number of result rows")
    for bits, (name, _, _, texts, flags) in zip(rows, cases, strict=True):
        if not isinstance(bits, str) or len(bits) != len(texts) or len(bits) != len(flags) or set(bits) - {"0", "1"}:
            raise ValueError(f"Invalid result for {name}")
    return rows


def counts(rows, want):
    return [sum(x == y for x, y in zip(a, b, strict=True)) for a, b in zip(rows, want, strict=True)]


def inputs(cases):
    return hashlib.sha256(json.dumps(cases, separators=(",", ":")).encode()).hexdigest()


def metadata(cases):
    return {
        "format": 1, "cases_sha256": inputs(cases), "program_sha256": hashlib.sha256(encode(cases).encode()).hexdigest(),
        "registry": {name: list(value) for name, value in LOCK.items()},
        "order": [row[0] for row in cases],
    }


def assess(report, details=False):
    base = fixture() + additional_cases()
    cases = base + probes()
    for k, value in metadata(cases).items():
        if report[k] != value or type(report[k]) is not type(value):
            raise ValueError(f"Changed {k}")
    if not isinstance(report["results"], dict):
        raise ValueError("Malformed results")
    targets = list(report["results"])
    if targets != list(TARGETS) and targets not in [[t] for t in TARGETS]:
        raise ValueError("Invalid target list")
    want = expected(cases)
    first = len(base)
    total = sum(len(row) for row in want[:first])
    print("SDK", report["sdk"], "Node", report["node"], "Git inputs", report["library"])
    print("Fixed cases per backend", total, "and separate probes", sum(len(row) for row in want[first:]))
    print("Packages", OWN, LOCK[OWN][0], PEER, LOCK[PEER][0])
    good = True
    for target, outputs in report["results"].items():
        if not isinstance(outputs, dict) or list(outputs) != ["release", "release-reuse", "git", "git-reuse", "peer"]:
            raise ValueError("Missing or reordered results")
        print(target)
        for arm, raw in outputs.items():
            rows = decode(raw, cases)
            matches = counts(rows, want)
            print(f"  {arm}: {sum(matches[:first])}/{total}", end="")
            if rows != want:
                if arm != "peer":
                    good = False
                print("  per-workload differences", end="")
                for i in range(first):
                    if rows[i] != want[i]:
                        print(f" {cases[i][0]}={len(want[i])-matches[i]}", end="")
            print("  separate probes:", sum(len(s) for s in want[first:]) - sum(matches[first:]), "differences")
            if details:
                for (label, pattern, _, texts, _), correct, bits in zip(cases, want, rows, strict=True):
                    for text, exp, actual in zip(texts, correct, bits, strict=True):
                        if exp != actual:
                            print(f"    {label} {pattern!r} {text!r} expected={exp} actual={actual}")
    if not good:
        raise ValueError("Local or published jsonpath disagrees with fixed expectations")


def reference(revision=None):
    # Normalize Git checkout line endings, not the contents of any observation.
    raw = REFERENCE.read_bytes().replace(b"\r\n", b"\n")
    if hashlib.sha256(raw).hexdigest() != REFERENCE_SHA256:
        raise ValueError("Changed reference observations")
    if [hashlib.sha256(src.encode()).hexdigest() for src in (OWN_ADAPTER, PEER_ADAPTER)] != ADAPTER_HASHES:
        raise ValueError("Changed reference adapters")
    data = read_json(raw)
    if revision is not None and data["library"] != library_id(revision):
        raise ValueError("Different standalone I-Regexp build inputs")
    if list(data["results"]) != list(TARGETS):
        raise ValueError("Reference must cover all targets")
    return data


def run(out, target, offline):
    base = fixture() + additional_cases()
    cases = base + probes()
    revision = committed()
    packages = archives(out, offline, include_own=True)
    source(revision, out / "source")
    for name in ("release", "git", "peer"):
        # Keep each program on its own dependency graph.
        if name == "git":
            selected = {}
        elif name == "release":
            selected = {OWN: packages[OWN]}
        else:
            selected = {k: v for k, v in packages.items() if k != OWN}
        project(out / name, selected, encode(cases), name == "peer", out / "source" if name == "git" else None)
        path = out / name / "moon.pkg"
        text = path.read_text(encoding="utf-8")
        text = text.replace('  "moonbitlang/core/bench",\n', "")
        if name == "peer":
            text = text.replace('  "moonbitlang/core/env",\n', "")
        path.write_text(text, encoding="utf-8")
    data = dict(metadata(cases), library=library_id(revision),
                sdk=subprocess.check_output(["moon", "version"], text=True).strip(),
                node=subprocess.check_output(["node", "--version"], text=True).strip() if target in ("js", "all") else "-",
                results={})
    for t in TARGETS if target == "all" else [target]:
        outputs = {}
        for name in ("release", "git", "peer"):
            cmd = build(out / name, t, "four-target-warm")
            for reuse in (False, True) if name != "peer" else [False]:
                arm = name + ("-reuse" if reuse else "")
                process = subprocess.run(cmd, env={**os.environ, "REUSE": str(int(reuse))},
                                         capture_output=True, timeout=60, check=True)
                if process.stderr:
                    raise RuntimeError(process.stderr[:1024].decode(errors="replace"))
                outputs[arm] = decode(process.stdout.decode("ascii").splitlines(), cases)
        data["results"][t] = outputs
    path = out / "results.json"
    with path.open("x", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")
    return read_json(path.read_bytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--out", type=Path, help="New directory outside this repository")
    group.add_argument("--replay", action="store_true", help="Check the published observation file, no SDK required")
    parser.add_argument("--target", default="all", choices=(*TARGETS, "all"))
    parser.add_argument("--offline", action="store_true", help="Require cached packages")
    parser.add_argument("--details", action="store_true", help="Print mismatched inputs")
    parser.add_argument("--check-source", metavar="COMMIT", help="Verify the Git library fingerprint on replay")
    args = parser.parse_args()
    if args.check_source and not args.replay:
        parser.error("--check-source requires --replay")
    if args.replay:
        if args.offline or args.target != "all":
            parser.error("Use --offline or --target only for a new run")
        data = reference(args.check_source)
    else:
        data = run(fresh(args.out), args.target, args.offline)
    assess(data, args.details)


if __name__ == "__main__":
    # Windows pipes may use GBK. Preserve every unencodable code point.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="backslashreplace")
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"I-Regexp comparison failed: {error}")
