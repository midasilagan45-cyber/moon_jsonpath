#!/usr/bin/env python3
"""Recompute all paired ratios and wins from a saved run, without running MoonBit."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
from statistics import median
import zipfile

from bench_filters import sha, verify_saved
from bench_scenarios import REPS, REVISION, TARGETS, fixture, scenarios
from bench_support import LOCK, OWN, PEER, ROOT, dependency

ARCHIVE = ROOT / "docs" / "scenario-timings.zip"
ARCHIVE_SHA256 = "aa9906e6c100eba9deb857b84bc59f82798c5a6d6edeb6b90fcb9638d81bb523"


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
    if (info["status"] != "complete" or info["groups"] != 10 or info["rounds"] != 2
            or info["counts"] != counts or info["reps"] != REPS or info["stable"] != dependency(OWN)
            or info["peer"] != dependency(PEER) or info["packages"] != {k: list(v) for k, v in LOCK.items()}
            or info["fixture"] != hashlib.sha256(data).hexdigest() or (folder / "fixture.mbt").read_bytes() != data
            or not targets or targets != [t for t in TARGETS if t in targets]
            or (archived and (targets != list(TARGETS) or info["candidate"] != REVISION))):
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
                results.append(dict(target=target, case=case, **grade(phases)))
    return info["candidate"], results


def display(revision, results):
    print("Git", revision, "vs", dependency(PEER))
    print("| Target | Case | MoonJSON / Git | Git wins | A/A | Lead |")
    print("|---|---|---|---|---|---|")
    for row in results:
        ratios = " / ".join(f"{r:.3f}" for r, _ in row["ratios"])
        wins = " / ".join(str(w) for _, w in row["ratios"])
        aa = " / ".join(f"{r:.3f}" for r, _ in row["aa"]) + (" !" if row["flag"] else "")
        print(f'| {row["target"]} | {row["case"]} | {ratios} | {wins} | {aa} | {row["verdict"]} |')
    totals = Counter(r["verdict"] for r in results)
    print("Git", totals["Git"], "MoonJSON", totals["MoonJSON"], "undecided", totals["—"],
          "A/A flags", sum(r["flag"] for r in results), "processes", len(results) * 80)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", type=Path, help="Use a completed local run instead of the included archive")
    args = parser.parse_args()
    if args.run:
        display(*evaluate(args.run))
    else:
        if sha(ARCHIVE) != ARCHIVE_SHA256:
            raise ValueError("Unexpected benchmark archive digest")
        with zipfile.ZipFile(ARCHIVE) as kit:
            display(*evaluate(zipfile.Path(kit), archived=True))


if __name__ == "__main__":
    main()
