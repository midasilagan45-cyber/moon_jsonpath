#!/usr/bin/env python3
"""Alternating independent processes for identical mixed-barrier benchmarks."""
import argparse
import json
import os
import re
import resource
import statistics
import subprocess
import sys
import time

SMALL = ["ordinary_filter_values", "ordinary_filter_paths", "ordinary_filter_first",
         "pure_values", "pure_paths"]
ALL = SMALL + ["deep_values_prefix", "deep_paths_prefix", "deep_values_suffix",
               "deep_paths_suffix", "wide_suffix_values", "wide_suffix_first",
               "wide_suffix_exists", "late_suffix_first", "multiple_barriers",
               "descendant_values", "nested_nodes_paths", "shallow_filter_paths",
               "pure_short_paths", "host_func_values"]

def child(binary, target, case, steady):
    command = ["node", binary] if target == "js" else [binary]
    env = dict(os.environ, JSONPATH_BENCH_CASE=case,
               JSONPATH_BENCH_STEADY="1" if steady else "0")
    start = time.monotonic()
    result = subprocess.run(command, env=env, text=True, capture_output=True,
                            timeout=120)
    measurement = {
        "case":case, "target":target, "steady":steady, "exit_code":result.returncode,
        "elapsed_seconds":time.monotonic()-start,
        "max_rss_kib":resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss,
        "stdout":result.stdout.strip(), "stderr":result.stderr.strip(),
    }
    match = re.search(r"repeats=(\d+) correct=(\d+) total_us=([0-9.eE+-]+) us_per_query=([0-9.eE+-]+)", result.stdout)
    if match and result.returncode==0:
        assert match[1]==match[2]
        measurement["us_per_query"]=float(match[4])
        measurement["repeats"]=int(match[1])
    return measurement

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline")
    parser.add_argument("candidate")
    parser.add_argument("--target", choices=["js","native"], default="js")
    parser.add_argument("--samples", type=int, default=5)
    parser.add_argument("--steady", action="store_true")
    parser.add_argument("--cases", nargs="+", default=ALL, choices=ALL)
    args=parser.parse_args()
    paths={"baseline":args.baseline,"candidate":args.candidate}
    for case in args.cases:
        results={name:[] for name in paths}
        for n in range(args.samples):
            order=list(paths) if n%2==0 else list(reversed(paths))
            for name in order:
                command=[sys.executable,__file__,"--child",paths[name],args.target,case,str(args.steady)]
                sample=json.loads(subprocess.run(command,check=True,capture_output=True,text=True).stdout)
                print(json.dumps({"kind":"sample","version":name,**sample}),flush=True)
                if "us_per_query" not in sample:
                    raise RuntimeError("Benchmark correctness or execution failed")
                results[name].append(sample)
        for name, samples in results.items():
            print(json.dumps({
                "kind":"summary","case":case,"target":args.target,"steady":args.steady,
                "version":name,"successful_samples":len(samples),"attempted_samples":args.samples,
                "median_us_per_query":statistics.median(s["us_per_query"] for s in samples),
                "median_max_rss_kib":statistics.median(s["max_rss_kib"] for s in samples),
            }),flush=True)

if __name__=="__main__":
    if len(sys.argv)==6 and sys.argv[1]=="--child":
        print(json.dumps(child(sys.argv[2],sys.argv[3],sys.argv[4],sys.argv[5]=="True")))
    else:
        main()
