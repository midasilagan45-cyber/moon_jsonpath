#!/usr/bin/env python3
"""Build and run a separate offline MoonBit consumer via local workspace members."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
DEFAULT_REPO = HERE.parent
TARGETS = ("js", "wasm", "wasm-gc", "native")


def run(logdir, label, cmd, cwd):
    proc = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    (logdir / (label + ".log")).write_text(
        "$ " + " ".join(map(str, cmd)) + "\n" + proc.stdout + proc.stderr
    )
    if proc.returncode:
        raise RuntimeError(f"{label} failed ({proc.returncode}); see {logdir / (label + '.log')}")
    return proc.stdout


def check_consumer(repo, work, moon):
    repo = repo.resolve()
    work = work.resolve()
    manifest = (repo / "moon.mod").read_text()
    version = re.search(r'^version\s*=\s*"([^"]+)"', manifest, re.M)
    if not version or not re.search(r'^name\s*=\s*"midasilagan45-cyber/jsonpath"', manifest, re.M):
        raise ValueError("expected the midasilagan45-cyber/jsonpath module")
    logdir = work / "logs"
    logdir.mkdir()
    (work / "moon.mod").write_text(
        'name = "local/jsonpath-consumer-smoke"\n\nversion = "0.1.0"\n\nimport {\n'
        + "  " + json.dumps("midasilagan45-cyber/jsonpath@" + version.group(1)) + ",\n}\n\n"
        'preferred_target = "wasm-gc"\n'
    )
    (work / "moon.pkg").write_text(
        'import {\n  "moonbitlang/core/json",\n  "midasilagan45-cyber/jsonpath" @jsonpath,\n'
        '  "midasilagan45-cyber/jsonpath/iregexp" @iregexp,\n}\n\npkgtype(kind: "executable")\n'
    )
    (work / "main.mbt").write_text((HERE / "consumer_smoke.mbt.txt").read_text())
    # Since the current moon.mod no longer accepts inline local path deps,
    # use the official workspace member path mapping. --frozen prohibits
    # dependency syncing; no moon add/update/login/publish is performed.
    run(logdir, "workspace", [moon, "work", "init", ".", str(repo)], work)
    for target in TARGETS:
        args = ["--target", target, "-j", "1", "--frozen", "."]
        run(logdir, f"consumer-check-{target}", [moon, "check", "--deny-warn", *args], work)
        run(logdir, f"consumer-build-{target}", [moon, "build", *args], work)
        output = run(logdir, f"consumer-run-{target}", [moon, "run", *args], work)
        if output.strip() != "CONSUMER_SMOKE_OK":
            raise RuntimeError(f"unexpected consumer output on {target}")
        cli = run(logdir, f"library-cli-{target}", [
            moon, "run", "--target", target, "-j", "1", "--frozen", "cmd/main"
        ], repo)
        if "MoonBit 语言实战" not in cli or "Matches (4)" not in cli or "Error :" in cli:
            raise RuntimeError(f"unexpected demo CLI output on {target}")
        print(f"{target}: check/build/run/CLI OK", flush=True)
    interfaces = [repo / "pkg.generated.mbti", repo / "iregexp/pkg.generated.mbti"]
    before = [hashlib.sha256(p.read_bytes()).hexdigest() for p in interfaces]
    run(logdir, "library-info", [moon, "info", "--frozen"], repo)
    after = [hashlib.sha256(p.read_bytes()).hexdigest() for p in interfaces]
    if before != after:
        raise RuntimeError("library public declarations differ from checked-in declarations")
    (logdir / "interfaces.sha256").write_text("\n".join(f"{h}  {p.relative_to(repo)}" for h,p in zip(after,interfaces))+"\n")
    print("All four external consumer and demo targets passed; public declarations unchanged.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, default=DEFAULT_REPO)
    parser.add_argument("--workdir", type=Path, help="new (non-existing) directory for consumer and evidence")
    parser.add_argument("--moon", default=os.environ.get("MOON_BIN", "moon"))
    args = parser.parse_args()
    if args.workdir:
        args.workdir.mkdir(parents=True, exist_ok=False)
        check_consumer(args.library,args.workdir,args.moon)
    else:
        with tempfile.TemporaryDirectory(prefix="jsonpath-consumer-") as temp:
            check_consumer(args.library,Path(temp),args.moon)


if __name__ == "__main__":
    main()
