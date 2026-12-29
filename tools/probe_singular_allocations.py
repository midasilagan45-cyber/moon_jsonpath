#!/usr/bin/env python3
"""Count Native allocation requests between the two clocks in bench_singular.py."""
import argparse
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from bench_filters import parse_time, sha
from bench_singular import CASES, FIXTURE_SHA, MAIN, interface, read_archive, evaluate
from probe_iregexp_allocations import link


def count(exe, name, n, hits):
    env = {**os.environ, "CONTROL_CASE": name, "SMOKE": "0"}
    p = subprocess.run([exe], env=env, text=True, capture_output=True, check=True, timeout=180)
    parse_time(p.stdout, name, n, hits)
    tag, calls, size = p.stderr.strip().split(",")
    if tag != "mi_malloc" or not 0 <= int(calls) <= int(size):
        raise ValueError("Unexpected allocation probe output")
    return [int(calls), int(size)]


def probe(directory):
    archive = directory / "timings.json.gz"
    data = read_archive(archive)
    evaluate(data["groups"], data["targets"])
    if "native" not in data["targets"]:
        raise ValueError("Requires the Native benchmark")
    result = {"timings": sha(archive), "base": data["base_library"], "library": data["library"]}
    with TemporaryDirectory() as temp:
        for arm in ("stable", "candidate"):
            folder = directory / arm
            if (sha(folder / "fixture.mbt") != FIXTURE_SHA
                    or (folder / "main.mbt").read_bytes() != MAIN.read_bytes()
                    or (folder / "adapter.mbt").read_bytes() != interface(False).encode()):
                raise ValueError("Different input or program")
            exe = Path(temp) / arm
            entry = {"object": link(folder, exe), "cases": {}}
            if entry["object"] != data["native_objects"][arm]:
                raise ValueError(f"Different {arm} object from the timed build")
            for name, n, hits in CASES:
                runs = [count(exe, name, n, hits) for _ in range(3)]
                if not runs[0] == runs[1] == runs[2]:
                    raise ValueError(f"{name}: allocation counts varied across three runs")
                entry["cases"][name] = {"iterations": n, "samples": runs}
            result[arm] = entry
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="Directory from a local Native benchmark")
    print(json.dumps(probe(parser.parse_args().directory), indent=2))
