#!/usr/bin/env python3
"""Build exact local revisions; compare actual compiled-first/exists API.
Retains all timing samples, including late/miss and fallback controls.
Run on one fixed CPU for seven alternating samples using local SDK and Node.
"""
import argparse,hashlib,json,statistics,subprocess,shutil,os
from pathlib import Path
from verify_acceptance import git,snapshot
R=Path(__file__).resolve().parents[1]
CASES=("short_early","short_miss","large_early_all","large_early_one","large_late","large_miss","late_suffix","grouped_early","object_filter","builtin_fallback","pure_control")

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument("--base",required=True)
 p.add_argument("--candidate",default="HEAD")
 p.add_argument("--out",type=Path,required=True)
 p.add_argument("--rounds",type=int,default=7)
 p.add_argument("--cases",nargs="+",choices=CASES,default=list(CASES))
 a=p.parse_args()
 if not 1 <= a.rounds <= 99: p.error("rounds must be in 1..99")
 out=a.out.resolve()
 if out==R or R in out.parents:p.error("use an external output directory")
 out.mkdir(parents=True,exist_ok=False)
 refs={k:git(R,"rev-parse","--verify","--end-of-options",v+"^{commit}").decode().strip() for k,v in (("base",a.base),("candidate",a.candidate))}
 files={"main.mbt":(R/"tools/callback_free_first_benchmark.mbt.txt").read_bytes(),"moon.pkg":(R/"tools/callback_free_first_benchmark.pkg.txt").read_bytes()}
 meta={"refs":refs,"rounds":a.rounds,"cases":a.cases,"fixtures":{k:hashlib.sha256(v).hexdigest() for k,v in files.items()}}
 (out/"metadata.json").write_text(json.dumps(meta,indent=2)+"\n")
 commands={}
 moon,node=shutil.which("moon"),shutil.which("node")
 if not (moon and node):raise RuntimeError("MoonBit and Node not found")
 for label,ref in refs.items():
  tree=out/label;snapshot(R,tree,ref)
  d=tree/"cmd/firstbench";d.mkdir()
  for name,content in files.items():(d/name).write_bytes(content)
  for target in ("js","native"):
   with (out/f"build-{label}-{target}.log").open("wb") as f:
    subprocess.run([moon,"build","--target",target,"--release","--deny-warn","--frozen","-j","1","cmd/firstbench"],cwd=tree,stdout=f,stderr=subprocess.STDOUT,check=True)
   b=tree/f"_build/{target}/release/build/cmd/firstbench"
   commands[label,target]=[node,str(b/"firstbench.js")] if target=="js" else [str(b/"firstbench.exe")]
 checks={};sums={};summary=[]
 with (out/"samples.jsonl").open("w") as log:
  for target in ("js","native"):
   for case in a.cases:
    env=dict(os.environ,FIRST_BENCH_CASE=case)
    env.pop("FIRST_BENCH_PROFILE",None)
    expected={case+".first",case+".exists"}
    for trial in range(a.rounds):
     for label in (("base","candidate") if trial%2==0 else ("candidate","base")):
      lines=subprocess.check_output(commands[label,target],text=True,env=env).strip().splitlines()
      if len(lines)!=2:raise ValueError("wrong benchmark count")
      seen=set()
      for line in lines:
       name,n,chk,elapsed=line.split()
       if name in seen or name not in expected or checks.setdefault(name,(n,chk))!=(n,chk) or float(elapsed)<=0:raise ValueError("invalid benchmark data")
       seen.add(name); log.write(json.dumps(dict(target=target,trial=trial,side=label,case=name,repeats=int(n),check=int(chk),elapsed_us=float(elapsed)))+"\n")
       sums.setdefault((target,label,name),[]).append(float(elapsed)/int(n))
      log.flush()
    for name in (case+".first",case+".exists"):
     b,c=(statistics.median(sums[target,label,name]) for label in ("base","candidate"))
     summary.append(dict(target=target,case=name,before_us=b,after_us=c,speedup=b/c))
 (out/"medians.json").write_text(json.dumps(summary,indent=2)+"\n")
 print(json.dumps(summary,indent=2))

if __name__=="__main__":main()
