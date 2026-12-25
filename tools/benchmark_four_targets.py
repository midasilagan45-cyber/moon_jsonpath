#!/usr/bin/env python3
"""Run the existing release benchmarks on all four targets, recording raw results.

Workloads are deterministic generated JSON, not production datasets. Runtime query
timing excludes construction and process start; regex timing includes full path
verification. Other workloads verify result counts. Compare only identical rows.
"""
import argparse, hashlib, json, os, pathlib, re, shutil, statistics, subprocess
P=pathlib.Path
TARGETS=("js","wasm","wasm-gc","native")
CASES=(("traversal_bench","moderate"),("traversal_bench","wide"),("traversal_bench","deep"),("regex_cache_bench","fixed_literal"),("regex_cache_bench","dynamic_repeat"),("regex_cache_bench","unique"))
def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo",type=P,default=P(__file__).resolve().parents[1])
    ap.add_argument("--out",type=P,required=True)
    ap.add_argument("--trials",type=int,default=7)
    ap.add_argument("--skip-build",action="store_true",help="Use previously built exact release artifacts; record their hashes.")
    args=ap.parse_args()
    if args.trials<3: ap.error("at least three trials are required")
    repo=args.repo.resolve(); out=args.out.resolve()
    if repo==out or repo in out.parents: ap.error("output must be outside source tree")
    out.mkdir(parents=True,exist_ok=False)
    moon=shutil.which("moon"); moonrun=shutil.which("moonrun"); node=shutil.which("node")
    if not all((moon,moonrun,node)): ap.error("moon, moonrun and node must be on PATH")
    artifact={}
    try:
        top=P(subprocess.check_output(["git","rev-parse","--show-toplevel"],cwd=repo,text=True,stderr=subprocess.DEVNULL).strip()).resolve()
        source_commit=subprocess.check_output(["git","rev-parse","HEAD"],cwd=repo,text=True,stderr=subprocess.DEVNULL).strip() if top==repo else None
    except subprocess.CalledProcessError:
        source_commit=None
    sdk=[line.split(" /",1)[0] for line in subprocess.check_output([moon,"version","--all"],text=True).splitlines()]
    meta={"trials":args.trials,"source_commit":source_commit,"sdk":sdk,"node":subprocess.check_output([node,"--version"],text=True).strip(),"platform":os.uname().machine,"affinity":sorted(os.sched_getaffinity(0)) if hasattr(os,"sched_getaffinity") else None,
        "source_sha256":{},"artifacts":{}}
    for package in sorted(set(p for p,_ in CASES)):
        for src in ("main.mbt","moon.pkg"):
            rel=f"cmd/{package}/{src}"; meta["source_sha256"][rel]=hashlib.sha256((repo/rel).read_bytes()).hexdigest()
        for target in TARGETS:
            if not args.skip_build:
                with (out/f"build-{package}-{target}.log").open("wb") as log:
                    subprocess.run([moon,"build","--release","--target",target,"--frozen","--deny-warn","-j","1",f"cmd/{package}"],cwd=repo,stdout=log,stderr=subprocess.STDOUT,check=True)
            ext={"js":"js","wasm":"wasm","wasm-gc":"wasm","native":"exe"}[target]
            f=repo/f"_build/{target}/release/build/cmd/{package}/{package}.{ext}"
            meta["artifacts"][f"{target}/{package}"]=hashlib.sha256(f.read_bytes()).hexdigest()
            artifact[target,package]=[node,str(f)] if target=="js" else [moonrun,str(f)] if target in ("wasm","wasm-gc") else [str(f)]
    (out/"meta.json").write_text(json.dumps(meta,indent=2)+"\n")
    results=[]
    with (out/"samples.jsonl").open("w") as logs:
        for i in range(args.trials):
            for package,case in CASES:
                order=TARGETS[i%4:]+TARGETS[:i%4]
                for target in order:
                    p=subprocess.run(artifact[target,package],cwd=repo,env={**os.environ,"JSONPATH_BENCH_CASE":case},capture_output=True,text=True,timeout=120)
                    fields=dict(re.findall(r"(\w+)=([^\s]+)",p.stdout))
                    rec={"trial":i+1,"package":package,"case":case,"target":target,"returncode":p.returncode,"stdout":p.stdout,"stderr":p.stderr}
                    logs.write(json.dumps(rec)+"\n"); logs.flush()
                    if p.returncode!=0 or fields.get("case")!=case or float(fields.get("us_per_query","0"))<=0:
                        raise RuntimeError(f"benchmark failed: {rec}")
                    if package=="regex_cache_bench" and fields.get("correct")!=fields.get("repeats"):
                        raise RuntimeError(f"incorrect regex result: {rec}")
                    results.append({**rec,"us":float(fields["us_per_query"])})
    summary=[]
    for package,case in CASES:
        for target in TARGETS:
            values=[x["us"] for x in results if x["case"]==case and x["target"]==target]
            summary.append(dict(case=case,target=target,median_us=round(statistics.median(values),3),min_us=round(min(values),3),max_us=round(max(values),3),pass_count=len(values)))
    (out/"summary.json").write_text(json.dumps(summary,indent=2)+"\n")
    print(json.dumps(summary,indent=2))
if __name__=="__main__": main()
