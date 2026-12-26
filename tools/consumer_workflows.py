#!/usr/bin/env python3
"""Independent local workspace application: audit a synthetic log/config.

Builds and executes a different MoonBit module importing both public packages
from a local library checkout. No registry or network is involved.
"""
from json_value_equal import json_value_equal
from pathlib import Path
import argparse
import json
import os
import re
import tempfile
from consumer_smoke import run, TARGETS

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
EXPECTED = {
    "alerts": [
        {"path": "$[1]['message']", "value": "队列延迟 🚦"},
        {"path": "$[2]['message']", "value": "disk write failed"},
    ],
    "timeout_services": ["worker"],
    "timeout_paths": ["$['services'][1]['timeout_ms']"],
    "missing_owner": ["legacy"],
    "null_owner": ["worker"],
    "port_8080": ["worker", "legacy"],
    "disabled_services": ["legacy"],
    "reused_query_values": ["second batch 🧭"],
    "regex_code_match": True,
    "path_roundtrip": True,
}


def fixture(name, filename, library):
    # The public checked-in synthetic fixtures are the actual application
    # inputs. Encode them as MoonBit multiline string literals so the
    # consumer application works even on hosts with no filesystem API.
    source = (library / "examples" / filename).read_text(encoding="utf-8")
    json.loads(source)  # fail before building if the fixture is malformed
    literal = "\n".join("    #|" + line for line in source.splitlines())
    return f"///|\nfn {name}() -> Json {{\n  let raw =\n{literal}\n  try! @json.parse(raw, reject_duplicate_keys=true)\n}}\n\n"


def check_workflows(library, work, moon):
    library = library.resolve()
    work = work.resolve()
    manifest = (library / "moon.mod").read_text()
    version = re.search(r'^version\s*=\s*"([^"]+)"', manifest, re.M)
    if not version or not re.search(r'^name\s*=\s*"midasilagan45-cyber/jsonpath"', manifest, re.M):
        raise ValueError("expected midasilagan45-cyber/jsonpath module")
    logs = work / "logs"
    logs.mkdir()
    (work / "moon.mod").write_text(
        'name = "local/jsonpath-audit-consumer"\nversion = "0.1.0"\nimport {\n  '
        + json.dumps("midasilagan45-cyber/jsonpath@" + version.group(1)) + ',\n}\npreferred_target = "wasm-gc"\n'
    )
    (work / "moon.pkg").write_text(
        'import {\n  "moonbitlang/core/json",\n  "midasilagan45-cyber/jsonpath" @jsonpath,\n'
        '  "midasilagan45-cyber/jsonpath/iregexp" @iregexp,\n}\npkgtype(kind: "executable")\n'
    )
    (work / "main.mbt").write_text(
        fixture("load_audit_logs", "audit-log.json", library)
        + fixture("load_service_config", "service-config.json", library)
        + (HERE / "consumer_workflows.mbt.txt").read_text(encoding="utf-8"),
        encoding="utf-8",
    )
    (work / "expected-report.json").write_text(json.dumps(EXPECTED, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    run(logs,"workspace",[moon,"work","init",".",str(library)],work)
    for target in TARGETS:
        args = ["--target",target,"--frozen","-j","1","."]
        run(logs,f"check-{target}",[moon,"check","--deny-warn",*args],work)
        run(logs,f"build-{target}",[moon,"build",*args],work)
        text=run(logs,f"run-{target}",[moon,"run",*args],work)
        actual=json.loads(text)
        if not json_value_equal(actual, EXPECTED):
            raise RuntimeError(f"{target}: report does not agree with expected-report.json")
        (work / f"report-{target}.json").write_text(json.dumps(actual,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
        print(f"{target}: external audit application check/build/run/report OK",flush=True)
    print(json.dumps(EXPECTED,ensure_ascii=False,indent=2))


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--library",type=Path,default=ROOT)
    p.add_argument("--workdir",type=Path,help="new directory for the independent application and evidence")
    p.add_argument("--moon",default=os.environ.get("MOON_BIN","moon"))
    args=p.parse_args()
    if args.workdir:
        args.workdir.mkdir(parents=True,exist_ok=False)
        check_workflows(args.library,args.workdir,args.moon)
    else:
        with tempfile.TemporaryDirectory(prefix="jsonpath-audit-consumer-") as temp:
            check_workflows(args.library,Path(temp),args.moon)


if __name__=="__main__":main()
