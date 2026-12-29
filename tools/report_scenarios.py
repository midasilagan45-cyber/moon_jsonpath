#!/usr/bin/env python3
"""Recompute all paired ratios and wins from a saved run, without running MoonBit."""
import argparse
from collections import Counter
import hashlib
import io
import json
from pathlib import Path
import re
from statistics import median
import subprocess
import zipfile

from bench_filters import sha, summary, verify_saved
from bench_inputs import INPUTS
from bench_scenarios import (DESCENDANT, FIELD_FILTER, GIT_CONTROLS, ONCE_REPS, PREPARED_FIELD, REPS, REVISION,
                             SHORT_MATCH, TARGETS, fixture, locked_packages, payment_counts, scenarios,
                             single_use_adapters)
from bench_support import OWN, PEER, ROOT, dependency

ARCHIVE = ROOT / "docs" / "scenario-timings.zip"
ARCHIVE_SHA256 = "aa9906e6c100eba9deb857b84bc59f82798c5a6d6edeb6b90fcb9638d81bb523"
PAYMENT_STUDY = ROOT / "docs" / "payment-match-evidence.zip"
PAYMENT_SHA256 = "b36d560e4087ad6bd8fafb4a351c82783ac03aade4b10375f3b7502c7d685091"

FIELD_STUDY = ROOT / "docs" / "field-filter-evidence.zip"
FIELD_SHA256 = "2c4258c40a77f3b0a8bcd25ac06ae13e5442a94f4f2c5bfa3645fc49bf848dff"

WALK_STUDY = ROOT / "docs" / "descendant-filter-evidence.zip"
WALK_SHA256 = "cf32b2060827f24fd419654f9ece36c4d7df5b4b712fb0cc6558c234b16cff80"

PREPARED_STUDY = ROOT / "docs" / "prepared-field-evidence.zip"
PREPARED_SHA256 = "88d9a26778a5a6977e60ac283c1b06b8d166231cc8e1f65d3fa20e52a5a1a80d"
PREPARED_OPENAPI_SCRIPT = "bb5ae8b8ea218fcd218f5467c47addea9f20b24ad3f95f7f9294daba20111d7f"
ONCE_STUDY = ROOT / "docs" / "prepare-once-evidence.zip"
ONCE_SHA256 = "dd85d8c8ffb456c0754762b388bbcea724e1b4b94e56f8ccdbf5dbbe1b8ed8d3"
ONCE_OPENAPI_SCRIPT = "e8c03cc8214baad9fb93b0d1bdb7ee12304790ab2169a5355d9c28c3028734fe"

FIRST_WORKLOAD = "prepare-then-evaluate-once"
FIRST_SCRIPT = "304186c937387fea60a35fe4507fabc13186c3eb75384d613b483f26a1a56b4f"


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
    single_use = info.get("selection_mode") == "first"
    expected = ONCE_REPS if single_use else REPS
    if single_use:
        if info.get("adapters") != single_use_adapters() or archived:
            raise ValueError("Unexpected per-document preparation adapters")
    elif "selection_mode" in info or "adapters" in info:
        raise ValueError("Unexpected benchmark mode")
    data, counts = fixture(scenarios(), single_use=single_use)
    targets = info["targets"]
    selection = info.get("selection", "all")
    git_control = info["stable"] in GIT_CONTROLS.values()
    if selection == "payments":
        counts = payment_counts(counts)
    packages = {k: list(v) for k, v in locked_packages(git_control).items()}
    if (info["status"] != "complete" or info["groups"] != 10 or info["rounds"] != 2
            or info["counts"] != counts or info["reps"] != expected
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
        for mode, reps in expected.items():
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
    control = info["stable"]
    counts = {"read": 124, "either": 257, "index": 1}
    reps = {"read": 100, "either": 100, "index": 7500}
    if control == SHORT_MATCH:
        fixture_hash = "aef48f1da3069c465c704fdaa016eef3898294c7261e9d27e4b68bed050603c2"
    elif control in (FIELD_FILTER, DESCENDANT):
        counts = {"walk": 128, **counts}
        reps = {"walk": 100, **reps}
        fixture_hash = "71c50c5ec95db869ef09e94fb3fc6e6ae3a339e803d28a91bceea38685c7a907"
        if control == DESCENDANT:
            # Identical projection, prepared adapter. It has a distinct fixture flag.
            fixture_hash = "4d5f24014e0a041ca260145cf8d70477f1e1decd21e3ed0553d9dcb06938d2a5"
    elif control == PREPARED_FIELD:
        counts = {"first-walk": 128, "first-read": 124, "first-either": 257, "first-index": 1}
        reps = {"first-walk": 100, "first-read": 100, "first-either": 100, "first-index": 7500}
        fixture_hash = "47148b93233a2228f4d458ccaf2169037d1892fbd23d58bfdb83cd82ccfb1015"
        if (info.get("selection_mode") != "first" or info.get("adapters") != single_use_adapters()
                or info.get("script") != ONCE_OPENAPI_SCRIPT):
            raise ValueError("Unexpected OpenAPI single-use adapters")
    else:
        raise ValueError("Unexpected OpenAPI study")
    targets = info["targets"]
    packages = {k: list(v) for k, v in locked_packages(True).items()}
    if (info["status"] != "complete" or info["counts"] != counts or info["reps"] != reps
            or (control != PREPARED_FIELD and ("selection_mode" in info or "adapters" in info))
            or not targets or targets != [t for t in TARGETS if t in targets]
            or (control == DESCENDANT and info.get("script") != PREPARED_OPENAPI_SCRIPT)
            or info["input_sha256"] != INPUTS["openapi"][1] or info["packages"] != packages
            or info["fixture"] != fixture_hash or info["peer"] != dependency(PEER)):
        raise ValueError("Unexpected OpenAPI study")
    results = []
    for target in targets:
        for case in counts:
            dest = folder / target / case
            if verify_saved(dest, target, [case], counts, reps[case]) != info["reports"][target][case]:
                raise ValueError("Unexpected OpenAPI log hashes")
            raw = (dest / "raw.jsonl").read_text(encoding="utf-8")
            records = [json.loads(line) for line in raw.splitlines()]
            row = case_result(records, target, case, control)
            if control == DESCENDANT:
                row["case"] = "prepared-" + case
            results.append(row)
    return info["candidate"], results


def filter_study(archive, digest, control, secondary_count, counters, case):
    """Read only data. Never extract or execute anything from the archive."""
    if sha(archive) != digest:
        raise ValueError("Unexpected filter archive digest")
    with zipfile.ZipFile(archive) as kit:
        revision, rows = evaluate(zipfile.Path(kit, "scenarios/"))
        if len(rows) != 24 or any(r.get("control") != control for r in rows):
            raise ValueError("Incomplete field-filter study")
        secondary = openapi_results(zipfile.Path(kit, "openapi/"))
        library = json.loads(kit.read("library.json"))
        if (len(secondary[1]) != secondary_count or any(r["control"] != control for r in secondary[1])
                or library["candidate_snapshot"] != revision or library["openapi_snapshot"] != secondary[0]
                or library["control"] != control):
            raise ValueError("Unexpected source snapshots")
        data = json.loads(kit.read(counters))
        allocations = []
        for arm in ("before", "after"):
            trials = data[arm]["rows"][case]
            if len(trials) != 3 or not trials[0] == trials[1] == trials[2]:
                raise ValueError("Inconsistent allocation trials")
            n, requests, size = trials[0]
            if (any(type(x) is not int or x <= 0 for x in trials[0]) or n != {**REPS, **ONCE_REPS}[case.split("-")[0]]
                    or requests > size or requests % n or size % n):
                raise ValueError("Unexpected allocation counters")
            allocations.append((requests // n, size // n))
    return (revision, rows), secondary, allocations


def field_study():
    return filter_study(FIELD_STUDY, FIELD_SHA256, SHORT_MATCH, 12, "screen/G2/allocations.json", "direct-payments")


def walk_study():
    return filter_study(WALK_STUDY, WALK_SHA256, FIELD_FILTER, 16, "allocations.json", "direct-endpoints")


def first_results(folder):
    """The smaller batch size is reused here, with a different adapter per library."""
    info = json.loads((folder / "environment.json").read_text(encoding="utf-8"))
    data, counts = fixture(scenarios())
    targets = info["targets"]
    packages = {k: list(v) for k, v in locked_packages(True).items()}
    if (info["status"] != "complete" or info["workload"] != FIRST_WORKLOAD or info["stable"] != DESCENDANT
            or info["script"] != FIRST_SCRIPT or info["peer"] != dependency(PEER) or info["packages"] != packages
            or info["counts"] != counts["direct"] or info["reps"] != REPS["direct"]
            or info["fixture"] != hashlib.sha256(data).hexdigest() or (folder / "fixture.mbt").read_bytes() != data
            or not targets or targets != [t for t in TARGETS if t in targets]):
        raise ValueError("Unexpected single-use study")
    results = []
    for target in targets:
        dest = folder / target
        cases = list(counts["direct"])
        if verify_saved(dest, target, cases, counts["direct"], REPS["direct"]) != info["reports"][target]:
            raise ValueError("Unexpected single-use log hashes")
        raw = (dest / "raw.jsonl").read_text(encoding="utf-8")
        records = [json.loads(line) for line in raw.splitlines()]
        for case in cases:
            row = case_result(records, target, case, DESCENDANT)
            row["case"] = "first-" + case.removeprefix("direct-")
            results.append(row)
    return info["candidate"], results


def prepared_study():
    primary, secondary, allocations = filter_study(
        PREPARED_STUDY, PREPARED_SHA256, DESCENDANT, 16, "allocations.json", "prepared-payments")
    with zipfile.ZipFile(PREPARED_STUDY) as kit:
        first = first_results(zipfile.Path(kit, "first/"))
        if (first[0] != secondary[0] or len(first[1]) != 12
                or hashlib.sha256(kit.read("probe/probe-prepared.py")).hexdigest() != PREPARED_OPENAPI_SCRIPT
                or hashlib.sha256(kit.read("probe/first-prepared.py")).hexdigest() != FIRST_SCRIPT):
            raise ValueError("Incomplete single-use study")
    return primary, secondary, first, allocations


def once_study():
    primary, secondary, allocations = filter_study(
        ONCE_STUDY, ONCE_SHA256, PREPARED_FIELD, 16, "allocations.json", "first-payments")
    with zipfile.ZipFile(ONCE_STUDY) as kit:
        first = evaluate(zipfile.Path(kit, "first/"))
        if (first[0] != primary[0] or first[0] != secondary[0] or len(first[1]) != 12
                or any(not row["case"].startswith("first-") or row["control"] != PREPARED_FIELD for row in first[1])
                or hashlib.sha256(kit.read("probe/probe-single.py")).hexdigest() != ONCE_OPENAPI_SCRIPT):
            raise ValueError("Incomplete per-document preparation study")
    return primary, secondary, first, allocations


def payment_spread():
    """Summarize every payment group, including the noisiest controls."""
    if sha(ONCE_STUDY) != ONCE_SHA256:
        raise ValueError("Unexpected single-use archive digest")
    with zipfile.ZipFile(ONCE_STUDY) as kit:
        for mode in ("direct", "prepared", "first"):
            folder = "first" if mode == "first" else "scenarios"
            measured = []
            for target in TARGETS:
                log = kit.read(f"{folder}/{target}/{mode}/raw.jsonl")
                for record in map(json.loads, log.splitlines()):
                    if record["case"] != mode + "-payments":
                        continue
                    row = record["rows"]
                    ratio = row["peer"][2] / row["candidate"][2]
                    a, b = row["stable"][2], row["stableTwin"][2]
                    measured.append((ratio, max(a, b) / min(a, b)))
            if len(measured) != 80:
                raise ValueError("Incomplete payment groups")
            yield (mode, min(r for r, _ in measured), sum(r > 1.05 for r, _ in measured),
                   sum(r > spread for r, spread in measured), sum(spread > 1.10 for _, spread in measured))


def source_hashes(ref):
    """Read raw Git blobs. Checkout and archive line endings can depend on core.autocrlf."""
    tree = subprocess.check_output(["git", "ls-tree", "-rz", "--full-tree", ref], cwd=ROOT)
    entries = []
    for item in tree.rstrip(b"\0").split(b"\0"):
        if not item:
            continue
        header, name = item.split(b"\t", 1)
        mode, kind, oid = header.split()
        leaf = name.rsplit(b"/", 1)[-1]
        # Mirror the regular-file and package selection in bench_filters.source.
        if kind != b"blob" or mode not in (b"100644", b"100755"):
            continue
        library = leaf.endswith(b".mbt") and not leaf.endswith((b"_test.mbt", b"_wbtest.mbt"))
        if leaf in (b"moon.mod", b"moon.pkg") or library:
            entries.append((name.decode("utf-8"), oid))
    ids = b"".join(oid + b"\n" for _, oid in entries)
    blobs = io.BytesIO(subprocess.check_output(["git", "cat-file", "--batch"], cwd=ROOT, input=ids))
    actual = {}
    for name, oid in entries:
        header = blobs.readline().split()
        if len(header) != 3 or header[:2] != [oid, b"blob"] or not header[2].isdigit():
            raise ValueError("Unexpected Git object")
        size = int(header[2])
        raw = blobs.read(size)
        if len(raw) != size or blobs.read(1) != b"\n" or name in actual:
            raise ValueError("Invalid Git blob stream")
        actual[name] = hashlib.sha256(raw).hexdigest()
    if blobs.read(1):
        raise ValueError("Unexpected trailing Git objects")
    return actual


def verify_source_files(expected, actual):
    if not expected or actual != expected:
        diff = sorted(path for path in actual.keys() | expected.keys() if actual.get(path) != expected.get(path))
        raise ValueError(f"Different MoonBit build inputs ({len(diff)}): {diff[:4]}")
    return len(actual)


def check_source(archive, digest, control, candidate):
    """Check the source set used by bench_scenarios, independently of temporary build IDs."""
    if candidate != "HEAD" and not re.fullmatch("[0-9a-f]{7,40}", candidate):
        raise ValueError("Pass HEAD or a hexadecimal commit ID")
    if sha(archive) != digest:
        raise ValueError("Unexpected benchmark archive digest")
    with zipfile.ZipFile(archive) as kit:
        library = json.loads(kit.read("library.json"))
    if library["control"] != control:
        raise ValueError("Unexpected Git control")
    commit = subprocess.check_output(["git", "rev-parse", "--verify", candidate + "^{commit}"],
                                     cwd=ROOT, text=True).strip()
    return [(ref, verify_source_files(library[key], source_hashes(ref)))
            for ref, key in ((control, "before_sha256"), (commit, "after_sha256"))]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--once-study", action="store_true",
                      help="Recompute direct, repeated and single-use queries against 6329212 and MoonJSON")
    mode.add_argument("--prepared-study", action="store_true",
                      help="Recompute repeated, independent and single-use queries with 3cbf8d6 as control")
    mode.add_argument("--walk-study", action="store_true",
                      help="Recompute the recursive member-filter study with f1441bb as control")
    mode.add_argument("--field-study", action="store_true",
                      help="Recompute the compact field-filter study with 930de15 as control")
    mode.add_argument("--payment-study", action="store_true",
                      help="Recompute the short-match study with 86ce61f as the A/A control")
    mode.add_argument("--run", type=Path, help="Use a completed local run instead of the included archive")
    parser.add_argument("--check-source", metavar="COMMIT",
                        help="Verify both Git snapshots against a study (use HEAD or a hexadecimal commit ID)")
    args = parser.parse_args()
    if args.check_source is not None:
        if args.once_study:
            study = ONCE_STUDY, ONCE_SHA256, PREPARED_FIELD
        elif args.prepared_study:
            study = PREPARED_STUDY, PREPARED_SHA256, DESCENDANT
        elif args.walk_study:
            study = WALK_STUDY, WALK_SHA256, FIELD_FILTER
        elif args.field_study:
            study = FIELD_STUDY, FIELD_SHA256, SHORT_MATCH
        elif args.payment_study:
            study = PAYMENT_STUDY, PAYMENT_SHA256, REVISION
        else:
            parser.error("--check-source requires a study archive")
        for ref, count in check_source(*study, args.check_source):
            print("Verified MoonBit build inputs", ref, count)
    if args.field_study or args.walk_study or args.prepared_study or args.once_study:
        if args.once_study:
            primary, secondary, first, allocations = once_study()
            unit = "batch of three documents, one preparation per payment document"
        elif args.prepared_study:
            primary, secondary, first, allocations = prepared_study()
            unit = "batch of three documents, prepared payments"
        elif args.walk_study:
            primary, secondary, allocations = walk_study()
            unit = "environment document, direct endpoints"
        else:
            primary, secondary, allocations = field_study()
            unit = "batch of three documents, direct payments"
        control = primary[1][0]["control"]
        print("Local build snapshots of identical library sources. A/A control", control)
        display(*primary)
        print("\nKubernetes OpenAPI, independent workload")
        display(*secondary)
        if args.prepared_study or args.once_study:
            print("\nPrepare and evaluate once per document, warm process")
            display(*first)
        if args.once_study:
            print("\nPayments, 80 groups per mode: min peer/Git, above 1.05, above control spread, spread above 1.10")
            for mode, minimum, above, wider, noisy in payment_spread():
                print(mode, f"{minimum:.3f}", above, wider, noisy)
        print("\nNative external mi_malloc per", unit)
        for name, (count, size) in zip((control[:7], "candidate"), allocations):
            print(name, count, "requests", size, "bytes")
    elif args.payment_study:
        print("Local measurement snapshot. Source hashes in library.json. A/A control", REVISION)
        display(*payment_study())
    elif args.run:
        info = json.loads((args.run / "environment.json").read_text(encoding="utf-8"))
        if info.get("workload") == FIRST_WORKLOAD:
            reader = first_results
        else:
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
