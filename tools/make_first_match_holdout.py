#!/usr/bin/env python3
"""Independent ordered JSONPath oracle for pure list composition and callback fallback.

The generator implements selector semantics directly over ordinary Python JSON
trees. Array slices use Python's independent slice normalization (RFC zero
step is explicitly empty). Filter scenarios independently enumerate the old
segment-by-segment callback order; no MoonBit output defines an expectation.
"""
from pathlib import Path
import argparse
import json
import random

RNG=random.Random(2026122507)
KEYS=["a","b","hit","group","🙂","a'b","line\nbreak","00",""]
SCALARS=[None,False,True,0,1,-3,42,"","hello","🙂"]
INTS=[-9007199254740991,-4294967296,-5,-3,-1,0,1,2,4,6,4294967296,9007199254740991]


def q(s):return json.dumps(s,ensure_ascii=False,separators=(",",":"))
def jdoc(value):return q(q(value))


def tree(depth):
    if not depth or RNG.random()<.34:return RNG.choice(SCALARS)
    if RNG.random()<.5:return [tree(depth-1) for _ in range(RNG.randrange(5))]
    names=RNG.sample(KEYS,RNG.randrange(5))
    return {k:tree(depth-1) for k in names}


def children(node,path):
    if isinstance(node,list):return [(v,path+(i,)) for i,v in enumerate(node)]
    if isinstance(node,dict):return [(v,path+(k,)) for k,v in node.items()]
    return []


def descendants(node,path):
    yield node,path
    for value,p in children(node,path):yield from descendants(value,p)


def select(node,path,sel):
    tag,*args=sel
    if tag=="name":
        key=args[0]
        if isinstance(node,dict) and key in node:yield node[key],path+(key,)
    elif tag=="index":
        if isinstance(node,list):
            i=args[0]
            if i<0:i+=len(node)
            if 0<=i<len(node):yield node[i],path+(i,)
    elif tag=="wild":
        yield from children(node,path)
    elif tag=="slice":
        if isinstance(node,list) and args[2]!=0:
            for i in range(*slice(*args).indices(len(node))):
                yield node[i],path+(i,)
    else:raise AssertionError(sel)


def evaluate(doc,segments,limit=300):
    current=[(doc,())]
    for desc,sels in segments:
        nxt=[]
        for node,path in current:
            visits=descendants(node,path) if desc else [(node,path)]
            for value,p in visits:
                for sel in sels:
                    nxt.extend(select(value,p,sel))
                    if len(nxt)>limit:raise ValueError("oversized generated holdout")
        current=nxt
    return current


def print_sel(sel):
    tag,*args=sel
    if tag=="name":return q(args[0])
    if tag=="index":return str(args[0])
    if tag=="wild":return "*"
    start,stop,step=args
    out=("" if start is None else str(start))+":"+("" if stop is None else str(stop))
    if step is not None:out+=":"+str(step)
    return out


def query_text(segments):
    return "$"+"".join((".." if desc else "")+"["+",".join(map(print_sel,sels))+"]" for desc,sels in segments)


ESC={"\b":r"\b","\f":r"\f","\n":r"\n","\r":r"\r","\t":r"\t","'":r"\'","\\":r"\\"}


def normalized(path):
    out="$"
    for part in path:
        if isinstance(part,int):out+=f"[{part}]"
        else:
            text="".join(ESC.get(c, f"\\u{ord(c):04x}" if ord(c)<32 else c) for c in part)
            out+="['"+text+"']"
    return out


def random_sel():
    kind=RNG.choice(["name","name","index","wild","slice","slice"])
    if kind=="name":return kind,RNG.choice(KEYS+["missing"])
    if kind=="index":return kind,RNG.choice(INTS)
    if kind=="wild":return kind,
    vals=[None,None,None,-5,-2,-1,0,1,2,4,-9007199254740991,9007199254740991]
    return (kind,RNG.choice(vals),RNG.choice(vals),RNG.choice([None,0,1,2,-1,-2,9007199254740991,-9007199254740991]))


def pure_cases():
    result=[]
    # Unrestricted independent mixed trees and multiple selector combinations.
    while len(result)<120:
        doc=tree(4)
        segments=[]
        for _ in range(RNG.randrange(5)):
            sels=[random_sel() for _ in range(RNG.choice([1,1,2,3]))]
            if RNG.random()<.18:sels.append(sels[0])
            segments.append((RNG.random()<.35,sels))
        try:got=evaluate(doc,segments)
        except ValueError:continue
        result.append((doc,query_text(segments),got))
    # Guarantee positive cases (including root, missing-first union, wildcards
    # after successful paths, repeated results and negative index spellings).
    while len(result)<200:
        doc=tree(4)
        visits=list(descendants(doc,()))
        value,path=RNG.choice(visits)
        segments=[]
        node=doc
        for step in path:
            if isinstance(step,int):
                selector=("index",step-len(node) if RNG.random()<.5 else step)
            else:selector=("name",step)
            sels=[]
            if RNG.random()<.25:sels.append(("name","__not_present__"))
            sels.append(selector)
            if RNG.random()<.22:sels.append(selector)
            segments.append((False,sels))
            node=node[step]
        if RNG.random()<.24:segments.append((False,[("wild",)]))
        try:got=evaluate(doc,segments)
        except ValueError:continue
        if not got:continue
        result.append((doc,query_text(segments),got))
    # Deliberately combine multiple descendant stages and selector unions.
    for i in range(40):
        doc={"group":[{"hit":RNG.choice(SCALARS),"nested":{"hit":i}},
                      {"hit":i+1},{}],
             "tail":{"group":[{"hit":-i}, {"nested":[{"hit":None}]}]}}
        if i%4==0:
            segments=[(True,[("name","group"),("name","group")]),(False,[("wild",)]),(True,[("name","hit"),("name","hit")])]
        elif i%4==1:
            segments=[(True,[("name","nested"),("name","group")]),(True,[("name","hit"),("index",0)])]
        elif i%4==2:
            segments=[(True,[("name","group")]),(False,[("slice",None,None,-1),("index",0)]),(True,[("name","hit")])]
        else:
            segments=[(True,[("name","hit"),("name","group")]),(False,[("wild",),("index",-1)]),(True,[("name","hit")])]
        result.append((doc,query_text(segments),evaluate(doc,segments)))
    return result


def pure_tests():
    lines=["""///|
fn holdout_json_array(text : String) -> Array[Json] raise Error {
  match @json.parse(text) {
    Json::Array(values) => values
    _ => abort("expected JSON array from independent oracle")
  }
}
"""]
    cases=pure_cases()
    for i,(doc,path,got) in enumerate(cases):
        values=[v for v,_ in got]
        paths=[normalized(p) for _,p in got]
        lines += ["///|", f'test "independent pure value composition {i:03d}" {{',
                  f"  let doc=@json.parse({jdoc(doc)})",
                  f"  let path={q(path)}",
                  f"  let expected=holdout_json_array({jdoc(values)})",
                  "  let compiled=@jsonpath.parse(path)",
                  f"  assert_eq(compiled.eval_paths(doc),{q(paths)})",
                  "  assert_eq(compiled.eval_values(doc),expected)",
                  "  assert_eq(@jsonpath.query_values(path,doc),expected)",
                  "  assert_eq(@jsonpath.query_first(path,doc),expected.get(0))",
                  "  assert_eq(@jsonpath.exists(path,doc),!expected.is_empty())",
                  "}",""]
    return lines,len(cases)*5


def callback_select(value,selectors,trace):
    out=[]
    for sel in selectors:
        if sel=="filter":
            values=list(value.values()) if isinstance(value,dict) else value if isinstance(value,list) else []
            for node in values:
                label=node.get("id","<missing>") if isinstance(node,dict) else "<missing>"
                trace.append(label)
                if label.startswith("yes"):out.append(node)
        elif isinstance(value,list):
            idx=sel if sel>=0 else len(value)+sel
            if 0<=idx<len(value):out.append(value[idx])
    return out


def callback_query_text(sels):
    return "["+",".join("?record(@.id)" if s=="filter" else str(s) for s in sels)+"]"


def callback_tests():
    lines=["""///|
fn independent_trace_registry(trace : Array[String]) -> @jsonpath.FuncRegistry {
  let registry=@jsonpath.FuncRegistry::default()
  registry.register("record",[@jsonpath.FuncType::ValueType],@jsonpath.FuncType::LogicalType,fn(args){
    let label=match args[0] {
      @jsonpath.FuncValue::Value(Some(Json::String(s)))=>s
      _=>"<missing>"
    }
    trace.push(label)
    @jsonpath.FuncValue::Logical(label.has_prefix("yes"))
  })
  registry
}
"""]
    variants=[["filter"],["filter",0],[-1,"filter"],["filter","filter",-1],[0,"filter",0]]
    for case in range(36):
        doc=[]
        for i in range(RNG.randrange(6)):
            row={"id":RNG.choice(["yes","no"])+f"R{i}"}
            kids=[{"id":RNG.choice(["yes","no"])+f"K{i}_{k}"} for k in range(RNG.randrange(5))]
            if RNG.random()<.8:
                row["kids"]={f"c{k}":v for k,v in enumerate(kids)} if RNG.random()<.2 else kids
            doc.append(row)
        s1=RNG.choice(variants)
        s2=RNG.choice(variants)
        trace=[]
        first=callback_select(doc,s1,trace)
        selected=[]
        for row in first:
            if "kids" in row:selected.extend(callback_select(row["kids"],s2,trace))
        expected=[v["id"] for v in selected]
        path="$"+callback_query_text(s1)+".kids"+callback_query_text(s2)+".id"
        lines += ["///|", f'test "independent callback stage order {case:03d}" {{',
                  f"  let doc=@json.parse({jdoc(doc)})",f"  let path={q(path)}",
                  f"  let expected=holdout_json_array({jdoc(expected)})",
                  f"  let expected_trace : Array[String]={q(trace)}",
                  '  for mode in ["first","exists","values","compiled","full"] {',
                  "    let trace : Array[String]=[]",
                  "    let registry=independent_trace_registry(trace)",
                  "    match mode {",
                  '      "first"=>assert_eq(@jsonpath.query_first(path,doc,registry~),expected.get(0))',
                  '      "exists"=>assert_eq(@jsonpath.exists(path,doc,registry~),!expected.is_empty())',
                  '      "values"=>assert_eq(@jsonpath.query_values(path,doc,registry~),expected)',
                  '      "compiled"=>assert_eq(@jsonpath.parse(path,registry~).eval_values(doc,registry~),expected)',
                  "      _=>assert_eq(@jsonpath.query(path,doc,registry~).map(fn(n){n.value}),expected)",
                  "    }","    assert_eq(trace,expected_trace,msg=mode)","  }","}",""]
    return lines,36*10


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("out",nargs="?",type=Path,default=Path("generated_first_match_holdout_test.mbt"))
    args=parser.parse_args()
    tests,n=pure_tests()
    calls,k=callback_tests()
    args.out.write_text("\n".join(tests+calls),encoding="utf-8")
    print(f"pure list/first/existence/path assertions={n}; independent callback assertions={k}; 276 test groups")
