"""Independent file/stdin byte-boundary verification for the public query CLI.

Synthetic fixtures place UTF-8 scalars, escaped surrogates and CRLF around
64 KiB boundaries. The oracle checks values, exit codes, physical error lines
and preservation of earlier JSONL output. No remote data or network requests.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from dataclasses import dataclass

CHUNK = 65536
TARGETS = ("js", "native", "wasm")


@dataclass(frozen=True)
class Case:
    name: str
    data: bytes
    jsonl: bool
    expected: object
    code: int = 0
    kind: str | None = None
    line: int | None = None


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()


def frame(token, offset, prefix=b""):
    """Place token at an exact zero-based byte offset in a JSON document."""
    beginning = b'{"pad":"'
    before = b'","v":"'
    padding = offset - len(prefix) - len(beginning) - len(before)
    assert padding >= 0
    data = prefix + beginning + b"x" * padding + before + token + b'"}'
    assert data[offset:offset + len(token)] == token
    return data


def good(name, data, jsonl):
    if jsonl:
        expected = [
            {"line": i + 1, "result": [json.loads(record)["v"]]}
            for i, record in enumerate(data.split(b"\n"))
            if record
        ]
    else:
        expected = [json.loads(data)["v"]]
    return Case(name, data, jsonl, expected)


def fixtures():
    cases = []
    prefix = encode({"v": "first"}) + b"\n"
    for symbol, tag in [("é", "two"), ("中", "three"), ("🧭", "four")]:
        token = symbol.encode()
        for split in range(1, len(token)):
            offset = CHUNK - split
            cases.append(good(f"{tag}-split-{split}-document", frame(token, offset), False))
            data = frame(token, offset, prefix) + b"\r\n" + encode({"v": "last"})
            cases.append(good(f"{tag}-split-{split}-jsonl", data, True))

    for split in (1, 5, 6, 7, 11):
        data = frame(b"\\ud83e\\udded", CHUNK - split)
        cases.append(good(f"escaped-surrogate-{split}", data, False))

    # CR is the last byte of the first block, LF the first of the next.
    data = frame(b"Z", CHUNK - 4, prefix) + b"\r\n" + encode({"v": "last"})
    assert data[CHUNK - 1:CHUNK + 1] == b"\r\n"
    cases.append(good("split-crlf", data, True))

    # Malformed UTF-8 at a boundary must stop before emitting the bad record.
    invalid = [
        ("bad-continuation", b"\xe2(\xa1"),
        ("overlong", b"\xc0\xaf"),
        ("surrogate-byte", b"\xed\xa0\x80"),
        ("too-large", b"\xf4\x90\x80\x80"),
    ]
    prior = [{"line": 1, "result": ["first"]}]
    for name, token in invalid:
        data = frame(token, CHUNK - 1, prefix) + b"\n" + encode({"v": "never"})
        cases.append(Case(name + "-jsonl", data, True, prior, 3, "invalid_utf8", 2))
        cases.append(Case(name + "-document", frame(token, CHUNK - 1), False, None, 3, "invalid_utf8"))

    data = prefix + b" " * (CHUNK - 1 - len(prefix)) + b"\xf0\x9f"
    cases.append(Case("truncated-terminal-utf8", data, True, prior, 3, "invalid_utf8", 2))

    # Position the forbidden later-line BOM so its bytes span two blocks.
    pad = CHUNK - 2 - len(encode({"v": "first", "pad": ""})) - 1
    first = encode({"v": "first", "pad": "x" * pad}) + b"\n"
    assert len(first) == CHUNK - 2
    data = first + b"\xef\xbb\xbf" + encode({"v": "never"}) + b"\n"
    cases.append(Case("later-split-bom", data, True, prior, 4, "invalid_json", 2))
    assert len(cases) == 28
    return cases


def run_case(case, target, source, path, command, repo):
    args = (["--jsonl"] if case.jsonl else []) + ["--query", "$.v", "--mode", "values"]
    args += ["--file", str(path)] if source == "file" else ["--stdin"]
    data = case.data if source == "stdin" else b""
    actual = diagnostic = None
    errors = []
    try:
        proc = subprocess.run(
            command + args, input=data, cwd=repo, capture_output=True, timeout=90
        )
        rc, stdout, stderr = proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired as exc:
        rc, stdout, stderr = None, exc.stdout or b"", exc.stderr or b""
        errors.append("process timeout")
    if rc != case.code:
        errors.append(f"exit {rc} != {case.code}")
    try:
        if case.jsonl:
            actual = [json.loads(row) for row in stdout.splitlines()]
        else:
            actual = json.loads(stdout) if stdout else None
        if actual != case.expected:
            errors.append("output mismatch")
    except (ValueError, UnicodeError) as exc:
        errors.append("output parse: " + type(exc).__name__)
    if case.code:
        try:
            diagnostic = json.loads(stderr)["error"]
            if (
                diagnostic["kind"] != case.kind
                or diagnostic["exit_code"] != case.code
                or (case.line is not None and diagnostic.get("line") != case.line)
            ):
                errors.append("diagnostic mismatch")
        except (ValueError, UnicodeError, KeyError, TypeError) as exc:
            errors.append("diagnostic parse: " + type(exc).__name__)
    elif stderr:
        errors.append("unexpected stderr")
    return {
        "case": case.name,
        "target": target,
        "source": source,
        "bytes": len(case.data),
        "input_sha256": hashlib.sha256(case.data).hexdigest(),
        "status": "fail" if errors else "pass",
        "errors": errors,
        "exit": rc,
        "actual": actual,
        "expected": case.expected,
        "diagnostic": diagnostic,
        "stderr_excerpt": stderr[:300].decode("utf-8", "replace"),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--workdir", type=Path, help="new evidence directory; default is retained temporary directory")
    parser.add_argument("--moon", default=os.environ.get("MOON_BIN", "moon"))
    parser.add_argument("--moonrun", default=os.environ.get("MOONRUN_BIN", "moonrun"))
    parser.add_argument("--node", default=os.environ.get("NODE_BIN", "node"))
    args = parser.parse_args()
    repo = args.library.resolve()
    if args.workdir:
        work = args.workdir.resolve()
        work.mkdir(parents=True, exist_ok=False)
    else:
        work = Path(tempfile.mkdtemp(prefix="jsonpath-io-boundary-"))
    print("Evidence:", work, flush=True)
    inputs = work / "fixtures"
    inputs.mkdir()
    policy = work / "read-only.json"
    policy.write_text(json.dumps({"fs": {"read": [str(inputs)]}}), encoding="utf-8")
    moon, moonrun, node = map(shutil.which, [args.moon, args.moonrun, args.node])
    if not (moon and moonrun and node):
        raise RuntimeError("MoonBit SDK and Node.js must be on PATH")
    commands = {}
    artifact_hashes = {}
    for target in TARGETS:
        build = subprocess.run(
            [moon, "build", "--release", "--target", target, "--frozen",
             "--deny-warn", "-j", "1", "cmd/query"],
            cwd=repo, capture_output=True, timeout=600,
        )
        (work / f"build-{target}.log").write_bytes(build.stdout + build.stderr)
        if build.returncode:
            raise RuntimeError(f"{target} build failed; see {work}")
        ext = {"js": "js", "native": "exe", "wasm": "wasm"}[target]
        artifact = repo / f"_build/{target}/release/build/cmd/query/query.{ext}"
        artifact_hashes[target] = hashlib.sha256(artifact.read_bytes()).hexdigest()
        commands[target] = {
            "js": [node, str(artifact)],
            "native": [str(artifact)],
            "wasm": [moonrun, "--policy", str(policy), str(artifact), "--"],
        }[target]

    cases = fixtures()
    records = []
    with (work / "results.jsonl").open("x", encoding="utf-8") as raw:
        for case in cases:
            path = inputs / (case.name + ".json")
            path.write_bytes(case.data)
            for target in TARGETS:
                for source in ("file", "stdin"):
                    record = run_case(case, target, source, path, commands[target], repo)
                    raw.write(json.dumps(record, ensure_ascii=False) + "\n")
                    raw.flush()
                    records.append(record)
                    print(case.name, target, source, record["status"], flush=True)
    failures = [row for row in records if row["status"] == "fail"]
    counts = {
        target: {
            "pass": sum(row["target"] == target and row["status"] == "pass" for row in records),
            "total": sum(row["target"] == target for row in records),
        }
        for target in TARGETS
    }
    summary = {
        "status": "fail" if failures else "pass",
        "counts": counts,
        "cases": len(cases),
        "total": len(records),
        "artifact_sha256": artifact_hashes,
        "failure": failures,
    }
    (work / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(counts, flush=True)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
