#!/usr/bin/env python3
"""Fail-closed regression for the OpenAPI audit (POSIX; no cluster or network)."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--data", type=Path, required=True, help="pinned Kubernetes schema")
args = parser.parse_args()
if os.name != "posix":
    raise SystemExit("This negative-control harness requires a POSIX executable host")
audit = Path(__file__).with_name("real-openapi-audit.py")
data = args.data.resolve()
raw = json.loads(data.read_bytes())
# An independent first-case result of correct length but intentionally wrong value.
rows = []
for p, methods in raw["paths"].items():
    for m, op in methods.items():
        if isinstance(op, dict) and isinstance(op.get("operationId"), str) and op["operationId"].startswith("list"):
            esc = lambda s: "['" + s.replace("\\", "\\\\").replace("'", "\\'") + "']"
            rows.append({"path": "$" + "".join(map(esc, ["paths", p, m, "operationId"])), "value": op["operationId"]})
if not rows:
    raise SystemExit("Negative harness could not construct a nonempty first-case control")
rows[0]["value"] += "_INTENTIONALLY_WRONG"
cases = {
    "nonzero_exit": ("[]", "", 7, "exit=7"),
    "stderr": ("[]", "synthetic fault", 0, "stderr="),
    "invalid_json": ("{", "", 0, "invalid JSON output"),
    "wrong_type": ("{}", "", 0, "expected JSON array"),
    "wrong_count": ("[]", "", 0, "identical paths and values"),
    "wrong_value_same_count": (json.dumps(rows), "", 0, "identical paths and values"),
}
with tempfile.TemporaryDirectory(prefix="openapi-audit-negative-") as temp:
    work = Path(temp)
    fake = work / "fake-query"
    bad_data = work / "wrong-schema.json"
    bad_data.write_text("{}")
    n = 0
    for opt in ([], ["-O"]):
        for case, (stdout, stderr, code, diagnostic) in cases.items():
            # Synthetic stand-in used only to exercise the verifier's rejection gate.
            fake.write_text(f"#!/usr/bin/env python3\nimport sys\nsys.stdout.write({stdout!r})\nsys.stderr.write({stderr!r})\nraise SystemExit({code})\n")
            fake.chmod(0o700)
            out = work / f"mode{len(opt)}-{case}"
            r = subprocess.run([sys.executable, *opt, str(audit), "--data", str(data),
                                "--native", str(fake), "--wasm", str(fake),
                                "--moonrun", str(fake), "--out", str(out)],
                               capture_output=True, text=True, timeout=20)
            if r.returncode == 0 or "PASS" in r.stdout or diagnostic not in r.stderr or (out / "report.json").exists():
                raise SystemExit(f"FAIL: {opt or ['normal']} {case}: exit={r.returncode}, stdout={r.stdout!r}, stderr={r.stderr!r}")
            print(f"REJECTED {opt or ['normal']} {case}")
            n += 1
        out = work / f"mode{len(opt)}-wrong-schema"
        r = subprocess.run([sys.executable, *opt, str(audit), "--data", str(bad_data),
                            "--native", str(fake), "--wasm", str(fake),
                            "--moonrun", str(fake), "--out", str(out)],
                           capture_output=True, text=True, timeout=20)
        if r.returncode == 0 or "PASS" in r.stdout or "input SHA-256 differs" not in r.stderr or out.exists():
            raise SystemExit(f"FAIL: {opt or ['normal']} wrong-schema: exit={r.returncode}, stderr={r.stderr!r}")
        print(f"REJECTED {opt or ['normal']} wrong-schema")
        n += 1
print(f"{n}/{2 * (len(cases) + 1)} intentional faults rejected")
