#!/usr/bin/env python3
"""Independent actual CLI document-number oracle; Python Decimal + binary64.
Synthetic input only. Run all real four executables, preserve outputs/checks.
"""
import argparse,hashlib,json,math,operator,random,subprocess,shutil
from decimal import Decimal
from json_value_equal import json_value_equal
from pathlib import Path

ops={"==":operator.eq,"!=":operator.ne,"<":operator.lt,"<=":operator.le,">":operator.gt,">=":operator.ge}
def q(s): return json.dumps(s,ensure_ascii=False,separators=(",",":"))
def hashstr(s):return hashlib.sha256(s.encode("utf-8")).hexdigest()
def cases():
    rng=random.Random(953520261225)
    out=[]
    def compare(name,num,op):
        # Decimal parses decimal spelling exactly; float models documented
        # binary64 evaluator policy, not candidate parser output.
        x=float(Decimal(num))
        assert math.isfinite(x)
        other=[("exact",num,x),("equal",repr(x),x),("below",repr(math.nextafter(x,-math.inf)),math.nextafter(x,-math.inf)),("above",repr(math.nextafter(x,math.inf)),math.nextafter(x,math.inf))]
        rows=['{"id":'+q(i)+',"n":'+r+'}' for i,r,_ in other]
        rows+=['{"id":"bool","n":true}','{"id":"null","n":null}','{"id":"str","n":"1"}','{"id":"absent"}']
        expected=[i for i,_,v in other if ops[op](v,x)]
        if op=="!=":expected+=["bool","null","str","absent"]
        raw='{"rows":['+','.join(rows)+']}'
        out.append(dict(name=name,query='$.rows[?@.n'+op+repr(x)+'].id',mode="values",raw=raw,expected=expected,route="inline",batch=False))
    coeffs=["1","125","25","5","123456","9007199254740991","37","2048","777"]
    for i in range(88):
        zeros=rng.choice([99980,99995,99999,100000,100001,100020,100049,100127])
        coef=rng.choice(coeffs)
        shift=rng.choice([-2,-1,0,1])
        exponent=zeros+len(coef)+shift
        sign="-" if i%3==1 else ""
        # Optional exponent leading zeros and uppercase E; exact decimal
        # coefficient times 10**shift independent of spelling.
        num=sign+"0."+"0"*zeros+coef+("E+" if i%2 else "e")+("0"*rng.randrange(0,5))+str(exponent)
        compare("fraction-"+str(i),num,list(ops)[i%6])
    for i in range(16):
        zeros=rng.choice([32760,32768,99998,100000,100010,100100])
        coef=rng.choice(coeffs)
        shift=rng.choice([-1,0,1])
        num=("-" if i%2 else "")+coef+"0"*zeros+"e-"+str(zeros-shift)
        compare("integer-cancellation-"+str(i),num,list(ops)[i%6])
    for i,num in enumerate(["1","-0","0.125","1e-6","-125E+2","9007199254740991","0e000000000000000000001","1.25e-2"]):
        compare("ordinary-"+str(i),num,list(ops)[i%6])
    # Preserve original lexical number spelling, not normalized output.
    for i in range(12):
        zeros=rng.choice([99995,100000,100003,100071])
        coef=rng.choice(["1","125","5","100","007".lstrip("0")])
        num=("-" if i%2 else "")+"0."+"0"*zeros+coef+"E+"+str(zeros+len(coef))
        out.append(dict(name="repr-"+str(i),query="$.n",mode="values",raw='{"n":'+num+'}',raw_expected="["+num+"]\n",route="inline",batch=False))
    # Long digits inside strings do not authorize reinterpretation. Preserve
    # duplicate and syntax redaction policy on the original unmodified input.
    for i in range(4):
        s="0"*rng.choice([33000,100005])+"e100006"
        raw='{"rows":[{"id":"str","n":'+q(s)+'},{"id":"actual","n":1}]}'
        out.append(dict(name="string-lookalike-"+str(i),query="$.rows[?@.n==1].id",mode="values",raw=raw,expected=["actual"],route="inline",batch=False))
    for i in range(4):
        num="0."+"0"*100000+"1e100001"
        raw=('{"n":'+num+',"\\u006e":1}') if i%2==0 else ('{"n":'+num+'e}')
        out.append(dict(name="invalid-"+str(i),query="$",mode="values",raw=raw,expected_error="invalid_json",route="inline",batch=False))
    for i in range(8):
        zeros=100000+i
        num="0."+"0"*zeros+"1e"+str(zeros+1)
        raw='{"rows":[{"id":"short","n":1}]}'+("\r\n" if i%2 else "\n")+'{"rows":[{"id":"exact","n":'+num+'}]}'+("\n" if i%3 else "")
        out.append(dict(name="batch-"+str(i),query="$.rows[?@.n==1].id",mode="values",raw=raw,expected=[{"line":1,"result":["short"]},{"line":2,"result":["exact"]}],route="inline",batch=True))
    for i,depth in enumerate([100,500,1000,3000]):
        num="0."+"0"*100000+"1e100001"
        raw="["*depth+'{"n":'+num+',"id":"deep"}'+"]"*depth
        out.append(dict(name="deep-"+str(i),query="$..[?@.n==1].id",mode="values",raw=raw,expected=["deep"],route="inline",batch=False))
    assert len(out)==144
    assert all(len(x["raw"].encode())<125000 for x in out)
    return out

def manifest(cases):
    return [{k:(hashstr(v) if k in ("raw","raw_expected") else v) for k,v in x.items()} for x in cases]

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--artifacts",type=Path)
    p.add_argument("--library",type=Path,help="build the actual four CLI executables from this checkout")
    p.add_argument("--moon",default="moon")
    p.add_argument("--moonrun",type=str,default="moonrun")
    p.add_argument("--node",type=str,default="node")
    p.add_argument("--manifest",type=Path)
    p.add_argument("--work",type=Path)
    p.add_argument("--expect-pass",action="store_true")
    a=p.parse_args()
    cs=cases()
    if a.manifest:
        a.manifest.parent.mkdir(parents=True,exist_ok=True)
        a.manifest.write_text(json.dumps(manifest(cs),ensure_ascii=False,indent=2)+"\n")
    if not a.artifacts and not a.library:return
    work=(a.work or Path(".")).resolve(); work.mkdir(parents=True,exist_ok=True)
    if a.library:
        repo=a.library.resolve()
        artifact=work/"artifacts"
        artifact.mkdir(exist_ok=False)
        for t,filename in (("js","query.js"),("wasm","query.wasm"),("wasm-gc","query.wasm"),("native","query.exe")):
            cmd=[a.moon,"build","--release","--target",t,"--frozen","--deny-warn","-j","1","cmd/query"]
            build=subprocess.run(cmd,cwd=repo,capture_output=True,timeout=180)
            (work/f"build-{t}.log").write_bytes(build.stdout+build.stderr)
            if build.returncode:raise RuntimeError(f"{t} CLI build failed, see {work}")
            src=repo/"_build"/t/"release"/"build"/"cmd"/"query"/filename
            target={"js":"js.js","wasm":"wasm.wasm","wasm-gc":"wasm-gc.wasm","native":"native.exe"}[t]
            shutil.copy2(src,artifact/target)
    else:
        artifact=a.artifacts.resolve()
    total=0; fails=0
    for t in ("js","wasm","wasm-gc","native"):
        path=artifact/{"js":"js.js","wasm":"wasm.wasm","wasm-gc":"wasm-gc.wasm","native":"native.exe"}[t]
        cmd=[a.node,str(path)] if t=="js" else [a.moonrun,str(path),"--"] if t in ("wasm","wasm-gc") else [str(path)]
        targetfails=0;targetcount=0
        for c in cs:
            routes=["inline"]
            # Same generated documents through actual supported read routes;
            # the large raw number crosses internal read chunks.
            if t in ("js","wasm","native") and (c["name"] in ["fraction-0","fraction-1","fraction-3","repr-0","batch-0","batch-1","batch-7","deep-3","invalid-0"]):
                routes+=["stdin","file"]
            for route in routes:
                args=["--query",c["query"],"--mode",c["mode"]]+(["--jsonl"] if c["batch"] else [])
                body=c["raw"].encode()
                input0=b""
                if route=="inline":args+=["--json",c["raw"]]
                elif route=="stdin":args+=["--stdin"];input0=body
                else:
                    fp=work/"fixture number 中文.jsonl"
                    fp.write_bytes(body);args+=["--file",str(fp)]
                p=subprocess.run(cmd+args,input=input0,capture_output=True,timeout=90,cwd=work)
                stdout=p.stdout.decode("utf-8",errors="replace");stderr=p.stderr.decode("utf-8",errors="replace")
                ok=False
                if "expected_error" in c:
                    try:
                        active, inactive = (stdout, stderr) if t == "wasm-gc" else (stderr, stdout)
                        error = json.loads(active)["error"]
                        ok = (p.returncode == 4 and not inactive and error["kind"] == c["expected_error"]
                              and type(error["exit_code"]) is int and error["exit_code"] == 4
                              and isinstance(error["message"], str) and bool(error["message"]))
                    except (ValueError,KeyError,TypeError):pass
                elif "raw_expected" in c:
                    ok=p.returncode==0 and not stderr and stdout==c["raw_expected"]
                else:
                    try:
                        got=[json.loads(l) for l in stdout.splitlines()] if c["batch"] else json.loads(stdout)
                        ok=p.returncode==0 and not stderr and json_value_equal(got, c["expected"])
                    except (ValueError,TypeError):pass
                if route=="file" and fp.read_bytes()!=body:ok=False
                print(json.dumps({"target":t,"case":c["name"],"route":route,"ok":ok,"exit":p.returncode,"input_sha":hashstr(c["raw"]),"stdout_sha":hashstr(stdout),"got":stdout[:300],"stderr":stderr[:300]},ensure_ascii=False),flush=True)
                total+=1;targetcount+=1
                if not ok:fails+=1;targetfails+=1
        print(json.dumps({"summary":True,"target":t,"total":targetcount,"passed":targetcount-targetfails,"failed":targetfails}),flush=True)
    print(json.dumps({"summary":True,"total":total,"passed":total-fails,"failed":fails}),flush=True)
    if a.expect_pass and fails:raise SystemExit(1)
if __name__=="__main__":main()
