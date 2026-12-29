"""Pinned public Mooncakes inputs for optional external comparisons."""
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
OWN = "midasilagan45-cyber/jsonpath"
PEER = "moonbitstack/moonjson"
LOCK = {
    OWN: ("0.3.3", "172d267cb61fb6253ea8858be5592d8c70501b8eef2b1cd944d0f69bedf8ebb9"),
    PEER: ("0.8.0", "5c1c86ed7400267092265d59b7477a5b657df7442cfb4397cd12555eb740ad74"),
    "moonbitstack/moonbase": ("0.9.0", "a30131d1441856a507d34a41b39062c75e303c01fbe227e01d5b5a4f46ca3558"),
    "moonbitstack/moonknob": ("0.5.0", "383219a93b3e5b549baba257d99564a5036940f54ef2dfe3bc9523eb6c13c8e1"),
    "moonbitstack/moonucd": ("0.4.0", "28cad555d10d7b16a360b482d7897ffa351ac6f5e2b5d4595080f2d4da999975"),
}


def verified(data, digest, name):
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"SHA-256 mismatch for {name}")
    return data


def fresh(path):
    out = path.resolve()
    if out.is_relative_to(ROOT):
        raise ValueError("Choose a new output directory outside the checkout")
    out.mkdir(parents=True, exist_ok=False)
    return out


def dependency(name):
    return f"{name}@{LOCK[name][0]}"


def archives(out, offline, include_own=False, *, include_peer=True):
    """Use moon only for fetching. Never build against the bootstrap directory."""
    requested = ([PEER] if include_peer else []) + ([OWN] if include_own else [])
    if not requested:
        raise ValueError("Select at least one benchmark package")
    if not offline:
        temp = out / "bootstrap"
        temp.mkdir()
        (temp / "moon.mod").write_text('name = "audit/download"\nversion = "0.0.1"\n')
        (temp / "moon.pkg").write_text("")
        for name in requested:
            subprocess.run(["moon", "add", dependency(name)], cwd=temp, check=True, timeout=180)

    registry = Path(os.environ.get("MOON_HOME", Path.home() / ".moon")) / "registry"
    packages = {}
    for name, (version, digest) in LOCK.items():
        if (name == OWN and not include_own) or (name != OWN and not include_peer):
            continue
        idx = registry / "index" / "user" / f"{name}.index"
        rows = [json.loads(row) for row in idx.read_text(encoding="utf-8").splitlines()]
        rows = [r for r in rows if r["name"] == name and r["version"] == version]
        if len(rows) != 1 or rows[0].get("yanked") or rows[0]["checksum"] != digest:
            raise ValueError(f"Unexpected registry record for {name}@{version}")
        path = registry / "cache" / name / f"{version}.zip"
        packages[name] = verified(path.read_bytes(), digest, name)
    return packages


def install(project, packages):
    project = project.resolve()
    for name, data in packages.items():
        dst = project / ".mooncakes" / name
        dst.mkdir(parents=True, exist_ok=False)
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            for entry in archive.infolist():
                if entry.is_dir():
                    continue
                path = (dst / entry.filename).resolve()
                if not path.is_relative_to(dst):
                    raise ValueError("Unexpected archive path")
                path.parent.mkdir(parents=True, exist_ok=True)
                with path.open("xb") as stream:
                    stream.write(archive.read(entry))


def artifact(root, filename):
    # Linear Wasm release builds also leave a hidden .unoptimized.wasm file.
    matches = [p for p in root.rglob(filename) if p.is_file()]
    if len(matches) != 1:
        raise RuntimeError(f"Expected one {filename} under {root}, got {len(matches)}")
    return matches[0]


def build(project, target, name):
    subprocess.run(["moon", "build", ".", "--target", target, "--release", "--frozen",
                    "--deny-warn", "-j", "1"], cwd=project, check=True, timeout=480)
    suffix = {"js": ".js", "native": ".exe", "wasm": ".wasm", "wasm-gc": ".wasm"}[target]
    root = project / "_build" / target / "release" / "build"
    binary = artifact(root, name + suffix)
    if target == "js":
        return ["node", str(binary)]
    if target == "native":
        return [str(binary)]
    return ["moonrun", str(binary)]
