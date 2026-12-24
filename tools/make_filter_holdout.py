#!/usr/bin/env python3
"""Independent JSONPath logical AST, evaluator, short-circuit & diagnostic oracle.

No engine output is used to derive the expected expressions or nodelists.
Includes explicit Nothing semantics, root/current scope, standard and custom
function argument types, and generated nested filter queries.
"""
import argparse
from pathlib import Path
import json
import random

rng = random.Random(2026122505)
MISSING = object()
DOC = {
    "limit": 3,
    "items": [
        {"a": 1, "b": None, "s": "🙂x", "arr": [1, 2], "kids": [{"flag": None, "z": 4}, {"z": 1}]},
        {"a": 5, "b": False, "s": "a", "arr": [], "kids": [{"flag": True, "z": 2}]},
        {"b": 0, "s": "中🙂", "arr": {"x": 1, "y": 2}, "kids": [{"flag": False, "z": 9}, {}]},
        {"a": None, "arr": [False], "kids": []},
        {},
    ],
}
KEYS=["a","b","s","arr","kids","missing"]


def q(value):
    return json.dumps(value,ensure_ascii=False)


def j(value):
    if value is None:return "Json::null()"
    if type(value) is bool:return f"Json::boolean({str(value).lower()})"
    if isinstance(value,str):return f"Json::string({q(value)})"
    return f"Json::number({value}.0)"


def get(obj,key):
    return obj.get(key,MISSING) if isinstance(obj,dict) else MISSING


def fquery(key,relative=True,extra=""):
    base=f"Segment::Child([Selector::Name({q(key)})])"
    return "{ relative: "+str(relative).lower()+", segments: ["+base+extra+"], }"


def operand():
    kind=rng.choice(["key","key","root","literal","length","count"])
    if kind=="key":
        k=rng.choice(KEYS)
        return "@."+k, f"Comparable::SingularQuery({{ relative: true, segments: [SingularSegment::Name({q(k)})], }})", lambda row:get(row,k)
    if kind=="root":
        return "$.limit", 'Comparable::SingularQuery({ relative: false, segments: [SingularSegment::Name("limit")], })', lambda row:DOC["limit"]
    if kind=="literal":
        v=rng.choice([None,False,True,0,1,3,5,"🙂","a","中🙂"])
        return q(v),f"Comparable::Literal({j(v)})",lambda row:v
    if kind=="length":
        k=rng.choice(["s","arr","missing"])
        def length(row):
            v=get(row,k)
            return len(v) if isinstance(v,(str,list,dict)) else MISSING
        return f"length(@.{k})",f'Comparable::FunctionCall("length",[FunctionArg::FilterQuery({fquery(k)})])',length
    k=rng.choice(["arr","kids","missing"])
    def count(row):
        v=get(row,k)
        return len(v) if isinstance(v,(list,dict)) else 0
    return f"count(@.{k}[*])", f'Comparable::FunctionCall("count",[FunctionArg::FilterQuery({fquery(k,extra=",Segment::Child([Selector::Wildcard])")})])',count


CMP=[("==","Eq"),("!=","Ne"),("<","Lt"),("<=","Le"),(">", "Gt"),(">=","Ge")]


def equal(a,b):
    if a is MISSING or b is MISSING:return a is b
    if type(a) is not type(b):return False
    return a==b


def lt(a,b):
    return type(a) is type(b) and type(a) in (int,str) and a<b


def compare(a,b,op):
    match op:
        case "Eq":return equal(a,b)
        case "Ne":return not equal(a,b)
        case "Lt":return lt(a,b)
        case "Le":return lt(a,b) or equal(a,b)
        case "Gt":return lt(b,a)
        case "Ge":return lt(b,a) or equal(a,b)


def test_leaf(depth):
    pick=rng.choice(["exists","exists","compare","compare","mark","nested"] if depth>0 else ["exists","compare","mark"])
    if pick=="exists":
        k=rng.choice(KEYS)
        text="@."+k
        ast=f"LogicalExpr::Test(TestExpr::FilterQuery({fquery(k)}))"
        fn=lambda row,events:get(row,k) is not MISSING
        return text,ast,fn,True
    if pick=="compare":
        lt_text,lt_ast,lval=operand()
        rt_text,rt_ast,rval=operand()
        symbol,op=rng.choice(CMP)
        return f"{lt_text} {symbol} {rt_text}", f"LogicalExpr::Cmp({lt_ast},CmpOp::{op},{rt_ast})", lambda row,events:compare(lval(row),rval(row),op),False
    if pick=="mark":
        label=f"{rng.choice(['yes','no'])}{rng.randrange(8)}"
        def call(row,events):
            events.append(label)
            return label.startswith("yes")
        return f"mark('{label}')", f'LogicalExpr::Test(TestExpr::FunctionCall("mark",[FunctionArg::Literal(Json::string({q(label)}))]))',call,True
    # Fixed independent nested-filter oracle: context changes to every kid,
    # whereas the comparison still uses the overall root's limit.
    inner='LogicalExpr::And([LogicalExpr::Test(TestExpr::FilterQuery('+fquery("flag")+')),LogicalExpr::Cmp(Comparable::SingularQuery({relative:true,segments:[SingularSegment::Name("z")]}),CmpOp::Gt,Comparable::SingularQuery({relative:false,segments:[SingularSegment::Name("limit")]}))])'
    extra=f",Segment::Child([Selector::Filter({inner})])"
    def nested(row,events):
        children=get(row,"kids")
        if not isinstance(children,list):return False
        return any(get(k,"flag") is not MISSING and lt(DOC["limit"],get(k,"z")) for k in children)
    return "@.kids[?@.flag && @.z > $.limit]", f"LogicalExpr::Test(TestExpr::FilterQuery({fquery('kids',extra=extra)}))",nested,True


def basic(depth):
    if depth and rng.random()<.45:
        text,ast,fn=expression(depth-1)
        mode=rng.choice(["group","not","identity"])
        if mode=="group":return f"({text})",ast,fn
        if mode=="not":return f"!({text})",f"LogicalExpr::Not({ast})",lambda row,events:not fn(row,events)
        return f"identity({text})",f'LogicalExpr::Test(TestExpr::FunctionCall("identity",[FunctionArg::LogicalExpr({ast})]))',fn
    text,ast,fn,is_test=test_leaf(depth)
    if is_test and rng.random()<.3:
        return "!"+text,f"LogicalExpr::Not({ast})",lambda row,events:not fn(row,events)
    return text,ast,fn


def combine(op,parts):
    text=(" && " if op=="And" else " || ").join(x[0] for x in parts)
    ast=parts[0][1] if len(parts)==1 else f"LogicalExpr::{op}([{','.join(x[1] for x in parts)}])"
    def evaluate(row,events):
        if op=="And":
            for _,_,fn in parts:
                if not fn(row,events):return False
            return True
        for _,_,fn in parts:
            if fn(row,events):return True
        return False
    return text,ast,evaluate


def expression(depth):
    return combine("Or",[combine("And",[basic(depth) for _ in range(rng.choice([1,1,1,2,3]))])
                         for _ in range(rng.choice([1,1,1,2]))])


def valid_tests():
    lines=["""///|
fn holdout_registry(events : Array[String]) -> FuncRegistry {
  let registry = FuncRegistry::default()
  registry.register("mark", [FuncType::ValueType], FuncType::LogicalType, fn(args) {
    match args[0] {
      FuncValue::Value(Some(Json::String(s))) => {
        events.push(s)
        FuncValue::Logical(s.has_prefix("yes"))
      }
      _ => FuncValue::Logical(false)
    }
  })
  registry.register("identity", [FuncType::LogicalType], FuncType::LogicalType, fn(args) { args[0] })
  registry
}
"""]
    seen=set()
    i=0
    while i<120:
        text,ast,evaluate=expression(3)
        if text in seen or len(text)>750 or len(ast)>20000:continue
        seen.add(text)
        events=[]
        expected=[f"$['items'][{k}]" for k,row in enumerate(DOC["items"]) if evaluate(row,events)]
        query="$.items[?"+text+"]"
        lines += ["///|", f'test "generated logical AST result and short-circuit {i:03d}" {{',
                  "  let calls : Array[String] = []","  let registry = holdout_registry(calls)",
                  f"  let root = @json.parse({q(json.dumps(DOC,ensure_ascii=False,separators=(',',':')))})",
                  f"  let compiled = parse({q(query)},registry~)",
                  f'  assert_eq(compiled.segments,[Segment::Child([Selector::Name("items")]),Segment::Child([Selector::Filter({ast})])])',
                  f"  assert_eq(compiled.eval_paths(root,registry~),{q(expected)})",
                  f"  assert_eq(calls,{q(events)})","}",""]
        if i<30:
            # Cross the parser cache strategy threshold with the same
            # independently generated body. Every wrapper is identity,
            # so results and observed primitive invocation order are identical.
            deep_query="$.items[?"+"identity("*80+text+")"*80+"]"
            lines += ["///|", f'test "generated deep typed call cache {i:03d}" {{',
                      "  let calls : Array[String] = []",
                      "  let registry = holdout_registry(calls)",
                      f"  let root = @json.parse({q(json.dumps(DOC,ensure_ascii=False,separators=(',',':')))})",
                      f"  let mut expected = {ast}",
                      '  for _ in 0..<80 { expected=LogicalExpr::Test(TestExpr::FunctionCall("identity",[FunctionArg::LogicalExpr(expected)])) }',
                      f"  let compiled = parse({q(deep_query)},registry~)",
                      '  assert_eq(compiled.segments,[Segment::Child([Selector::Name("items")]),Segment::Child([Selector::Filter(expected)])])',
                      f"  assert_eq(compiled.eval_paths(root,registry~),{q(expected)})",
                      f"  assert_eq(calls,{q(events)})","}",""]
        i+=1
    return lines,(i+30)*3


def diagnostics():
    cases=[]
    for _ in range(12):
        depth=rng.randrange(1,30)
        prefix="$[?@.🙂 || "+"("*depth
        n=len(prefix)
        tail=")"*depth+"]"
        cases.extend([
            (prefix+"length(@)"+tail,f'JsonPathError::TypeError({n},{q("function "+chr(39)+"length"+chr(39)+" returns ValueType and cannot be used directly as a test expression")})'),
            (prefix+"match(@, 'x') == true"+tail,f'JsonPathError::TypeError({n},{q("function "+chr(39)+"match"+chr(39)+" does not return ValueType and cannot be compared")})'),
            (prefix+"@.* == 1"+tail,f'JsonPathError::ParseError({n},"non-singular query cannot be used in comparison")'),
            (prefix+"unknown_fn(@)"+tail,f'JsonPathError::UnknownFunction({n},"unknown_fn")'),
            (prefix+"!!@.a"+tail,f'JsonPathError::ParseError({n+1},"expected filter query or function call after \'!\'")'),
            (prefix+"@.a"+")"*(depth-1)+"]",f'JsonPathError::ParseError({n+3+depth-1},"expected \')\'")'),
        ])
    lines=["""///|
fn holdout_parse_error(text : String) -> JsonPathError? {
  try { ignore(parse(text)); None } catch { e => Some(e) }
}
"""]
    for i in range(0,len(cases),12):
        lines += ["///|", f'test "generated exact logical diagnostic {i//12:02d}" {{']
        for text,err in cases[i:i+12]:
            lines.append(f"  assert_eq(holdout_parse_error({q(text)}),Some({err}))")
        lines += ["}",""]
    return lines,len(cases)


if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("out",nargs="?",type=Path,default=Path("generated_filter_holdout_wbtest.mbt"));a=p.parse_args()
    valid,n=valid_tests();errors,k=diagnostics()
    a.out.write_text("\n".join(valid+errors),encoding="utf-8")
    print(f"valid AST/result/trace assertions={n}; exact diagnostic assertions={k}")
