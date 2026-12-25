#!/usr/bin/env python3
"""Actual standalone public I-Regexp consumer; embeds pattern and texts only,
never the independent oracle answers. Emit one observation per pattern.
"""
import json,pathlib
P=pathlib.Path(__file__).resolve().parent
cases=[json.loads(x)for x in (P/'language_cases.jsonl').read_text().splitlines()]
raw=lambda x:json.dumps(x,ensure_ascii=True,separators=(',',':'))
header='''///|
fn observe_obj(j : Json) -> Map[String,Json] { match j {Json::Object(o)=>o;_=>abort("input object")} }
///|
fn observe_arr(j : Json) -> Array[Json] { match j {Json::Array(a)=>a;_=>abort("input array")} }
///|
fn observe_str(j : Json) -> String { match j {Json::String(s)=>s;_=>abort("input string")} }
///|
fn error_observation(id : Json, e : @iregexp.RegexError) -> Json {
  let (kind,pos,detail) = match e {
    @iregexp.RegexError::UnexpectedEof(p)=>("eof",p,[])
    @iregexp.RegexError::UnexpectedChar(p,c)=>("character",p,[Json::string(c.to_string())])
    @iregexp.RegexError::InvalidEscape(p,s)=>("escape",p,[Json::string(s)])
    @iregexp.RegexError::InvalidRange(p,a,b)=>("range",p,[Json::string(a.to_string()),Json::string(b.to_string())])
    @iregexp.RegexError::InvalidQuantifier(p,s)=>("quantifier",p,[Json::string(s)])
    @iregexp.RegexError::UnknownCategory(p,s)=>("category",p,[Json::string(s)])
    @iregexp.RegexError::UnclosedGroup(p)=>("group",p,[])
    @iregexp.RegexError::UnclosedClass(p)=>("class",p,[])
  }
  Json::object({"id":id,"valid":Json::boolean(false),"kind":Json::string(kind),"position":Json::number(pos.to_double()),"detail":Json::array(detail)})
}
///|
fn observe_case(raw : String) -> Unit {
  let obj=observe_obj(try! @json.parse(raw))
  let pattern=observe_str(obj["pattern"])
  let result=try {
    let re=@iregexp.compile(pattern)
    let checks=observe_arr(obj["texts"]).map(fn(t){
      let text=observe_str(t)
      Json::array([Json::boolean(re.full_match(text)),Json::boolean(re.search(text))])
    })
    Json::object({"id":obj["id"],"valid":Json::boolean(true),"matches":Json::array(checks)})
  } catch { e=>error_observation(obj["id"],e) }
  println(result.stringify())
}
///|
fn main {
  let cases : Array[String] = [
CASES
  ]
  for c in cases {observe_case(c)}
}
'''
rows=[{'id':c['id'],'pattern':c['pattern'],'texts':[x['text']for x in c['checks']]}for c in cases]
(P/'regex_consumer.mbt').write_text(header.replace('CASES','\n'.join('    '+json.dumps(raw(r))+','for r in rows)))
(P/'regex_consumer.pkg').write_text('import { "moonbitlang/core/json", "midasilagan45-cyber/jsonpath/iregexp" @iregexp, }\npkgtype(kind: "executable")\n')
print(len(rows))
