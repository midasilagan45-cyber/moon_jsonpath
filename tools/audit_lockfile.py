#!/usr/bin/env python3
"""Reproduce a read-only TypeScript package-lock JSONPath audit on three file/stdio hosts."""
import argparse
import collections
import hashlib
import json
import subprocess
import sys
from pathlib import Path

PIN="472c30604eef217bec1b807a81590f07cd5cad765e57757948606c6b727a3642"
EXPECTED={"dev_versions":397,"optional_versions":39,"install_script_flags":3,"node_engines":279,"integrity_fields":397,"declared_licenses":1}
QUERIES={
"dev_versions":"$.packages[?@.dev==true].version",
"optional_versions":"$.packages[?@.optional==true].version",
"install_script_flags":"$.packages[?@.hasInstallScript==true].hasInstallScript",
"node_engines":"$.packages.*.engines.node",
"integrity_fields":"$.packages.*.integrity",
"declared_licenses":"$.packages.*.license",
}
def literal(k):
    return "['"+k.replace("\\","\\\\").replace("'","\\'")+"']"
def path(*parts):return "$"+''.join(literal(k) for k in parts)
def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON member: {key}")
        result[key] = value
    return result

def typed(v):
    # Distinct JSON types; sorting keys normalizes formatting, not semantics.
    return json.dumps(v,ensure_ascii=False,sort_keys=True,separators=(",",":"),allow_nan=False)
def canon(nodes):
    if not isinstance(nodes, list):
        raise ValueError("expected node list")
    if any(not isinstance(node, dict) or set(node) != {"path", "value"}
           or not isinstance(node["path"], str) for node in nodes):
        raise ValueError("malformed node")
    return collections.Counter((node["path"], typed(node["value"])) for node in nodes)

def oracle(packages):
    out={k:[] for k in QUERIES}
    for k,p in packages.items():
        for mode,flag,key in [("dev_versions","dev","version"),("optional_versions","optional","version"),("install_script_flags","hasInstallScript","hasInstallScript")]:
            if p.get(flag) is True and key in p:out[mode].append({"path":path("packages",k,key),"value":p[key]})
        if isinstance(p.get("engines"),dict) and "node" in p["engines"]:
            out["node_engines"].append({"path":path("packages",k,"engines","node"),"value":p["engines"]["node"]})
        for mode,key in [("integrity_fields","integrity"),("declared_licenses","license")]:
            if key in p:out[mode].append({"path":path("packages",k,key),"value":p[key]})
    return out
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--input',type=Path,required=True);p.add_argument('--library',type=Path,default=Path(__file__).resolve().parents[1])
    p.add_argument('--moonrun',required=True);p.add_argument('--node',default='node')
    p.add_argument('--out',type=Path,required=True);a=p.parse_args()
    src=a.input.resolve();raw=src.read_bytes();a.out.mkdir(parents=True,exist_ok=False)
    if hashlib.sha256(raw).hexdigest()!=PIN:raise SystemExit("unexpected pinned input SHA")
    pkgs=json.loads(raw)["packages"]
    expected=oracle(pkgs)
    if len(pkgs)!=398 or {k:len(v) for k,v in expected.items()}!=EXPECTED:raise SystemExit("oracle mismatch")
    policy=a.out/'read-only-policy.json';policy.write_text(json.dumps({"fs":{"read":[str(src.parent)]}}))
    artifacts={t:a.library.resolve()/f"_build/{t}/release/build/cmd/query/query.{ext}" for t,ext in [("js","js"),("native","exe"),("wasm","wasm")]}
    commands={"js":[a.node,str(artifacts['js'])],"native":[str(artifacts['native'])],"wasm":[a.moonrun,"--policy",str(policy.resolve()),str(artifacts['wasm']),"--"]}
    receipts=[]
    for t,base in commands.items():
        for source in ["file","stdin"]:
            for name,q in QUERIES.items():
                args=base+["--query",q,"--mode","nodes"]+(["--file",str(src)] if source=="file" else ["--stdin"])
                proc=subprocess.run(args,input=raw if source=="stdin" else b"",capture_output=True,timeout=120)
                try:
                    got=json.loads(proc.stdout, object_pairs_hook=unique_object)
                    good=proc.returncode==0 and not proc.stderr and canon(got)==canon(expected[name]) and len(got)==len(expected[name])
                    count=len(got) if isinstance(got,list) else -1
                except (ValueError,TypeError,KeyError):good=False;count=-1
                rec=dict(target=t,source=source,case=name,query=q,actual=count,expected=EXPECTED[name],status='pass' if good else 'fail',exit=proc.returncode,
                         stdout_sha256=hashlib.sha256(proc.stdout).hexdigest(),stderr=proc.stderr.decode("utf-8","replace")[:500])
                receipts.append(rec);print(json.dumps(rec),flush=True)
                if not good:(a.out/f"{t}-{source}-{name}-failure.json").write_bytes(proc.stdout)
    keys={(x["target"],x["source"],x["case"]) for x in receipts}
    passed=len(receipts)==36==len(keys) and all(x["status"]=="pass" for x in receipts)
    summary={"status":"pass" if passed else "fail","total":len(receipts),"passed":sum(x["status"]=="pass" for x in receipts),"expected_per_host_route":sum(EXPECTED.values()),"source_sha256":PIN,
             "artifacts":{k:hashlib.sha256(path.read_bytes()).hexdigest() for k,path in artifacts.items()}}
    (a.out/'results.json').write_text(json.dumps(receipts,indent=2)+"\n")
    (a.out/'summary.json').write_text(json.dumps(summary,indent=2)+"\n")
    print(json.dumps(summary));return 0 if passed else 1
if __name__=='__main__':sys.exit(main())
