#!/usr/bin/env python3
"""Compare actual I-Regexp results before timing. No external Python packages."""
import argparse
import hashlib
import json
import os
import re
from pathlib import Path
import subprocess
import sys

from bench_filters import committed, source
from bench_iregexp import (OWN_ADAPTER, PEER_ADAPTER, TARGETS, additional_cases, controls,
                           fixture, library_id, project)
from bench_support import LOCK, OWN, PEER, ROOT, archives, build, fresh
from json_value_equal import read_json

REFERENCE = ROOT / "docs/iregexp-results.json"
REFERENCE_SHA256 = "e9b28490321717efef482aaedf1cf7ef6b998bd6e14ee89ab3ac9ddd53916ec5"
EXTENDED_REFERENCE = ROOT / "docs/iregexp-extended-results.json"
EXTENDED_SHA256 = "4dcb3b948a3356ba5915e209a5efb3e93651e996a46dd29dc8011f1876069079"
ADAPTER_HASHES = [
    "35122f6eb8abc8b01beb8fe3d8bbbb07f6baae84bd92988ef932c6c5ab0175f5",
    "d50cf3e5a3dbffab95f9dc0b809c613ac0032e7151f66d3ff9aa9c5399b8651f",
]

# The direct peer API can reject an otherwise valid expression. Keep a
# third outcome for the expanded corpus. Never time that case or turn an
# error into a false negative. The original replay stays byte-compatible.
ERROR_ADAPTER = """///|
fn projection(pattern : String, find : Bool) -> (String) -> String {
  fn(text) {
    let yes = try {
      if find { @lib.finds(pattern[:], text[:]) } else { @lib.matches(pattern[:], text[:]) }
    } catch {
      _ => return "E"
    }
    if yes { "1" } else { "0" }
  }
}
"""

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
      flags += __OUTCOME__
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


def ascii_case(name, pattern, search, texts):
    # These particular rules use the same ASCII subset in I-Regexp and Python.
    expr = re.compile(pattern, re.ASCII)
    check = expr.search if search else expr.fullmatch
    return [name, pattern, search, texts, [bool(check(text)) for text in texts]]


def segmented_cases():
    """Separated repeats, including the original split control."""
    return [next(row for row in controls() if row[0] == "split"),
            ascii_case("route", "(GET|POST|PUT) /v[0-9]+/items", True, [
                "", "GET /v1/items", "PUT /v/items", "GET /v1/items/42", "POST /v40/items?limit=10",
                "GET /v２/items", "POST /v2/item", "GET /v0/items", "PUT /v17/items", "PUT /v3//items",
                "XGET /v2/items", "中 GET /v1/items", "POST /v3/users GET /v2/items", "get /v2/items",
                "GET /v2/items\r\n", "🌍 PUT /v1", "GET /v" + "0" * 100 + "/item",
                "POST /v" + "1" * 100 + "/items", "POST /v4/ITEMS", "PUT /v3/" * 12]),
            ascii_case("ticket", "ID:[0-9]{2,}/[a-z]{2,4}", False, [
                "", "ID:0/en", "ID:10/ok", "ID:001/abc", "ID:42/a", "ID:13/live", "ID:45/ready",
                "ID:12/AA", "ID:２２/id", "ID:02/🛰", "ID:00/ok\n", "ID:123/yes", " ID:00/aa",
                "ID:00/aa ", "ID:00/", "ID:55/de", "ID:" + "5" * 96 + "/cn", "ID:" + "0" * 96 + "/x",
                "ID:77/abcd", "ID:00/ab/cd"]),
            ascii_case("batch", "[A-Z]{2}-[0-9]*[a-b]", False, [
                "", "AB-a", "AZ-b", "ZZ-", "AB-0b", "xy-22a", "AC-9c", "AA-123a", "AZ-421",
                "AD-１a", "XX-56a\r", "CD-003b", "🌙AB-2a", "Q-0a", "AZ--a", "CZ-123b", "XA-0aa",
                "ZA-" + "2" * 96 + "a", "AB-" + "3" * 96 + "z", "WX-01b"])]


def study(extended):
    base = fixture() + additional_cases()
    extra = probes()
    if extended:
        segments = segmented_cases()
        base += segments
        texts = ["", "a", "aa", "aaa", "aaaa", "aaaaa", "aa\n", "ａａ"]
        for label, rule in [("open", "a{2,}"), ("closed", "a{2,4}"), ("exact", "a{2}"), ("plus", "aa+")]:
            extra.append(ascii_case(label, rule, False, texts))
        tickets = next(row for row in segments if row[0] == "ticket")
        extra.append(ascii_case("expanded", "ID:[0-9][0-9]+/[a-z]{2,4}", False, tickets[3]))
    return base, base + extra


def encode(cases, error_bits=False):
    data = [[pattern, find, texts] for _, pattern, find, texts, _ in cases]
    outcome = 'apply(s)' if error_bits else 'if apply(s) { "1" } else { "0" }'
    template = TEMPLATE.replace("__OUTCOME__", outcome)
    return template.replace("__INPUT__", json.dumps(data, ensure_ascii=True, separators=(",", ":")))


def expected(cases):
    return ["".join("1" if value else "0" for value in flags) for *_, flags in cases]


def decode(rows, cases, error_bits=False):
    alphabet = {"0", "1", "E"} if error_bits else {"0", "1"}
    if not isinstance(rows, list) or len(rows) != len(cases):
        raise ValueError("Unexpected number of result rows")
    for bits, (name, _, _, texts, flags) in zip(rows, cases, strict=True):
        if not isinstance(bits, str) or len(bits) != len(texts) or len(bits) != len(flags) or set(bits) - alphabet:
            raise ValueError(f"Invalid result for {name}")
    return rows


def counts(rows, want):
    return [sum(x == y for x, y in zip(a, b, strict=True)) for a, b in zip(rows, want, strict=True)]


def inputs(cases):
    return hashlib.sha256(json.dumps(cases, separators=(",", ":")).encode()).hexdigest()


def metadata(cases, extended=False):
    meta = {
        "format": 1, "cases_sha256": inputs(cases), "program_sha256": hashlib.sha256(encode(cases).encode()).hexdigest(),
        "registry": {name: list(value) for name, value in LOCK.items()},
        "order": [row[0] for row in cases],
    }
    if extended:
        meta.update(format=2, peer_program_sha256=hashlib.sha256(encode(cases, True).encode()).hexdigest(),
                    error_adapter_sha256=hashlib.sha256(ERROR_ADAPTER.encode()).hexdigest())
    return meta


def assess(report, details=False, extended=False):
    base, cases = study(extended)
    for k, value in metadata(cases, extended).items():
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
            rows = decode(raw, cases, extended and arm == "peer")
            matches = counts(rows, want)
            print(f"  {arm}: {sum(matches[:first])}/{total}", end="")
            if extended and arm == "peer":
                print("  returned errors:", sum(row.count("E") for row in rows[:first]), end="")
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


def reference(revision=None, extended=False):
    # Normalize Git checkout line endings, not the contents of any observation.
    path = EXTENDED_REFERENCE if extended else REFERENCE
    raw = path.read_bytes().replace(b"\r\n", b"\n")
    if hashlib.sha256(raw).hexdigest() != (EXTENDED_SHA256 if extended else REFERENCE_SHA256):
        raise ValueError("Changed reference observations")
    if [hashlib.sha256(src.encode()).hexdigest() for src in (OWN_ADAPTER, PEER_ADAPTER)] != ADAPTER_HASHES:
        raise ValueError("Changed reference adapters")
    data = read_json(raw)
    if revision is not None and data["library"] != library_id(revision):
        raise ValueError("Different standalone I-Regexp build inputs")
    if list(data["results"]) != list(TARGETS):
        raise ValueError("Reference must cover all targets")
    return data


def run(out, target, offline, extended=False):
    _, cases = study(extended)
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
        record_errors = extended and name == "peer"
        project(out / name, selected, encode(cases, record_errors), name == "peer",
                out / "source" if name == "git" else None)
        if record_errors:
            (out / name / "adapter.mbt").write_text(ERROR_ADAPTER, encoding="utf-8")
        path = out / name / "moon.pkg"
        text = path.read_text(encoding="utf-8")
        text = text.replace('  "moonbitlang/core/bench",\n', "")
        if name == "peer":
            text = text.replace('  "moonbitlang/core/env",\n', "")
        path.write_text(text, encoding="utf-8")
    data = dict(metadata(cases, extended), library=library_id(revision),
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
                outputs[arm] = decode(process.stdout.decode("ascii").splitlines(), cases, extended and arm == "peer")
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
    parser.add_argument("--extended", action="store_true", help="Include separated repeats and record peer errors as E")
    parser.add_argument("--details", action="store_true", help="Print mismatched inputs")
    parser.add_argument("--check-source", metavar="COMMIT", help="Verify the Git library fingerprint on replay")
    args = parser.parse_args()
    if args.check_source and not args.replay:
        parser.error("--check-source requires --replay")
    if args.replay:
        if args.offline or args.target != "all":
            parser.error("Use --offline or --target only for a new run")
        data = reference(args.check_source, args.extended)
    else:
        data = run(fresh(args.out), args.target, args.offline, args.extended)
    assess(data, args.details, args.extended)


if __name__ == "__main__":
    # Windows pipes may use GBK. Preserve every unencodable code point.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="backslashreplace")
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"I-Regexp comparison failed: {error}")
