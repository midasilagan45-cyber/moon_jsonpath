#!/usr/bin/env python3
"""Compare separately built identical native executable benchmark entrypoints on Linux."""
import argparse
import json
import os
import re
import resource
import statistics
import subprocess
import sys
import time


def one_sample(script, name):
    env = dict(os.environ, JSONPATH_BENCH_CASE=name)
    tick = time.monotonic()
    proc = subprocess.run([os.path.abspath(script)], env=env, capture_output=True, text=True)
    result = dict(
        case=name,
        exit_code=proc.returncode,
        elapsed_seconds=time.monotonic() - tick,
        max_rss_kib=resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss,
        stdout=proc.stdout.strip(),
        stderr=proc.stderr.strip(),
    )
    match = re.search(r"us_per_query=([0-9.]+)", proc.stdout)
    if proc.returncode == 0 and match:
        result["us_per_query"] = float(match.group(1))
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("baseline")
    parser.add_argument("candidate")
    parser.add_argument("--samples", type=int, default=5)
    parser.add_argument("--cases", nargs="+", default=["moderate", "sparse", "deep", "wide", "dense", "equal"])
    args = parser.parse_args()
    sources = dict(baseline=args.baseline, candidate=args.candidate)
    for name in args.cases:
        records = {label: [] for label in sources}
        for index in range(args.samples):
            # Alternate order to reduce time-of-run bias.
            order = list(sources) if index % 2 == 0 else list(reversed(sources))
            for label in order:
                proc = subprocess.run(
                    [sys.executable, __file__, "--single", sources[label], name],
                    capture_output=True,
                    text=True,
                    check=True,
                )
                sample = json.loads(proc.stdout)
                records[label].append(sample)
                print(json.dumps({"kind": "sample", "version": label, **sample}), flush=True)
        for label, values in records.items():
            success = [r for r in values if "us_per_query" in r]
            report = dict(
                kind="summary", case=name, version=label,
                successful_samples=len(success), attempted_samples=len(values),
            )
            if success:
                report["median_us_per_query"] = statistics.median(r["us_per_query"] for r in success)
                report["median_max_rss_kib"] = statistics.median(r["max_rss_kib"] for r in success)
            print(json.dumps(report), flush=True)


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--single":
        print(json.dumps(one_sample(*sys.argv[2:])))
    else:
        main()
