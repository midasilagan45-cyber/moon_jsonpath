#!/usr/bin/env python3
"""Compare actual parser workloads on two exact local Git revisions."""

import argparse
import hashlib
import json
import os
import random
import shutil
import statistics
import subprocess
from pathlib import Path
from verify_acceptance import git, snapshot

R = Path(__file__).resolve().parents[1]
CASES = [
    "short_dot", "short_quoted", "short_filter", "short_bad",
    "long_plain_ascii", "long_plain_mixed", "long_plain_astral",
    "long_dot_ascii", "long_dot_mixed", "long_dot_astral",
    "long_escape", "dense_escape", "prefix_then_escape", "mixed_raw_escape",
    "wide_union", "many_segments", "early_invalid", "late_invalid",
    "unterminated", "deep_function",
]


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--base", required=True)
    p.add_argument("--candidate", default="HEAD")
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--rounds", type=int, default=7)
    p.add_argument("--cases", nargs="+", choices=CASES, default=CASES)
    a = p.parse_args()
    if not 1 <= a.rounds <= 99:
        p.error("rounds must be in 1..99")
    out = a.out.resolve()
    if out == R or R in out.parents:
        p.error("use an external evidence directory")
    out.mkdir(parents=True, exist_ok=False)
    moon, node = shutil.which("moon"), shutil.which("node")
    if not (moon and node):
        p.error("MoonBit SDK and Node must be on PATH")
    refs = {label: git(R, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()
            for label, ref in (("base", a.base), ("candidate", a.candidate))}
    inputs = {"main.mbt": (R / "tools/parser_span_benchmark.mbt.txt").read_bytes(),
              "moon.pkg": (R / "tools/parser_span_benchmark.pkg.txt").read_bytes()}
    (out / "metadata.json").write_text(json.dumps({
        "refs": refs, "rounds": a.rounds, "cases": a.cases,
        "fixtures": {k: hashlib.sha256(v).hexdigest() for k, v in inputs.items()},
        "pair_seed": 2026122531,
    }, indent=2) + "\n")
    commands = {}
    for side, ref in refs.items():
        work = out / side
        snapshot(R, work, ref)
        d = work / "cmd/parserbench"
        d.mkdir()
        for name, value in inputs.items():
            (d / name).write_bytes(value)
        for t in ("js", "native"):
            with (out / f"build-{side}-{t}.log").open("wb") as f:
                subprocess.run([moon, "build", "--target", t, "--release", "--deny-warn", "--frozen", "-j", "1", "cmd/parserbench"],
                               cwd=work, stdout=f, stderr=subprocess.STDOUT, check=True)
            exe = work / f"_build/{t}/release/build/cmd/parserbench"
            commands[side, t] = [node, str(exe / "parserbench.js")] if t == "js" else [str(exe / "parserbench.exe")]
    rng = random.Random(2026122531)
    sums, checks = [], {}
    with (out / "samples.jsonl").open("w") as log:
        for target in ("js", "native"):
            for case in a.cases:
                pairs = []
                env = dict(os.environ, PARSER_BENCH_CASE=case)
                env.pop("PARSER_BENCH_PROFILE", None)
                for trial in range(a.rounds):
                    pair = {}
                    order = ("base", "candidate") if rng.randrange(2) == 0 else ("candidate", "base")
                    for side in order:
                        line = subprocess.check_output(commands[side, target], text=True, env=env).strip()
                        name, n, ch, us = line.split()
                        if name != case or float(us) <= 0 or checks.setdefault(case, (n, ch)) != (n, ch):
                            raise ValueError("benchmark checksum or result mismatch")
                        pair[side] = float(us) / int(n)
                        log.write(json.dumps(dict(target=target, case=case, trial=trial, side=side,
                                                  repeats=int(n), checksum=int(ch), elapsed_us=float(us))) + "\n")
                    pairs.append(pair)
                    log.flush()
                b, c = (statistics.median(x[k] for x in pairs) for k in ("base", "candidate"))
                ratios = [x["base"] / x["candidate"] for x in pairs]
                sums.append(dict(target=target, case=case, before_us=b, after_us=c, speedup=b/c,
                                 paired_ratio=statistics.median(ratios),
                                 wins=sum(v > 1 for v in ratios), attempts=a.rounds))
    (out / "medians.json").write_text(json.dumps(sums, indent=2) + "\n")
    print(json.dumps(sums, indent=2))


if __name__ == "__main__":
    main()
