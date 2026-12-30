#!/usr/bin/env python3
"""Count Native mi_malloc requests inside the I-Regexp benchmark loop on Linux."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import zipfile

from bench_filters import sha
from bench_iregexp import OWN_ADAPTER, REPS, native_objects, program, validated, workloads
from bench_support import artifact
from report_scenarios import ONCE_STUDY


def link(project, exe):
    # Reuse the published allocation probe with a pinned digest. It wraps
    # three symbols when linking the consumer. The library is unchanged.
    with zipfile.ZipFile(ONCE_STUDY) as z:
        code = z.read("probe/allocated.c")
    if hashlib.sha256(code).hexdigest() != "8fa6bb64d08a81004fde3a07e26816e9870904501b0d4211a504619670ccf815":
        raise ValueError("Unexpected allocation probe")
    probe = exe.with_name("allocated.c")
    probe.write_bytes(code)
    moon = shutil.which("moon")
    if not moon:
        raise ValueError("moon missing from PATH")
    lib = Path(moon).resolve().parents[1] / "lib"
    root = project / "_build/native/release/build"
    obj = artifact(root, "four-target-warm.o")
    symbols = subprocess.check_output(["nm", "-u", obj], text=True).split()
    wrapped = ["moonbit_monotonic_clock_start", "moonbit_monotonic_clock_stop", "mi_malloc"]
    if not all(sym in symbols for sym in wrapped):
        raise ValueError("Expected the mimalloc runtime and monotonic clock in the release object")
    subprocess.run(["cc", "-O2", "-o", exe, probe, lib / "libmoonbitrun.o", obj,
                    root / "libruntime.a", "-lm", lib / "libbacktrace.a",
                    *("-Wl,--wrap=" + s for s in wrapped)], check=True, timeout=90)
    return sha(obj)


def read(exe, case, hits, reuse):
    env = {**os.environ, "CONTROL_CASE": case, "REUSE": str(int(reuse))}
    p = subprocess.run([exe], capture_output=True, text=True, check=True, timeout=180, env=env)
    name, reps, count, _ = p.stdout.strip().split(",")
    tag, calls, size = p.stderr.strip().split(",")
    if (name != case or int(reps) != REPS or int(count) != REPS * hits
            or tag != "mi_malloc" or not 0 <= int(calls) <= int(size)):
        raise ValueError("Unexpected allocation probe output")
    return [REPS, int(calls), int(size)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path, help="Your own completed Native benchmark folder")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--extra", action="store_true", help="Use the four --extra workloads")
    group.add_argument("--controls", choices=("old", "new"), help="Select one side of a --controls run")
    args = parser.parse_args()
    out = args.run.resolve()
    archive = out / "timings.json.gz"
    record, _ = validated(archive)
    kind = 4 if args.controls else 3 if args.extra else 1
    if record["format"] != kind or "native" not in record["targets"]:
        raise ValueError("Select the correct workload and include the Native target")
    side = args.controls or "own"
    project = out / side
    cases = workloads(kind)
    if record.get("native_objects") != native_objects(out, bool(args.controls)):
        raise ValueError("Native object mismatch. Rebuild with the current benchmark first.")
    for name, text in [("main.mbt", program(cases)), ("adapter.mbt", OWN_ADAPTER)]:
        if (project / name).read_text(encoding="utf-8") != text:
            raise ValueError("Run the standalone I-Regexp benchmark first")
    with TemporaryDirectory(prefix="iregexp-alloc-") as tmp:
        exe = Path(tmp) / "probe"
        counts = {}
        obj = link(project, exe)
        if obj != record["native_objects"][side]:
            raise ValueError("Relinked a different Native object")
        for case, _, _, _, flags in cases:
            for reuse in (False, True):
                rows = [read(exe, case, sum(flags), reuse) for _ in range(3)]
                if not rows[0] == rows[1] == rows[2]:
                    raise ValueError(f"Allocation totals varied for {case}")
                counts[case + ("-reuse" if reuse else "-direct")] = rows
        library = record["versions"][side] if args.controls else record["library"]
        print(json.dumps({"timings_sha256": sha(archive), "side": side, "library": library,
                          "object": obj, "counts": counts}, indent=2))


if __name__ == "__main__":
    try:
        main()
    except (TypeError, ValueError, KeyError, OSError, RuntimeError, subprocess.SubprocessError, zipfile.BadZipFile) as error:
        sys.exit(f"Allocation probe failed: {error}")
