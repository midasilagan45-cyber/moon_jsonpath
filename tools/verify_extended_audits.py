#!/usr/bin/env python3
"""Reproduce independent RFC 9535 and RFC 9485 audits in an isolated Git snapshot.

Requires Python 3, Git, MoonBit SDK including moonrun, and Node.js.
The two published input fixtures are consumed locally: no login or network.
The output directory must not exist and must be outside the repository.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from verify_acceptance import git, snapshot

ROOT = Path(__file__).resolve().parent.parent
TARGETS = ("js", "wasm", "wasm-gc", "native")
PINNED_CTS = "9041d15d892e65c6ded600581abed3c2fa988c3987e4dff91db90e5a2eede858"
PINNED_UCD = "d62e5bab70ca74f099343f71224fa051cb1fdd61a1ab45c0488c44cfc0b6102e"
COUNTS = re.compile(r"Total tests:\s*(\d+), passed:\s*(\d+), failed:\s*(\d+)\.")

def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cts", required=True, type=Path)
    parser.add_argument("--unicode", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--revision", default="HEAD")
    parser.add_argument("--repo", type=Path, default=ROOT)
    args = parser.parse_args()
    repo, out, cts, ucd = map(Path.resolve, (args.repo, args.out, args.cts, args.unicode))
    if repo == out or repo in out.parents:
        parser.error("output must be outside source tree")
    if digest(cts) != PINNED_CTS or digest(ucd) != PINNED_UCD:
        parser.error("fixtures do not match pinned CTS and Unicode 17 data")
    moon, moonrun, node = (shutil.which(s) for s in ("moon", "moonrun", "node"))
    if not all((moon, moonrun, node)):
        parser.error("moon, moonrun and node must be on PATH")
    revision = git(repo, "rev-parse", "--verify", "--end-of-options", args.revision + "^{commit}").decode().strip()
    out.mkdir(parents=True, exist_ok=False)
    tree = out / "checkout"
    snapshot(repo, tree, revision)
    report = {"revision": revision, "cts_sha256": digest(cts), "unicode_sha256": digest(ucd),
              "status": "running", "sdk": [], "audits": {}}
    def save() -> None:
        (out / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    def run(argv: list[str], cwd: Path, log: Path, stderr: Path | None = None) -> None:
        with log.open("wb") as stdout:
            if stderr is None:
                subprocess.run(argv, cwd=cwd, stdout=stdout, stderr=subprocess.STDOUT, timeout=900, check=True)
            else:
                with stderr.open("wb") as err:
                    subprocess.run(argv, cwd=cwd, stdout=stdout, stderr=err, timeout=900, check=True)
    try:
        version = subprocess.check_output([moon, "version", "--all"], text=True)
        report["sdk"] = [line.split(" /",1)[0] for line in version.splitlines()]
        save()
        configs = (
            ("jsonpath", cts, "grammar_reference.py", "make_near_grammar.py", "make_cross_target_consumer.py",
             "verify_cross_target_consumer.py", "near_grammar_test.mbt", "cross_target_consumer",
             "near_export", "near_stats.json", "cross_target_consumer_report.json", 582),
            ("iregexp", ucd, None, "make_language_cases.py", "make_language_consumer.py",
             "verify_regex_consumer.py", "language_tests.mbt", "regex_consumer",
             "regex_language_consumer", "language_stats.json", "consumer_report.json", 337),
        )
        for (name, fixture, sanity, generator, consumer_maker, verifier, test_file,
             consumer_source, package, stats_file, consumer_report, expected) in configs:
            work = out / name
            shutil.copytree(ROOT / "tools/independent-audits" / name, work)
            if sanity:
                run([sys.executable, sanity, str(fixture)], work, work/"reference-sanity.log")
            run([sys.executable, generator, str(fixture)], work, work/"generate.log")
            run([sys.executable, consumer_maker], work, work/"consumer-generate.log")
            test_name = "regex_language_audit_test.mbt" if name == "iregexp" else test_file
            shutil.copyfile(work/test_file, tree/test_name)
            pkg = tree/"cmd"/package
            pkg.mkdir()
            shutil.copyfile(work/(consumer_source+".mbt"), pkg/"main.mbt")
            shutil.copyfile(work/(consumer_source+".pkg"), pkg/"moon.pkg")
            result = report["audits"][name] = {"stats": json.loads((work/stats_file).read_text()), "targets": {}}
            for target in TARGETS:
                log = work/f"test-{target}.log"
                run([moon,"test","--target",target,"--frozen","--deny-warn","-j","1",test_name], tree, log)
                counts = COUNTS.findall(log.read_text())
                if counts != [(str(expected), str(expected), "0")]:
                    raise RuntimeError(f"unexpected test totals for {name}/{target}: {counts}")
                run([moon,"build","--release","--deny-warn","--target",target,"--frozen","-j","1",f"cmd/{package}"], tree, work/f"build-{target}.log")
                ext = {"js":"js","wasm":"wasm","wasm-gc":"wasm","native":"exe"}[target]
                artifact = tree/f"_build/{target}/release/build/cmd/{package}/{package}.{ext}"
                cmd = [node, str(artifact)] if target == "js" else [moonrun, str(artifact)] if target in ("wasm","wasm-gc") else [str(artifact)]
                run(cmd, tree, work/f"consumer-{target}.jsonl", work/f"consumer-{target}.err")
                result["targets"][target] = {"passed":expected,"stdout_sha256":digest(work/f"consumer-{target}.jsonl")}
                save()
            run([sys.executable, verifier], work, work/"verification.log")
            result["consumer_report"] = json.loads((work/consumer_report).read_text())
            save()
        report["status"] = "pass"
    except Exception as exc:
        report["status"] = "fail"
        report["error"] = str(exc)
        raise
    finally:
        save()
    print(json.dumps({name:entry["targets"] for name,entry in report["audits"].items()}, indent=2))

if __name__ == "__main__":
    main()
