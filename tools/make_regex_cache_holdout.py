#!/usr/bin/env python3
"""Fresh dynamic-regex semantics and independent retention-bound holdout.

Small valid patterns are generated from an independent regex grammar and
evaluated with Python re on their common subset. Dot's RFC CR/LF behavior is
mapped explicitly by the existing grammar helper. Thompson graph counts are
independent of MoonBit's cache and compiler. Invalid/resource cases have
explicit expected false behavior at the JSONPath wrapper.
"""
import argparse
import json
import random
import re
from pathlib import Path
import make_nesting_holdout as oracle

rng=random.Random(2026122511)
oracle.rng=random.Random(2026122512)


def q(value): return json.dumps(value,ensure_ascii=False,separators=(",",":"))
def jdoc(value): return q(q(value))


def valid_patterns():
    seen=set()
    cases=[]
    while len(cases)<120:
        pat,py,node,witness=oracle.gen_expr(3)
        if pat in seen or len(pat)>100 or len(witness)>10:continue
        graph=oracle.graph(node)
        states=graph.count(";")-1
        if states>700:continue
        regex=re.compile(py)
        assert regex.fullmatch(witness)
        seen.add(pat)
        cases.append((pat,regex,witness,states))
    return cases


def emit_case(lines,name,rows,full,search):
    either=sorted(set(full)|set(search))
    paths=lambda indices:[f"$[{i}]" for i in indices]
    lines += ["///|",f'test "independent cache dynamic semantics {name}" {{',
              f"  let data=@json.parse({jdoc(rows)})",
              "  let registry=@jsonpath.FuncRegistry::default()",
              f'  assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p)]",data,registry~),{q(paths(full))})',
              f'  assert_eq(@jsonpath.query_paths("$[?search(@.s,@.p)]",data,registry~),{q(paths(search))})',
              f'  assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p) || search(@.s,@.p)]",data,registry~),{q(paths(either))})',
              f'  assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p)]",data,registry~),{q(paths(full))})',
              "}",""]


def public_tests(cases):
    lines=[]
    for group in range(20):
        patterns=cases[group*6:group*6+6]
        rows=[];full=[];search=[]
        # Interleave six patterns across many texts, so a second/third hit
        # occurs without assuming literal syntactic arguments.
        for round_no in range(10):
            for pat,regex,witness,_ in patterns:
                words=["","a","b","🙂","\r","\n",witness,"x"+witness+"z",
                       witness+"a","".join(rng.choice("ab🙂x()|\r\n-") for _ in range(rng.randrange(7)))]
                text=words[round_no]
                i=len(rows);rows.append({"s":text,"p":pat})
                if regex.fullmatch(text):full.append(i)
                if regex.search(text):search.append(i)
        emit_case(lines,f"repeated_{group:02d}",rows,full,search)
    # Many distinct patterns also include short repeated runs, evicting
    # admitted entries while checking hits after eviction and both functions.
    rows=[];full=[];search=[]
    for round_no in range(8):
        order=list(range(32));rng.shuffle(order)
        for k in order:
            pat=f"literal{k}z"
            for text in (pat,"x"+pat+"y","nothing"):
                i=len(rows);rows.append({"s":text,"p":pat})
                if text==pat:full.append(i)
                if pat in text:search.append(i)
    emit_case(lines,"evictions",rows,full,search)
    # Explicit RFC/implementation policy and Unicode examples, not Python's
    # non-I-Regexp syntax acceptance.
    special=[
        ("[a-b-c]","a",False,False),
        ("[","x",False,False),
        ("a{1001}","a",False,False),
        ("(a{1000}){1000}","a",False,False),
        ("\\p{NoSuchCategory}","a",False,False),
        ("((a{1000}){1000}){0}","a",False,True),
        ("((a{1000}){1000}){0}","",True,True),
        ("\\p{Lo}\\p{M}","का",True,True),
        ("\\p{Lo}\\p{M}","xकाy",False,True),
        ("\\p{Nd}+","𝟎𝟏",True,True),
        ("[a-z-]+","a-b",True,True),
        (".","\r",False,False),
        ("a"*513,"a"*513,True,True),
        ("a"*513,"x",False,False),
        ("(a{50}){100}","x",False,False),
    ]
    rows=[];full=[];search=[]
    for _ in range(3):
        for p,s,ok,sub in special:
            i=len(rows);rows.append({"s":s,"p":p})
            if ok:full.append(i)
            if sub:search.append(i)
    emit_case(lines,"unicode_invalid_resource_and_bypass",rows,full,search)
    return lines,22*4


def callback_tests():
    lines=[]
    for i in range(12):
        rows=[]
        for _ in range(rng.randrange(5,15)):
            s=rng.choice(["yes","maybe","no"])
            p=rng.choice(["yes","maybe","no",".*","[a-b-c]"])
            rows.append({"s":s,"p":p})
        default=[f"$[{k}]" for k,row in enumerate(rows)
                 if row["p"]!="[a-b-c]" and re.fullmatch(row["p"],row["s"])]
        trace=[];out=[]
        for k,row in enumerate(rows):
            s,p=row["s"],row["p"]
            trace.append("m:"+s+":"+p)
            if s=="yes":out.append(f"$[{k}]");continue
            trace.append("s:"+s+":"+p)
            if s=="maybe":out.append(f"$[{k}]")
        lines += ["///|",f'test "independent warm registry override {i:02d}" {{',
                  f"  let data=@json.parse({jdoc(rows)})",
                  "  let registry=@jsonpath.FuncRegistry::default()",
                  "  for _ in 0..<3 {",
                  f'    assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p)]",data,registry~),{q(default)})',
                  "  }",
                  "  let trace : Array[String]=[]",
                  """  registry.register("match",[@jsonpath.FuncType::ValueType,@jsonpath.FuncType::ValueType],@jsonpath.FuncType::LogicalType,fn(args){
    match (args[0],args[1]) {
      (@jsonpath.FuncValue::Value(Some(Json::String(s))),@jsonpath.FuncValue::Value(Some(Json::String(p))))=>{
        trace.push("m:"+s+":"+p)
        @jsonpath.FuncValue::Logical(s=="yes")
      }
      _=>@jsonpath.FuncValue::Logical(false)
    }
  })
  registry.register("search",[@jsonpath.FuncType::ValueType,@jsonpath.FuncType::ValueType],@jsonpath.FuncType::LogicalType,fn(args){
    match (args[0],args[1]) {
      (@jsonpath.FuncValue::Value(Some(Json::String(s))),@jsonpath.FuncValue::Value(Some(Json::String(p))))=>{
        trace.push("s:"+s+":"+p)
        @jsonpath.FuncValue::Logical(s=="maybe")
      }
      _=>@jsonpath.FuncValue::Logical(false)
    }
  })""",
                  f'  assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p) || search(@.s,@.p)]",data,registry~),{q(out)})',
                  f"  assert_eq(trace,{q(trace)})","}",""]
    return lines,12*5


def structured_counts():
    cases=[]
    for m in [0,1,5,40,100,500,1000]:
        cases += [(f"a{{{m}}}",max(1,2*m)),(f"(ab){{{m}}}",max(1,4*m))]
    for _ in range(30):
        a=rng.choice([0,1,2,20,80,200,1000])
        b=rng.choice([0,1,3,30,100,500])
        hi=rng.choice([0,1,4,10,20,100])
        lo=rng.randrange(hi+1)
        branch=(max(1,2*a)+max(1,2*b)+2)
        cases.append((f"(a{{{a}}}|b{{{b}}}){{{lo},{hi}}}",1 if hi==0 else branch*hi+2*(hi-lo)))
    cases.extend([("(a{50}){100}",10000),("(a{100}){1000}",200000),
                  ("(a{1000}){1000}",2000000),("((a{1000}){1000}){0}",1)])
    return cases


def bound_tests(valid):
    lines=[]
    cases=[(p,states) for p,_,_,states in valid]+structured_counts()
    for i in range(0,len(cases),12):
        lines += ["///|",f'test "independent compiler state retention bound {i//12:02d}" {{']
        for p,count in cases[i:i+12]:
            lines.append(f"  let bound=regex_cache_state_bound({q(p)})")
            if count<=1000:
                lines.append(f"  assert_true(bound is Some(_),msg={q(p)})")
            if count>8192:
                lines.append(f"  assert_true(bound is None,msg={q(p)})")
            else:
                lines.append(f"  if bound is Some(n) {{assert_true(n>={count} && n<=8192,msg={q(p)})}}")
        lines += ["}",""]
    return lines,len(cases),(len(cases)+11)//12


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--public",type=Path,default=Path("generated_regex_cache_holdout_test.mbt"))
    parser.add_argument("--bounds",type=Path,default=Path("generated_regex_cache_bound_wbtest.mbt"))
    args=parser.parse_args()
    patterns=valid_patterns()
    public,n=public_tests(patterns)
    callbacks,k=callback_tests()
    bounds,nb,groups=bound_tests(patterns)
    args.public.write_text("\n".join(public+callbacks),encoding="utf-8")
    args.bounds.write_text("\n".join(bounds),encoding="utf-8")
    print(f"independent public groups=34, dynamic assertions={n+k}; conservative bound comparisons={nb}, groups={groups}")
