#!/usr/bin/env python3
"""Independent oracles for filter query existence / actual runtime argument type.

Uses the earlier standalone Python ordered-list oracle only for pure selector
semantics, with a distinct seed and new document/query workloads. For nested
filter callbacks, independently enumerates each physical selector in stage
order, including repeated filter selectors, missing input, and duplicate hits.
No candidate output determines expectations.
"""
from pathlib import Path
import random
import make_first_match_holdout as oracle

RNG = random.Random(2026122509)
oracle.RNG = RNG
Q = oracle.q
JD = oracle.jdoc


def wrap(prefix, expr, force):
    if force:
        expr = "hold_identity(" * 48 + expr + ")" * 48
    return prefix + expr + "]"


def value_arg(nodes):
    if len(nodes) != 1:
        return "@jsonpath.FuncValue::Value(None)"
    return f'@jsonpath.FuncValue::Value(Some(@json.parse({JD(nodes[0][0])})))'


def logical_arg(nodes):
    return f'@jsonpath.FuncValue::Logical({str(bool(nodes)).lower()})'


def cases():
    out=[]
    # Arbitrary pure selector lists and mixed heterogeneous input.
    while len(out)<70:
        rows=[oracle.tree(4) for _ in range(RNG.randint(2,7))]
        segments=[(RNG.random()<.3,[oracle.random_sel() for _ in range(RNG.randint(1,3))])
                  for _ in range(RNG.randint(0,5))]
        try:
            got=[oracle.evaluate(row,segments,limit=80) for row in rows]
        except ValueError:
            continue
        out.append((rows,"$[?","@"+oracle.query_text(segments)[1:],got))
    # Ensure positive examples, singular chains, duplicates, and negative spelling.
    while len(out)<140:
        rows=[oracle.tree(5) for _ in range(RNG.randint(3,7))]
        target=RNG.choice(rows)
        value,path=RNG.choice(list(oracle.descendants(target,())))
        if not path:
            continue
        segments=[]
        node=target
        for step in path:
            selector=("index",step-len(node) if RNG.random()<.5 else step) if isinstance(step,int) else ("name",step)
            sels=[selector]
            if RNG.random()<.18:sels.append(selector)
            if RNG.random()<.25:sels.insert(0,("name","missing"))
            segments.append((RNG.random()<.15,sels))
            node=node[step]
        if RNG.random()<.18:segments.append((False,[("wild",)]))
        try:
            got=[oracle.evaluate(row,segments,limit=80) for row in rows]
        except ValueError:
            continue
        if not any(got):continue
        out.append((rows,"$[?","@"+oracle.query_text(segments)[1:],got))
    # Structured multi-stage descendant/slice/union; null and repeated nodes.
    for i in range(40):
        rows=[]
        for k in range(RNG.randint(2,6)):
            rows.append({"a":[{"hit":RNG.choice(oracle.SCALARS),"nested":{"hit":i+k}}, {},
                              {"hit":None}], "tail":{"a":[{"hit":False}]}})
        variants=[
            [(True,[("name","a"),("name","a")]),(False,[("slice",None,None,-1)]),(True,[("name","hit")])],
            [(False,[("name","a")]),(False,[("index",1),("index",0)]),(False,[("name","hit"),("name","hit")])],
            [(True,[("name","hit")])],
            [(False,[("name","a")]),(False,[("index",1)]),(False,[("name","hit")])],
        ]
        segments=variants[i%len(variants)]
        got=[oracle.evaluate(row,segments,limit=150) for row in rows]
        out.append((rows,"$[?","@"+oracle.query_text(segments)[1:],got))
    # Absolute queries see the same actual root for every current row.
    for i in range(20):
        rows=[oracle.tree(2) for _ in range(RNG.randint(2,6))]
        doc={"rows":rows,"global":[{"hit":None},{"hit":i},{}]}
        variants=[
            [(False,[("name","global")]),(False,[("index",-3)]),(False,[("name","hit")])],
            [(False,[("name","global")]),(False,[("wild",)]),(False,[("name","hit")])],
            [(False,[("name","global")]),(False,[("index",-1)]),(False,[("name","hit")])],
            [(True,[("name","hit"),("name","hit")])],
        ]
        segments=variants[i%4]
        got=[oracle.evaluate(doc,segments,limit=100) for _ in rows]
        out.append((doc,"$.rows[?",oracle.query_text(segments),got))
    return out


def pure_tests():
    lines=[]
    groups=cases()
    for i,(doc,prefix,expr,got) in enumerate(groups):
        force=i%13==0
        path_prefix="$" if prefix=="$[?" else "$['rows']"
        chosen=[path_prefix+f"[{j}]" for j,g in enumerate(got) if g]
        missing=[path_prefix+f"[{j}]" for j,g in enumerate(got) if not g]
        allpaths=[path_prefix+f"[{j}]" for j in range(len(got))]
        expected_nodes=[[oracle.normalized(p) for _,p in g] for g in got]
        lines += [
          "///|",f'test "independent filter reduction {i:03}" {{',
          f"  let doc = @json.parse({JD(doc)})",
          "  let registry = @jsonpath.FuncRegistry::default()",
          '  registry.register("hold_identity",[@jsonpath.FuncType::LogicalType],@jsonpath.FuncType::LogicalType,fn(args){args[0]})',
          f"  assert_eq(@jsonpath.query_paths({Q(wrap(prefix,expr,force))},doc,registry~),{Q(chosen)})",
          f"  assert_eq(@jsonpath.query_paths({Q(wrap(prefix,'!'+expr,force))},doc,registry~),{Q(missing)})",
          '  registry.register("take",[@jsonpath.FuncType::NodesType],@jsonpath.FuncType::LogicalType,fn(_){@jsonpath.FuncValue::Logical(true)})',
          f"  let compiled = @jsonpath.parse({Q(wrap(prefix,'take('+expr+')',force))},registry~)",
          "  let arguments : Array[@jsonpath.FuncValue] = []",
          '  registry.register("take",[@jsonpath.FuncType::ValueType],@jsonpath.FuncType::LogicalType,fn(args){arguments.push(args[0]);@jsonpath.FuncValue::Logical(true)})',
          f"  assert_eq(compiled.eval_paths(doc,registry~),{Q(allpaths)})",
          f"  assert_eq(arguments,[{','.join(value_arg(g) for g in got)}])",
          "  arguments.clear()",
          '  registry.register("take",[@jsonpath.FuncType::LogicalType],@jsonpath.FuncType::LogicalType,fn(args){arguments.push(args[0]);@jsonpath.FuncValue::Logical(true)})',
          f"  assert_eq(compiled.eval_paths(doc,registry~),{Q(allpaths)})",
          f"  assert_eq(arguments,[{','.join(logical_arg(g) for g in got)}])",
          "  let received : Array[Array[String]] = []",
          '  registry.register("take",[@jsonpath.FuncType::NodesType],@jsonpath.FuncType::LogicalType,fn(args){',
          '    if args[0] is @jsonpath.FuncValue::Nodes(nodes) {received.push(nodes.map(fn(n){n.path.to_string()}))}',
          "    @jsonpath.FuncValue::Logical(true)",
          "  })",
          f"  assert_eq(compiled.eval_paths(doc,registry~),{Q(allpaths)})",
          f"  assert_eq(received,{Q(expected_nodes)})",
          "}", ""
        ]
    return lines,len(groups)*8


def mark_result(row,selectors,tail):
    trace=[]
    got=[]
    kids=row.get("kids")
    values=list(kids.values()) if isinstance(kids,dict) else kids if isinstance(kids,list) else []
    for sel in selectors:
        if sel=="filter":
            for node in values:
                label=node["id"]
                trace.append("mark:"+label)
                if label.startswith("yes"):
                    got.append(node)
        elif isinstance(kids,list):
            index=sel if sel>=0 else len(kids)+sel
            if 0<=index<len(kids):got.append(kids[index])
    if tail:
        got=[v["hit"] for v in got if "hit" in v]
    return got,trace


def callback_tests():
    lines=[]
    variants=[["filter"],["filter",0],[-1,"filter"],["filter","filter",0],[0,"filter",0]]
    for i in range(40):
        rows=[]
        for row in range(RNG.randint(3,6)):
            children=[]
            for k in range(RNG.randrange(6)):
                item={"id":RNG.choice(["yes","no"])+f"{row}_{k}"}
                if RNG.random()<.7:item["hit"]=RNG.choice(oracle.SCALARS)
                children.append(item)
            r={}
            if RNG.random()<.8:
                r["kids"]={f"k{k}":v for k,v in enumerate(children)} if RNG.random()<.4 else children
            rows.append(r)
        selectors=RNG.choice(variants)
        tail=RNG.random()<.7
        expr="@.kids["+",".join("?mark(@.id)" if sel=="filter" else str(sel) for sel in selectors)+"]"+(".hit" if tail else "")
        got=[mark_result(row,selectors,tail) for row in rows]
        paths=[f"$[{j}]" for j,(nodes,_) in enumerate(got) if nodes]
        marks=[m for _,trace in got for m in trace]
        full=[m for j,(_,trace) in enumerate(got) for m in trace+[f"take:{j}"]]
        expected_values=[[(v,()) for v in nodes] for nodes,_ in got]
        force=i%9==0
        lines += [
          "///|",f'test "independent filter callback preservation {i:03}" {{',
          f"  let doc = @json.parse({JD(rows)})",
          "  let registry = @jsonpath.FuncRegistry::default()",
          "  let events : Array[String] = []",
          '  registry.register("hold_identity",[@jsonpath.FuncType::LogicalType],@jsonpath.FuncType::LogicalType,fn(args){args[0]})',
          '  registry.register("mark",[@jsonpath.FuncType::ValueType],@jsonpath.FuncType::LogicalType,fn(args){',
          '    match args[0] {',
          '      @jsonpath.FuncValue::Value(Some(Json::String(s)))=>{events.push("mark:"+s);@jsonpath.FuncValue::Logical(s.has_prefix("yes"))}',
          '      _=>@jsonpath.FuncValue::Logical(false)',
          "    }","  })",
          f"  assert_eq(@jsonpath.query_paths({Q(wrap('$[?',expr,force))},doc,registry~),{Q(paths)})",
          f"  assert_eq(events,{Q(marks)})",
          "  events.clear()",
          '  registry.register("take",[@jsonpath.FuncType::NodesType],@jsonpath.FuncType::LogicalType,fn(_){@jsonpath.FuncValue::Logical(true)})',
          f"  let compiled = @jsonpath.parse({Q(wrap('$[?','take('+expr+')',force))},registry~)",
          "  let arguments : Array[@jsonpath.FuncValue] = []",
          "  let mut at=0",
          '  registry.register("take",[@jsonpath.FuncType::ValueType],@jsonpath.FuncType::LogicalType,fn(args){',
          '    events.push("take:"+at.to_string());at+=1;arguments.push(args[0]);@jsonpath.FuncValue::Logical(true)',
          "  })",
          f"  assert_eq(compiled.eval_paths(doc,registry~),{Q([f'$[{j}]' for j in range(len(rows))])})",
          f"  assert_eq(arguments,[{','.join(value_arg(g) for g in expected_values)}])",
          f"  assert_eq(events,{Q(full)})",
          "}", ""
        ]
    return lines,40*5


if __name__=="__main__":
    a,ac=pure_tests()
    b,bc=callback_tests()
    Path("generated_filter_reduction_holdout_test.mbt").write_text("\n".join(a+b))
    print(f"pure_groups=200 callback_groups=40 assertions={ac+bc} seed=2026122509")
