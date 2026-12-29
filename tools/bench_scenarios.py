#!/usr/bin/env python3
"""Measure the documented examples with two identical controls and a pinned MoonJSON release."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys

from bench_filters import committed, consumer, run_groups, sha, source
from bench_support import LOCK, OWN, PEER, ROOT, archives, build, dependency, fresh
from compare_releases import TARGETS, scenarios

REVISION = "86ce61f92bd7022bbe99781b586b6c78f1d06eae"
SHORT_MATCH = "930de152a13bef801ae029055b4cd30048503228"
FIELD_FILTER = "f1441bbddf1c251d9a3b8523388f9f9a1f61f2e9"
DESCENDANT = "3cbf8d64821df61b8bf4e288e66f5112ed756318"
PREPARED_FIELD = "632921246ad7518af889e3f949dbe7615cd8c621"
GIT_CONTROLS = {rev[:7]: rev for rev in (REVISION, SHORT_MATCH, FIELD_FILTER, DESCENDANT, PREPARED_FIELD)}
FIXTURE_SHA256 = "99c57e2579dcfc4c75ff2363f67da0bb7a7182e49fb204fec6fa99b4a2afb917"
REPS = {"prepared": 25_000, "direct": 2_500}
ONCE_REPS = {"first": REPS["direct"]}
ONCE_SHA256 = "590d9477c6f8a7ab269320603ee2cab7635a43a1fde2bf47a4c68f6231151af5"
BATCHES = {"catalog": ["locations"], "payments": ["payments-1", "payments-2", "payments-3"],
           "endpoints": ["endpoints"]}


def fixture(samples, *, single_use=False):
    by_name = {s["name"]: s for s in samples}
    if len(samples) != len(by_name) or set(by_name) != set(sum(BATCHES.values(), [])):
        raise ValueError("Unexpected example documents")
    payload = []
    reps = ONCE_REPS if single_use else REPS
    counts = {mode: {} for mode in reps}
    for mode, n in reps.items():
        for label, names in BATCHES.items():
            docs = [by_name[name] for name in names]
            if len({d["selector"] for d in docs}) != 1:
                raise ValueError("One selector required for each batch")
            case = f"{mode}-{label}"
            counts[mode][case] = sum(len(d["result"]) for d in docs)
            payload.append([case, docs[0]["selector"], mode != "prepared", n,
                            [d["document"] for d in docs], [d["result"] for d in docs]])
    raw = json.dumps(payload, separators=(",", ":"), ensure_ascii=True)
    source_text = ("///|\nfn load_inputs() -> Json {\n  let data =\n    #|" + raw +
            "\n  try! @json.parse(data)\n}\n").encode("ascii")
    expected = ONCE_SHA256 if single_use else FIXTURE_SHA256
    if hashlib.sha256(source_text).hexdigest() != expected:
        raise ValueError("Example fixture differs from the pinned benchmark workload")
    return source_text, counts


def payment_counts(counts):
    return {mode: {mode + "-payments": values[mode + "-payments"]} for mode, values in counts.items()}


def locked_packages(git_control):
    return {name: spec for name, spec in LOCK.items() if name != OWN or not git_control}


def adapter(peer, *, single_use=False):
    prepare, evaluate, direct = (("compile(path[:])", "select", "select(doc, path[:])") if peer
                                 else ("prepare_values(path)", "eval_values", "query_values(path, doc)"))
    if single_use:
        return f"""///|
fn projection(path : String, direct : Bool) -> (Json) -> Array[Json] {{
  guard direct else {{ abort("expected one preparation per document") }}
  fn(doc) {{
    let q = try! @lib.{prepare}
    q.{evaluate}(doc)
  }}
}}
"""
    return f"""///|
fn projection(path : String, direct : Bool) -> (Json) -> Array[Json] {{
  if direct {{
    return fn(doc) {{ try! @lib.{direct} }}
  }}
  let q = try! @lib.{prepare}
  fn(doc) {{ q.{evaluate}(doc) }}
}}
"""


def single_use_adapters():
    return {arm: hashlib.sha256(adapter(arm == "peer", single_use=True).encode()).hexdigest()
            for arm in ("candidate", "peer")}


def project(path, library, packages, peer, data, target, *, single_use=False):
    consumer(path, library, packages, peer)
    (path / "adapter.mbt").write_bytes(adapter(peer, single_use=single_use).encode("utf-8"))
    (path / "main.mbt").write_bytes((ROOT / "tools" / "bench_scenarios.mbt.in").read_bytes())
    (path / "fixture.mbt").write_bytes(data)
    return build(path, target, "four-target-warm")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="New directory outside the checkout")
    parser.add_argument("--target", choices=(*TARGETS, "all"), default="js")
    parser.add_argument("--head", action="store_true", help="Use committed HEAD instead of the pinned Git revision")
    parser.add_argument("--git-control", nargs="?", choices=GIT_CONTROLS, const=REVISION[:7],
                        help="Compare HEAD with two copies of a pinned Git build (default 86ce61f) and MoonJSON")
    parser.add_argument("--payments", action="store_true",
                        help="Run only the three-document payment batch")
    parser.add_argument("--single-use", action="store_true",
                        help="Measure prepare and one evaluation per document in a separate executable")
    parser.add_argument("--offline", action="store_true", help="Use existing verified Mooncakes cache")
    parser.add_argument("--cpu", type=int, help="Allowed logical CPU, defaults to first available")
    args = parser.parse_args()
    if not sys.platform.startswith("linux"):
        parser.error("Run on Linux or WSL2 for CPU affinity and peak RSS measurements")
    allowed = os.sched_getaffinity(0)
    cpu = min(allowed) if args.cpu is None else args.cpu
    if cpu not in allowed:
        parser.error("CPU not available in this environment")
    control = GIT_CONTROLS.get(args.git_control)
    head = committed() if args.head or control else REVISION
    targets = list(TARGETS) if args.target == "all" else [args.target]
    reps = ONCE_REPS if args.single_use else REPS
    data, counts = fixture(scenarios(), single_use=args.single_use)
    if args.payments:
        counts = payment_counts(counts)
    out = fresh(args.out)
    source(head, out / "head")
    base = out / "base" if control else None
    if base:
        source(control, base)
    scripts = ["bench_scenarios.py", "bench_scenarios.mbt.in", "bench_filters.py", "bench_support.py",
               "compare_releases.py", "check_examples.py"]
    sdk = subprocess.check_output(["moon", "version", "--all"], text=True).splitlines()
    info = dict(status="running", candidate=head, stable=control or dependency(OWN),
                peer=dependency(PEER), selection="payments" if args.payments else "all",
                date=datetime.date.today().isoformat(), cpu=cpu, platform=f"{platform.system()} {platform.machine()}",
                node=subprocess.check_output(["node", "-v"], text=True).strip() if "js" in targets else None,
                moon=[line.split(" /", 1)[0] for line in sdk], targets=targets, reps=reps, counts=counts,
                rounds=2, groups=10, packages=locked_packages(base is not None), binaries={}, reports={},
                scripts={name: sha(ROOT / "tools" / name) for name in scripts})
    if args.single_use:
        info["selection_mode"] = "first"
        info["adapters"] = single_use_adapters()
    (out / "fixture.mbt").write_bytes(data)
    info["fixture"] = sha(out / "fixture.mbt")

    def save():
        temp = out / "environment.tmp"
        temp.write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
        temp.replace(out / "environment.json")

    save()
    packages = archives(out, args.offline, include_own=base is None)
    peer_deps = {k: v for k, v in packages.items() if k != OWN}
    for target in targets:
        folder = out / target
        folder.mkdir()
        commands = {}
        info["binaries"][target] = {}
        info["reports"][target] = {}
        for name, lib, deps in [("stable", base, {} if base else {OWN: packages[OWN]}),
                                ("candidate", out / "head", {}), ("peer", None, peer_deps)]:
            cmd = project(folder / name, lib, deps, name == "peer", data, target, single_use=args.single_use)
            if args.single_use:
                expected = info["adapters"]["peer" if name == "peer" else "candidate"]
                if sha(folder / name / "adapter.mbt") != expected:
                    raise ValueError("Unexpected single-use adapter")
            commands[name] = cmd
            binary = Path(cmd[-1])
            info["binaries"][target][name] = {"hash": sha(binary), "bytes": binary.stat().st_size}
        commands["stableTwin"] = commands["stable"]
        save()
        for mode, n in reps.items():
            dest = folder / mode
            dest.mkdir()
            info["reports"][target][mode] = run_groups(
                dest, target, target, commands, list(counts[mode]), counts[mode], n, cpu)
            save()
    info["status"] = "complete"
    save()


if __name__ == "__main__":
    main()
