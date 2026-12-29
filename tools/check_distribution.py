#!/usr/bin/env python3
"""Verify the actual Mooncakes ZIP, then build the documented app against it."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import shlex
from stat import S_ISLNK
import subprocess
from tempfile import TemporaryDirectory
import zipfile

from bench_support import OWN, ROOT, install, verified
from query_cli_smoke import TARGETS

# Keep the installation guide separate from archived 0.3.3 benchmarks.
VERSION = "0.4.0"
CHECKSUM = "3d52c51beb38ab0bf7b67fc101b7b87ef43033aab7bfc7953af4f1318b0c2e29"
DISTRIBUTION = f"{OWN}@{VERSION}"

# Development tools and historical evidence stay in Git. The independently
# computed list below deliberately does not read the .moonignore patterns.
REQUIRED = {
    "moon.mod", "moon.pkg", "pkg.generated.mbti", "iregexp/moon.pkg",
    "iregexp/README.md", "iregexp/pkg.generated.mbti", "internal/decimal/moon.pkg",
    "internal/decimal/normalize.mbt", "cmd/query/moon.pkg", "cmd/query/jsonl.mbt",
    "cmd/main/main.mbt", "examples/iregexp/main.mbt", "examples/payment-traces.jsonl",
    "examples/catalog.json", "examples/environments.json", "LICENSE", "NOTICE",
    "third_party/jsonpath-cts/LICENSE", "third_party/jsonpath-cts/NOTICE",
    "third_party/unicode/LICENSE.txt", "MOONCAKES.md",
}


def inventory(paths):
    selected = set()
    for name in paths:
        path = Path(name)
        if (name in REQUIRED or path.parts[0] in ("iregexp", "examples", "internal", "third_party")
                or name.startswith(("cmd/query/", "cmd/main/"))
                or "/" not in name and name.endswith(".mbt")):
            selected.add(name)
    if not REQUIRED <= selected:
        raise ValueError(f"Required files absent from Git: {sorted(REQUIRED - selected)}")
    return selected


def validate(archive, root, expected):
    with zipfile.ZipFile(archive) as z:
        names = z.namelist()
        if sorted(names) != sorted(expected):
            raise ValueError(f"Unexpected package inventory. Missing {sorted(expected - set(names))}, "
                             f"extra {sorted(set(names) - expected)}, duplicates {len(names) - len(set(names))}")
        for item in z.infolist():
            name = item.filename
            src = root / name
            if (Path(name).is_absolute() or ".." in Path(name).parts or "\\" in name
                    or S_ISLNK(item.external_attr >> 16) or src.is_symlink()
                    or not src.resolve().is_relative_to(root.resolve())):
                raise ValueError(f"Unsafe package path: {name}")
            if item.file_size != src.stat().st_size or z.read(item) != src.read_bytes():
                raise ValueError(f"Different package bytes: {name}")


def install_distribution(out, archive):
    # Fail closed before extracting files or starting a compiler. This tree
    # must be outside the app: the SDK synchronizes its own .mooncakes tree.
    data = verified(archive.read_bytes(), CHECKSUM, DISTRIBUTION)
    install(out, {OWN: data})
    return out / ".mooncakes" / OWN


def guide(markdown, version):
    blocks = re.findall(r"^```(moonbit|text|sh|json)\n(.*?)^```$", markdown, re.M | re.S)
    if [kind for kind, _ in blocks] != ["sh", "json", "moonbit", "sh", "moonbit", "moonbit", "text"]:
        raise ValueError("Expected the CLI and the complete consumer example in MOONCAKES.md")
    cli, expected, mod, add, pkg, program, stdout = [v for _, v in blocks]
    args = shlex.split(cli.replace("\\\n", " "))
    if (args[:2] != ["moonx", f"{OWN}/cmd/query@{version}"]
            or markdown.count("`moon run --target js --frozen .`") != 1
            or shlex.split(add) != ["moon", "add", f"{OWN}@{version}"]
            or args[2::2] != ["--query", "--json", "--mode"] or len(args) != 8 or args[-1] != "nodes"):
        raise ValueError("Unexpected installation or query command")
    # Compare the advertised result against an independent expectation.
    if (json.loads(expected) != [{"path": "$['spans'][1]['service']", "value": "pay-db"}]
            or stdout != '["pay-db"]\n[]\n'):
        raise ValueError("Unexpected guide output")
    return args[2:], expected, mod, pkg, program, stdout


def run(folder, *args):
    p = subprocess.run(["moon", *args], cwd=folder, text=True, encoding="utf-8",
                       capture_output=True, timeout=240)
    if p.returncode:
        raise RuntimeError(f"moon {args} exited {p.returncode}\n{p.stdout}{p.stderr}")
    return p.stdout


def exercise(root, target, *, exact=False):
    manifest = (root / "moon.mod").read_text(encoding="utf-8")
    match = re.search(r'^version\s*=\s*"(\d+\.\d+\.\d+)"$', manifest, re.M)
    if not match or 'readme = "MOONCAKES.md"' not in manifest or f'name = "{OWN}"' not in manifest:
        raise ValueError("Expected the public module, version and packaged guide")
    version = match.group(1)
    if version != VERSION:
        raise ValueError("Different release version in moon.mod and guide")
    tracked = subprocess.check_output(["git", "ls-files", "-z"], cwd=root)
    expected = inventory(tracked.decode("utf-8").rstrip("\0").split("\0"))
    with TemporaryDirectory() as temp:
        out = Path(temp)
        build = out / "build"
        run(root, "package", "--list", "--frozen", "--target-dir", str(build))
        name = f"{OWN.replace('/', '-')}-{version}.zip"
        archive = build / "publish" / name
        validate(archive, root, expected)
        print(name, len(expected), "files", archive.stat().st_size, "bytes", sha256(archive.read_bytes()).hexdigest())
        if exact:
            verified(archive.read_bytes(), CHECKSUM, DISTRIBUTION)
        lib, app = out / "unpacked", out / "consumer"
        with zipfile.ZipFile(archive) as z:
            z.extractall(lib)
        cmd, result, mod, pkg, program, stdout = guide(
            (lib / "MOONCAKES.md").read_text(encoding="utf-8"), version)
        # Only the packaged tree is a workspace member. No network or registry.
        app.mkdir()
        (app / "moon.mod").write_text(mod + f'\nimport {{\n  "{OWN}@{version}",\n}}\n', encoding="utf-8")
        (app / "moon.pkg").write_text(pkg, encoding="utf-8")
        (app / "main.mbt").write_text(program, encoding="utf-8")
        run(app, "work", "init", ".", str(lib))
        for backend in TARGETS if target == "all" else [target]:
            args = ["run", "--target", backend, "--frozen", "--deny-warn", "-j", "1"]
            if run(app, *args, ".") != stdout:
                raise ValueError(f"{backend} unexpected consumer output")
            if run(lib, *args, "cmd/query", "--", *cmd) != result:
                raise ValueError(f"{backend} unexpected CLI output")
            print(backend, "packaged consumer and CLI passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", default="all", choices=(*TARGETS, "all"))
    parser.add_argument("--exact", action="store_true",
                        help="Also require the recorded release ZIP digest (same SDK and line endings)")
    args = parser.parse_args()
    exercise(ROOT, args.target, exact=args.exact)
