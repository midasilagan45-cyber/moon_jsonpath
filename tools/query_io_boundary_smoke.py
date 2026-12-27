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
from json_value_equal import json_value_equal

CHUNK = 65536
TARGETS = ("js", "native", "wasm")
SOURCES = ("file", "stdin")
EXPECTED_CASES = 28
EXPECTED_TOTAL = 168
FIXTURE_MANIFEST_SHA256 = "2d591db0a01c49d9cffc4e0bfd8c8125c9c15f9ef38b05de05b61c9ba046c07d"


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
    if padding < 0:
        raise ValueError("fixture token offset precedes its prefix")
    data = prefix + beginning + b"x" * padding + before + token + b'"}'
    if data[offset:offset + len(token)] != token:
        raise ValueError("fixture token is not at the prescribed byte offset")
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
    if data[CHUNK - 1:CHUNK + 1] != b"\r\n":
        raise ValueError("CRLF fixture must straddle the block boundary")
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
    if len(first) != CHUNK - 2:
        raise ValueError("BOM fixture must straddle the block boundary")
    data = first + b"\xef\xbb\xbf" + encode({"v": "never"}) + b"\n"
    cases.append(Case("later-split-bom", data, True, prior, 4, "invalid_json", 2))
    validate_cases(cases)
    return cases


def validate_cases(cases):
    names = [case.name for case in cases]
    if len(names) != EXPECTED_CASES or len(set(names)) != EXPECTED_CASES:
        raise ValueError(f"expected {EXPECTED_CASES} distinct prescribed byte fixtures")
    manifest = [
        {"name": case.name, "input_sha256": hashlib.sha256(case.data).hexdigest(),
         "jsonl": case.jsonl, "expected": case.expected, "code": case.code,
         "kind": case.kind, "line": case.line}
        for case in cases
    ]
    encoded = json.dumps(manifest, ensure_ascii=True, sort_keys=True, separators=(",", ":")).encode()
    if hashlib.sha256(encoded).hexdigest() != FIXTURE_MANIFEST_SHA256:
        raise ValueError("fixed fixture or independent oracle manifest changed")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON member: {key}")
        result[key] = value
    return result


def read_json(raw):
    return json.loads(raw, object_pairs_hook=unique_object)


def same_diagnostic(detail, case):
    return (isinstance(detail, dict) and detail.get("kind") == case.kind
            and type(detail.get("exit_code")) is int and detail["exit_code"] == case.code
            and (case.line is None or (type(detail.get("line")) is int and detail["line"] == case.line)))


def matrix_errors(cases, records):
    """Check the full process matrix even when Python assertions are disabled."""
    validate_cases(cases)
    expected = {(case.name, target, source) for case in cases
                for target in TARGETS for source in SOURCES}
    actual = [(row.get("case"), row.get("target"), row.get("source")) for row in records]
    extras = set(actual) - expected
    missing = expected - set(actual)
    errors = []
    if len(records) != EXPECTED_TOTAL:
        errors.append(f"expected {EXPECTED_TOTAL} process records, got {len(records)}")
    if len(set(actual)) != len(actual):
        errors.append("duplicate process keys")
    if missing:
        errors.append(f"{len(missing)} missing process keys")
    if extras:
        errors.append(f"{len(extras)} unexpected process keys")
    if any(row.get("status") not in ("pass", "fail") for row in records):
        errors.append("invalid process status")
    by_name = {case.name: case for case in cases}
    for row in records:
        if row.get("status") != "pass" or row.get("case") not in by_name:
            continue
        case = by_name[row["case"]]
        # A recorded pass must still agree with the frozen independent oracle.
        if (
            row.get("input_sha256") != hashlib.sha256(case.data).hexdigest()
            or type(row.get("exit")) is not int or row["exit"] != case.code
            or not json_value_equal(row.get("actual"), case.expected)
            or row.get("errors") != []
        ):
            errors.append(f"inconsistent recorded pass: {case.name}/{row.get('target')}/{row.get('source')}")
        if case.code:
            detail = row.get("diagnostic")
            if not same_diagnostic(detail, case):
                errors.append(f"inconsistent error pass: {case.name}/{row.get('target')}/{row.get('source')}")
    return errors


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
            actual = [read_json(row) for row in stdout.splitlines()]
        else:
            actual = read_json(stdout) if stdout else None
        if not json_value_equal(actual, case.expected):
            errors.append("output mismatch")
    except (ValueError, UnicodeError) as exc:
        errors.append("output parse: " + type(exc).__name__)
    if case.code:
        try:
            diagnostic = read_json(stderr)["error"]
            if not same_diagnostic(diagnostic, case):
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
    # Freeze and validate the prescribed fixtures before any builds.
    cases = fixtures()
    validate_cases(cases)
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

    records = []
    with (work / "results.jsonl").open("x", encoding="utf-8") as raw:
        for case in cases:
            path = inputs / (case.name + ".json")
            path.write_bytes(case.data)
            for target in TARGETS:
                for source in SOURCES:
                    record = run_case(case, target, source, path, commands[target], repo)
                    raw.write(json.dumps(record, ensure_ascii=False) + "\n")
                    raw.flush()
                    records.append(record)
                    print(case.name, target, source, record["status"], flush=True)
    failures = [row for row in records if row["status"] != "pass"]
    gate_errors = matrix_errors(cases, records)
    counts = {
        target: {
            "pass": sum(row["target"] == target and row["status"] == "pass" for row in records),
            "total": sum(row["target"] == target for row in records),
        }
        for target in TARGETS
    }
    summary = {
        "status": "fail" if failures or gate_errors else "pass",
        "counts": counts,
        "cases": len(cases),
        "total": len(records),
        "artifact_sha256": artifact_hashes,
        "fixture_manifest_sha256": FIXTURE_MANIFEST_SHA256,
        "failure": failures,
        "matrix_errors": gate_errors,
    }
    (work / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(counts, flush=True)
    return 1 if failures or gate_errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
