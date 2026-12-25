#!/usr/bin/env python3
"""Independent callback-free single-filter/path/order oracle (Python values)."""
import json, random
from pathlib import Path
E=Path(__file__).resolve().parents[1]
q=lambda v:json.dumps(v,ensure_ascii=False,separators=(',',':'))
rng=random.Random(9535122501)
cases=[]
def emit(query,doc,results):
    cases.append((query,doc,[v for p,v in results],[p for p,v in results]))
def record():
    d={'status':rng.choice(['ok','ERROR','错误🙂']), 'id':rng.randrange(5), 'flag':rng.choice([False,True,None]),'v':rng.choice([None,False,'ok','🙂',1,2])}
    if rng.random()<.3:d.pop('v')
    if rng.random()<.3:d.pop('flag')
    if rng.random()<.2:return rng.choice([None,0,'scalar'])
    return d
def predicate(v):
    return isinstance(v,dict) and v.get('status')=='ERROR' and v.get('id',-1)>=2
for _ in range(24):
    rows=[record() for i in range(rng.randrange(0,18))]
    obj={'rows':rows,'limit':2}
    emit('$.rows[?@.status=="ERROR" && @.id>=$.limit].v',obj,
        [(f"$['rows'][{i}]['v']",r['v']) for i,r in enumerate(rows) if predicate(r) and 'v' in r])
    emit('$.rows[?@.status=="ERROR" && @.id>=$.limit]',obj,
        [(f"$['rows'][{i}]",r) for i,r in enumerate(rows) if predicate(r)])
    buckets=[{'rows':[record() for i in range(rng.randrange(0,12))]} for j in range(rng.randrange(0,6))]
    obj={'buckets':buckets,'limit':2}
    # Prefix reversed slice; suffix duplicate field. First may be in a later
    # matching row when the field is missing in earlier matching rows.
    emit('$.buckets[::-1].rows[?@.status=="ERROR" && @.id>=$.limit]["v","v"]',obj,
        [(f"$['buckets'][{j}]['rows'][{i}]['v']",r['v']) for j in range(len(buckets)-1,-1,-1)
         for i,r in enumerate(buckets[j]['rows']) if predicate(r) and 'v' in r for dup in range(2)])
    rows={f"key{i}":record() for i in range(rng.randrange(0,10))}
    emit('$[?@.flag && !(@.status=="ok")].v',rows,
        [(f"$['{k}']['v']",r['v']) for k,r in rows.items() if isinstance(r,dict) and 'flag' in r and r.get('status')!='ok' and 'v' in r])
for q1, doc, expected in [
    ('$[?@==null]', [1, None, None], [("$[1]",None),("$[2]",None)]),
    ('$[?@==false]', [0, False, None], [("$[1]",False)]),
    ('$[?@.vals[*]].v',[{'vals':[], 'v':0},{'vals':[None],'v':False},{'vals':[False],'v':2}], [("$[1]['v']",False),("$[2]['v']",2)]),
    ('$..rows[?@.id==7].x',{'A':{'rows':[{'id':0},{'id':7,'x':'🙂'},{'id':7,'x':None}]},'Z':{'rows':[{'id':7,'x':2}]}},[("$['A']['rows'][1]['x']","🙂"),("$['A']['rows'][2]['x']",None),("$['Z']['rows'][0]['x']",2)]),
    ('$[?@.id==1][?@.v==2]',[{'id':1,'a':{'v':2}},{'id':1,'a':{'v':0}}],[("$[0]['a']",{'v':2})]), # conservative multi-filter fallback
    ('$[0,?@.id==1].v',[{'id':0,'v':0},{'id':1,'v':1},{'id':1,'v':2}],[("$[0]['v']",0),("$[1]['v']",1),("$[2]['v']",2)]),
    ('$[?@.flags[?@==true]].v',[{'flags':[False],'v':1},{'flags':[True],'v':2}],[("$[1]['v']",2)]), # conservative nested-filter fallback
]: emit(q1,doc,expected)
L=['///|','fn check_new_first(query : String, raw : String, expected_raw : String, expected_paths : Array[String]) -> Unit raise Error {',
   '  let doc = @json.parse(raw)','  let expected = @json.parse(expected_raw)','  guard expected is Json::Array(values) else { abort("oracle") }',
   '  let compiled = @jsonpath.parse(query)','  assert_eq(compiled.eval_values(doc), values)','  assert_eq(compiled.eval_paths(doc), expected_paths)',
   '  assert_eq(compiled.eval_first(doc), values.get(0))','  assert_eq(compiled.eval_exists(doc), values.length() != 0)',
   '  assert_eq(@jsonpath.query_first(query,doc), values.get(0))','  assert_eq(@jsonpath.exists(query,doc), values.length() != 0)','}','']
for i,(query,doc,vals,paths) in enumerate(cases):
 L+=['///|',f'test "independent single filter first/order oracle {i:03d}" {{','  check_new_first('+','.join([q(query),q(q(doc)),q(q(vals)),q(paths)])+')','}','']
source='\n'.join(L)
destination=E/'generated_callback_free_first_holdout_test.mbt'
destination.write_text(source,encoding='utf-8')
print(len(cases),'independent cases ->',destination.name)
