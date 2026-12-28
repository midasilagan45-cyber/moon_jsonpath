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
from bench_scenarios import REPS, REVISION, TARGETS, fixture, locked_packages, payment_counts, scenarios
from bench_support import OWN, PEER, ROOT, dependency

ARCHIVE = ROOT / "docs" / "scenario-timings.zip"
ARCHIVE_SHA256 = "aa9906e6c100eba9deb857b84bc59f82798c5a6d6edeb6b90fcb9638d81bb523"
PAYMENT_STUDY = ROOT / "docs" / "payment-match-evidence.zip"
PAYMENT_SHA256 = "b36d560e4087ad6bd8fafb4a351c82783ac03aade4b10375f3b7502c7d685091"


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


def evaluate(folder, archived=False):
    info = json.loads((folder / "environment.json").read_text(encoding="utf-8"))
    data, counts = fixture(scenarios())
    targets = info["targets"]
    selection = info.get("selection", "all")
    git_control = info["stable"] == REVISION
    if selection == "payments":
        counts = payment_counts(counts)
    packages = {k: list(v) for k, v in locked_packages(git_control).items()}
    if (info["status"] != "complete" or info["groups"] != 10 or info["rounds"] != 2
            or info["counts"] != counts or info["reps"] != REPS or info["stable"] not in (REVISION, dependency(OWN))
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
                phases = [[r["rows"] for r in records if r["case"] == case and r["phase"] == phase]
                          for phase in (0, 1)]
                row = dict(target=target, case=case, **grade(phases))
                if git_control:
                    groups = [summary(phase) for phase in phases]
                    ratios = [g["ratios"][a] for g in groups for a in ("stable", "stableTwin")]
                    row.update(control_range=(min(ratios), max(ratios)),
                               both_wins=[g["both_wins"] for g in groups])
                results.append(row)
    return info["candidate"], results


def display(revision, results):
    print("Git", revision, "vs", dependency(PEER))
    control = "control_range" in results[0]
    extra = " 86ce61f / Git | Wins vs both |" if control else ""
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
        if len(rows) != 24 or any("control_range" not in r for r in rows):
            raise ValueError("Incomplete payment study")
        return revision, rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--payment-study", action="store_true",
                      help="Recompute the short-match study with 86ce61f as the A/A control")
    mode.add_argument("--run", type=Path, help="Use a completed local run instead of the included archive")
    args = parser.parse_args()
    if args.payment_study:
        print("Local measurement snapshot. Source hashes in library.json. A/A control", REVISION)
        display(*payment_study())
    elif args.run:
        revision, results = evaluate(args.run)
        info = json.loads((args.run / "environment.json").read_text(encoding="utf-8"))
        print("A/A control", info["stable"])
        display(revision, results)
    else:
        if sha(ARCHIVE) != ARCHIVE_SHA256:
            raise ValueError("Unexpected benchmark archive digest")
        with zipfile.ZipFile(ARCHIVE) as kit:
            display(*evaluate(zipfile.Path(kit), archived=True))


if __name__ == "__main__":
    main()
