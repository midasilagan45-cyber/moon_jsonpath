#!/usr/bin/env python3
"""Recompute all paired ratios and wins from a saved run, without running MoonBit."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
from statistics import median
import zipfile

from bench_filters import sha, summary, verify_saved
from bench_inputs import INPUTS
from bench_scenarios import (GIT_CONTROLS, REPS, REVISION, SHORT_MATCH, TARGETS, fixture,
                             locked_packages, payment_counts, scenarios)
from bench_support import OWN, PEER, ROOT, dependency

ARCHIVE = ROOT / "docs" / "scenario-timings.zip"
ARCHIVE_SHA256 = "aa9906e6c100eba9deb857b84bc59f82798c5a6d6edeb6b90fcb9638d81bb523"
PAYMENT_STUDY = ROOT / "docs" / "payment-match-evidence.zip"
PAYMENT_SHA256 = "b36d560e4087ad6bd8fafb4a351c82783ac03aade4b10375f3b7502c7d685091"

FIELD_STUDY = ROOT / "docs" / "field-filter-evidence.zip"
FIELD_SHA256 = "2c4258c40a77f3b0a8bcd25ac06ae13e5442a94f4f2c5bfa3645fc49bf848dff"


def compare(rows, a, b):
    """Return median of within-group a/b and number of strictly faster b processes."""
    if len(rows) != 10:
        raise ValueError("Expected ten paired measurements")
    ratios = [group[a][2] / group[b][2] for group in rows]
    return median(ratios), sum(r > 1 for r in ratios)


def grade(phases):
    if len(phases) != 2:
        raise ValueError("Expected two phases")
    results = {}
    for a, b in (("peer", "candidate"), ("candidate", "peer"), ("stable", "stableTwin")):
        results[a] = [compare(groups, a, b) for groups in phases]

    def wins(key):
        return all(r >= 1.05 and w >= 8 for r, w in results[key])

    return {"verdict": "Git" if wins("peer") else "MoonJSON" if wins("candidate") else "—",
            "ratios": results["peer"], "aa": results["stable"],
            "flag": any(r < 0.9 or r > 1.1 for r, _ in results["stable"])}


def case_result(records, target, case, control):
    phases = [[r["rows"] for r in records if r["case"] == case and r["phase"] == phase]
              for phase in (0, 1)]
    row = dict(target=target, case=case, **grade(phases))
    if control:
        groups = [summary(phase) for phase in phases]
        ratios = [g["ratios"][a] for g in groups for a in ("stable", "stableTwin")]
        row.update(control=control, control_range=(min(ratios), max(ratios)),
                   both_wins=[g["both_wins"] for g in groups])
    return row


def evaluate(folder, archived=False):
    info = json.loads((folder / "environment.json").read_text(encoding="utf-8"))
    data, counts = fixture(scenarios())
    targets = info["targets"]
    selection = info.get("selection", "all")
    git_control = info["stable"] in GIT_CONTROLS.values()
    if selection == "payments":
        counts = payment_counts(counts)
    packages = {k: list(v) for k, v in locked_packages(git_control).items()}
    if (info["status"] != "complete" or info["groups"] != 10 or info["rounds"] != 2
            or info["counts"] != counts or info["reps"] != REPS
            or (not git_control and info["stable"] != dependency(OWN))
            or info["peer"] != dependency(PEER) or info["packages"] != packages
            or selection not in ("payments", "all")
            or info["fixture"] != hashlib.sha256(data).hexdigest() or (folder / "fixture.mbt").read_bytes() != data
            or not targets or targets != [t for t in TARGETS if t in targets]
            or (archived and (git_control or selection != "all" or targets != list(TARGETS)
                              or info["candidate"] != REVISION))):
        raise ValueError("Unexpected coverage, package versions or inputs")
    results = []
    for target in targets:
        for mode, reps in REPS.items():
            dest = folder / target / mode
            digests = verify_saved(dest, target, list(counts[mode]), counts[mode], reps)
            if digests != info["reports"][target][mode]:
                raise ValueError("Unexpected log hashes")
            log = (dest / "raw.jsonl").read_text(encoding="utf-8")
            records = [json.loads(line) for line in log.splitlines()]
            for case in counts[mode]:
                results.append(case_result(records, target, case, info["stable"] if git_control else None))
    return info["candidate"], results


def display(revision, results):
    print("Git", revision, "vs", dependency(PEER))
    control = results[0].get("control")
    extra = f" {control[:7]} / Git | Wins vs both |" if control else ""
    print(f"| Target | Case |{extra} MoonJSON / Git | Git wins | A/A | Lead |")
    print("|---|---|---|---|---|---|" + ("---|---|" if control else ""))
    for row in results:
        ratios = " / ".join(f"{r:.3f}" for r, _ in row["ratios"])
        wins = " / ".join(str(w) for _, w in row["ratios"])
        aa = " / ".join(f"{r:.3f}" for r, _ in row["aa"]) + (" !" if row["flag"] else "")
        extra = ""
        if control:
            lo, hi = row["control_range"]
            both = " / ".join(map(str, row["both_wins"]))
            extra = f" {lo:.3f}–{hi:.3f} | {both} |"
        print(f'| {row["target"]} | {row["case"]} |{extra} {ratios} | {wins} | {aa} | {row["verdict"]} |')
    totals = Counter(r["verdict"] for r in results)
    print("Git", totals["Git"], "MoonJSON", totals["MoonJSON"], "undecided", totals["—"],
          "A/A flags", sum(r["flag"] for r in results), "processes", len(results) * 80)


def payment_study():
    if sha(PAYMENT_STUDY) != PAYMENT_SHA256:
        raise ValueError("Unexpected short-match archive digest")
    with zipfile.ZipFile(PAYMENT_STUDY) as kit:
        revision, rows = evaluate(zipfile.Path(kit, "scenarios/"))
        if len(rows) != 24 or any(r.get("control") != REVISION for r in rows):
            raise ValueError("Incomplete payment study")
        return revision, rows


def openapi_results(folder):
    info = json.loads((folder / "environment.json").read_text(encoding="utf-8"))
    counts = {"read": 124, "either": 257, "index": 1}
    reps = {"read": 100, "either": 100, "index": 7500}
    targets = info["targets"]
    packages = {k: list(v) for k, v in locked_packages(True).items()}
    if (info["status"] != "complete" or info["counts"] != counts or info["reps"] != reps
            or not targets or targets != [t for t in TARGETS if t in targets]
            or info["input_sha256"] != INPUTS["openapi"][1] or info["packages"] != packages
            or info["fixture"] != "aef48f1da3069c465c704fdaa016eef3898294c7261e9d27e4b68bed050603c2"
            or info["stable"] != SHORT_MATCH or info["peer"] != dependency(PEER)):
        raise ValueError("Unexpected OpenAPI study")
    results = []
    for target in targets:
        for case in counts:
            dest = folder / target / case
            if verify_saved(dest, target, [case], counts, reps[case]) != info["reports"][target][case]:
                raise ValueError("Unexpected OpenAPI log hashes")
            raw = (dest / "raw.jsonl").read_text(encoding="utf-8")
            records = [json.loads(line) for line in raw.splitlines()]
            results.append(case_result(records, target, case, SHORT_MATCH))
    return info["candidate"], results


def field_study():
    """Read only data. Never extract or execute anything from the archive."""
    if sha(FIELD_STUDY) != FIELD_SHA256:
        raise ValueError("Unexpected field-filter archive digest")
    with zipfile.ZipFile(FIELD_STUDY) as kit:
        revision, rows = evaluate(zipfile.Path(kit, "scenarios/"))
        if len(rows) != 24 or any(r.get("control") != SHORT_MATCH for r in rows):
            raise ValueError("Incomplete field-filter study")
        secondary = openapi_results(zipfile.Path(kit, "openapi/"))
        library = json.loads(kit.read("library.json"))
        if (len(secondary[1]) != 12 or library["candidate_snapshot"] != revision or library["openapi_snapshot"] != secondary[0]
                or library["control"] != SHORT_MATCH):
            raise ValueError("Unexpected source snapshots")
        data = json.loads(kit.read("screen/G2/allocations.json"))
        allocations = []
        for arm in ("before", "after"):
            trials = data[arm]["rows"]["direct-payments"]
            if len(trials) != 3 or not trials[0] == trials[1] == trials[2]:
                raise ValueError("Inconsistent allocation trials")
            n, requests, size = trials[0]
            if n != REPS["direct"] or requests % n or size % n:
                raise ValueError("Unexpected allocation counters")
            allocations.append((requests // n, size // n))
    return (revision, rows), secondary, allocations


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--field-study", action="store_true",
                      help="Recompute the compact field-filter study with 930de15 as control")
    mode.add_argument("--payment-study", action="store_true",
                      help="Recompute the short-match study with 86ce61f as the A/A control")
    mode.add_argument("--run", type=Path, help="Use a completed local run instead of the included archive")
    args = parser.parse_args()
    if args.field_study:
        primary, secondary, allocations = field_study()
        print("Local build snapshots of identical library sources. A/A control", SHORT_MATCH)
        display(*primary)
        print("\nKubernetes OpenAPI, independent workload")
        display(*secondary)
        print("\nNative external mi_malloc per batch of three documents, direct payments")
        for name, (count, size) in zip(("930de15", "candidate"), allocations):
            print(name, count, "requests", size, "bytes")
    elif args.payment_study:
        print("Local measurement snapshot. Source hashes in library.json. A/A control", REVISION)
        display(*payment_study())
    elif args.run:
        info = json.loads((args.run / "environment.json").read_text(encoding="utf-8"))
        reader = openapi_results if "input_sha256" in info else evaluate
        revision, results = reader(args.run)
        print("A/A control", info["stable"])
        display(revision, results)
    else:
        if sha(ARCHIVE) != ARCHIVE_SHA256:
            raise ValueError("Unexpected benchmark archive digest")
        with zipfile.ZipFile(ARCHIVE) as kit:
            display(*evaluate(zipfile.Path(kit), archived=True))


if __name__ == "__main__":
    main()
