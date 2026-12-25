#!/usr/bin/env python3
"""Actual public API executable, emit one JSON observation per frozen query.
No expected answers embedded in executable. Cross-target validator independent.
"""
from pathlib import Path
import json
from make_near_grammar import FIXTURE
P=Path(__file__).resolve().parent
header=FIXTURE[:FIXTURE.index('///|\nfn near_check(')]
body='''///|
fn near_observe(raw : String, doc : Json, r : @jsonpath.FuncRegistry) -> Unit {
  let data = try! @json.parse(raw)
  let obj = match data {Json::Object(o)=>o;_=>abort("query object")}
  let q = near_string(obj["query"])
  let id = obj["id"]
  let result = try {
    let parsed = @jsonpath.parse(q,registry=r)
    let n=parsed.eval(doc,registry=r)
    Json::object({"id":id,"valid":Json::boolean(true),"values":Json::array(n.map(fn(n){n.value})),"paths":Json::array(n.map(fn(n){Json::string(n.path.to_string())}))})
  } catch {
    e => {
      let (kind,pos,message) = match e {
        @jsonpath.JsonPathError::LexError(p,m)=>("lex",p,m)
        @jsonpath.JsonPathError::ParseError(p,m)=>("parse",p,m)
        @jsonpath.JsonPathError::TypeError(p,m)=>("type",p,m)
        @jsonpath.JsonPathError::UnknownFunction(p,m)=>("unknown",p,m)
      }
      Json::object({"id":id,"valid":Json::boolean(false),"kind":Json::string(kind),"position":Json::number(pos.to_double()),"message":Json::string(message)})
    }
  }
  println(result.stringify())
}
///|
fn main {
  let registry=near_registry()
  let doc=try! @json.parse(DOCUMENT_PLACEHOLDER)
  let queries : Array[String] = [
QUERY_PLACEHOLDER
  ]
  for q in queries { near_observe(q,doc,registry) }
}
'''
raw=lambda x:json.dumps(x,ensure_ascii=True,separators=(',',':'))
queries=[json.loads(x)for x in (P/'near_cases.jsonl').read_text().splitlines()]
body=body.replace('DOCUMENT_PLACEHOLDER',json.dumps((P/'near_doc.json').read_text().strip())).replace('QUERY_PLACEHOLDER','\n'.join('    '+json.dumps(raw({'id':q['id'],'query':q['query']}))+','for q in queries))
# Avoid unused helper: preserve actual registry and string accessor only.
header=header.replace('///|\nfn near_array(j : Json) -> Array[Json] {match j{Json::Array(a)=>a;_=>abort("oracle array")}}\n','')
(P/'cross_target_consumer.mbt').write_text(header+body)
(P/'cross_target_consumer.pkg').write_text('import { "moonbitlang/core/json", "midasilagan45-cyber/jsonpath" @jsonpath, }\npkgtype(kind: "executable")\n')
print(len(queries))
