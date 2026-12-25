#!/usr/bin/env python3
"""Compare public normalized-path APIs on two committed revisions of this checkout.

Local-only; needs the MoonBit SDK, Python and Node. For stable Linux timing:
taskset -c 3 python3 tools/benchmark_normalized_paths.py --base 8385bbe --out /tmp/path-comparison
The output directory must not exist. Build logs, exact source, raw samples and all
medians (including losses) are kept there. An ordinary run uses seven AB/BA pairs.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import statistics
import subprocess

from make_normalized_path_holdout import member, path, quote
from verify_acceptance import git, snapshot

CASES = [
    ("short", ["name"], 500000), ("ordinary", ["services", 12, "deploymentName"], 240000),
    ("long_ascii", ["deployment_column_name_" * 40], 7000), ("astral", ["分類🙂🧪" * 100], 12000),
    ("escape_edges", ["'" + "a" * 300 + "\\" + "b" * 300 + "\x03"], 9000),
    ("control_dense", ["".join(map(chr, range(32))) * 12], 7000),
    ("backslash_dense", ["\\" * 300], 18000), ("indexes", [1, 16, 97, 123, 0, 2], 250000),
    ("depth16", ["cart", 0] * 8, 75000),
]


def bench_source():
    lines = r'''///|
let sink : @bench.Bench = @bench.Bench()
///|
fn run(label : String, p : @jp.NormalizedPath, expected : String, n : Int) -> Unit {
  guard p.to_string() == expected else { abort("benchmark oracle differs: " + label) }
  let warm = if n < 1000 { n } else { n / 8 }
  for i in 0..<warm { sink.keep(p.to_string().length() + (i & 3)) }
  let ts = @bench.monotonic_clock_start()
  let mut sum = 0L
  for _ in 0..<n { let s = p.to_string(); sum += s.length().to_int64(); sink.keep(s) }
  let elapsed = @bench.monotonic_clock_end(ts)
  guard sum == expected.length().to_int64() * n.to_int64() else { abort("benchmark checksum") }
  println("\{label} \{n} \{sum} \{elapsed}")
}
///|
fn main {'''.splitlines()
    for label, parts, n in CASES:
        p = "let p = @jp.NormalizedPath::root()" + "".join(
            ".push_name(" + quote(s) + ")" if isinstance(s, str) else f".push_index({s})" for s in parts)
        lines.extend(["  {", "    " + p, f'    run("{label}",p,{quote(path(parts))},{n})', "  }"])
    key = "deployment_field_" * 12 + "🙂region"
    doc = quote(json.dumps([{key: i} for i in range(64)], ensure_ascii=False, separators=(",", ":")))
    lines.extend(["  {", f"    let doc = @json.parse({doc})", f"    let q = @jp.parse({quote('$[*]' + member(key))})",
                  "    let registry = @jp.FuncRegistry::default()", f"    let expected0 = {quote(path([0, key]))}",
                  f"    let expected63 = {quote(path([63, key]))}"])
    lines.extend(r'''    let probe = q.eval_paths(doc,registry~)
    guard probe.length() == 64 && probe[0] == expected0 && probe[63] == expected63 else { abort("eval_paths oracle") }
    for _ in 0..<40 { sink.keep(q.eval_paths(doc,registry~)) }
    let ts = @bench.monotonic_clock_start()
    let mut sum = 0L
    for _ in 0..<450 { let paths = q.eval_paths(doc,registry~); sum += paths.length().to_int64(); sink.keep(paths) }
    let elapsed = @bench.monotonic_clock_end(ts)
    guard sum == 28800L else { abort("eval paths checksum") }
    println("eval_paths64 450 \{sum} \{elapsed}")
  }
}'''.splitlines())
    return "\n".join(lines) + "\n"


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--base", required=True)
    p.add_argument("--candidate", default="HEAD")
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--rounds", type=int, default=7)
    a = p.parse_args()
    if not 1 <= a.rounds <= 99:
        p.error("--rounds must be between 1 and 99")
    repo = Path(__file__).resolve().parents[1]
    out = a.out.resolve()
    if out == repo or repo in out.parents:
        p.error("--out must be outside the checkout")
    out.mkdir(parents=True, exist_ok=False)
    moon, node = shutil.which("moon"), shutil.which("node")
    if not (moon and node):
        p.error("MoonBit SDK and Node must be on PATH")
    source = bench_source()
    package = 'import { "midasilagan45-cyber/jsonpath" @jp, "moonbitlang/core/bench", "moonbitlang/core/json", }\npkgtype(kind: "executable")\n'
    commands, refs = {}, {}
    for label, ref in (("baseline", a.base), ("candidate", a.candidate)):
        refs[label] = git(repo, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()
        tree = out / label
        snapshot(repo, tree, refs[label])
        d = tree / "cmd/auditbench"
        d.mkdir()
        (d / "moon.pkg").write_text(package, encoding="utf-8")
        (d / "main.mbt").write_text(source, encoding="utf-8")
        for target in ("js", "native"):
            with (out / f"build-{label}-{target}.log").open("wb") as f:
                subprocess.run([moon, "build", "--target", target, "--release", "--frozen", "-j", "1", "cmd/auditbench"],
                               cwd=tree, stdout=f, stderr=subprocess.STDOUT, check=True)
            binary = tree / f"_build/{target}/release/build/cmd/auditbench"
            commands[label, target] = ([node, str(binary / "auditbench.js")] if target == "js"
                                        else [str(binary / "auditbench.exe")])
    expected = [(k, n) for k, _, n in CASES] + [("eval_paths64", 450)]
    checks, times = {}, {}
    metadata = {"refs": refs, "source_sha256": hashlib.sha256(source.encode()).hexdigest(), "rounds": a.rounds}
    (out / "metadata.json").write_text(json.dumps(metadata, indent=2) + "\n")
    with (out / "samples.jsonl").open("w") as f:
        for target in ("js", "native"):
            for i in range(a.rounds):
                order = ("candidate", "baseline") if i % 2 else ("baseline", "candidate")
                for label in order:
                    raw = subprocess.check_output(commands[label, target], text=True).strip().splitlines()
                    if len(raw) != len(expected):
                        raise ValueError(f"missing timing result: {label} {target}")
                    for (name, n), line in zip(expected, raw):
                        case, reps, checksum, elapsed = line.split()
                        if case != name or int(reps) != n or float(elapsed) <= 0 or checks.setdefault(name, checksum) != checksum:
                            raise ValueError(f"invalid timing result: {line}")
                        f.write(json.dumps(dict(target=target, trial=i, variant=label, case=case, n=n,
                                                checksum=int(checksum), elapsed_us=float(elapsed))) + "\n")
                        times.setdefault((target, name, label), []).append(float(elapsed) / n)
                    f.flush()
    medians = []
    for target in ("js", "native"):
        for name, _ in expected:
            b, c = [statistics.median(times[target, name, l]) for l in ("baseline", "candidate")]
            medians.append(dict(target=target, case=name, baseline_us=b, candidate_us=c, speedup=b/c))
    (out / "medians.json").write_text(json.dumps(medians, indent=2) + "\n")
    print(json.dumps({"metadata": metadata, "medians": medians}, indent=2))


if __name__ == "__main__":
    main()
