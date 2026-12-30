#!/usr/bin/env python3
"""Verify the actual Mooncakes ZIP, then build the documented app against it."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re
import shlex
from stat import S_IFMT, S_IFREG, S_ISLNK
import subprocess
from tempfile import TemporaryDirectory
import zipfile

from bench_support import OWN, ROOT, install, verified
from query_cli_smoke import TARGETS

# Keep the installation guide separate from archived 0.3.3 benchmarks.
VERSION = "0.4.0"
CHECKSUM = "be3bead56c024c93f063c135a2ae5fd5aeac9124ae82da6eacc6231f0a704776"
CONTENT_SHA256 = "238e56b34bceff4b94375cd47d0f8dd7d2c9189055780d14bea3128c71f18217"
DISTRIBUTION = f"{OWN}@{VERSION}"

# Development tools and historical evidence stay in Git. The independently
# computed list below deliberately does not read the .moonignore patterns.
REQUIRED = {
    "moon.mod", "moon.pkg", "pkg.generated.mbti", "iregexp/moon.pkg",
    "iregexp/README.md", "iregexp/pkg.generated.mbti", "iregexp/run_plan.mbt", "internal/decimal/moon.pkg",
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


def content_digest(data):
    """Hash the exact set of regular files, ignoring ZIP order and mode bits."""
    if len(data) > 2_000_000:
        raise ValueError("ZIP too large")
    digest = sha256()
    with zipfile.ZipFile(BytesIO(data)) as z:
        entries = z.infolist()
        if (len(entries) > 512 or len(set(z.namelist())) != len(entries)
                or sum(e.file_size for e in entries) > 2_000_000):
            raise ValueError("Duplicate members or excessive package size")
        for item in sorted(entries, key=lambda e: e.filename):
            name = item.filename
            if (item.orig_filename != name or not re.fullmatch(r"[a-zA-Z0-9._/-]+", name)
                    or any(part in ("", ".", "..") for part in name.split("/"))
                    or S_IFMT(item.external_attr >> 16) not in (0, S_IFREG)
                    or item.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)
                    or item.flag_bits & 1):
                raise ValueError(f"Unexpected ZIP entry: {name}")
            digest.update(name.encode("utf-8") + b"\0" + sha256(z.read(item)).digest())
    return digest.hexdigest()


def install_distribution(out, archive, *, repacked=False):
    # Fail closed before extracting or compiling. Never resolve a package
    # merely because its declared version matches the registry version.
    with archive.open("rb") as stream:
        data = stream.read(2_000_001)
    if repacked:
        if content_digest(data) != CONTENT_SHA256:
            raise ValueError(f"Content SHA-256 mismatch for {DISTRIBUTION}")
        print(f"Local rebuild · verified content SHA-256 {CONTENT_SHA256}")
    else:
        verified(data, CHECKSUM, DISTRIBUTION)
    # Keep these sources outside the comparison project's own .mooncakes,
    # which the SDK can replace while resolving dependency versions.
    install(out, {OWN: data})
    actual = sha256(data).hexdigest()
    print(f"{DISTRIBUTION} · ZIP SHA-256 {actual}")
    return out / ".mooncakes" / OWN, actual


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
        data = archive.read_bytes()
        print(name, len(expected), "files", len(data), "bytes", sha256(data).hexdigest())
        print("Content SHA-256", content_digest(data))
        if exact:
            verified(data, CHECKSUM, DISTRIBUTION)
            if content_digest(data) != CONTENT_SHA256:
                raise ValueError("Recorded archive and content digests disagree")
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
                        help="Also require the recorded release ZIP digest (including entry order and metadata)")
    args = parser.parse_args()
    exercise(ROOT, args.target, exact=args.exact)
