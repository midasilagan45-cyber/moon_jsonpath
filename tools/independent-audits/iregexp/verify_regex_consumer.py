#!/usr/bin/env python3
import json,pathlib,hashlib,collections
P=pathlib.Path(__file__).resolve().parent
cases=[json.loads(x) for x in (P/'language_cases.jsonl').read_text().splitlines()]
result={};first=None
for t in ['js','wasm','wasm-gc','native']:
 p=P/f'consumer-{t}.jsonl';raw=p.read_bytes();assert raw.endswith(b'\n');rows=[json.loads(x)for x in raw[:-1].split(b'\n')]
 assert len(rows)==len(cases)and not (P/f'consumer-{t}.err').read_bytes(),t
 errors=[];kinds=collections.Counter();checks=0
 for c,r in zip(cases,rows):
  if r['id']!=c['id']or r['valid']!=c['valid']:errors.append([c['id'],'parse status']);continue
  if c['valid']:
   expect=[[x['full'],x['search']]for x in c['checks']];checks+=len(expect)
   if r['matches']!=expect:errors.append([c['id'],'match/search results'])
  else:
   kinds[r['kind']]+=1
   if not 0<=r['position']<=len(c['pattern']):errors.append([c['id'],'offset outside scalar range'])
 differences=[]if first is None else [r['id']for q,r in zip(first,rows)if q!=r]
 result[t]={'patterns':len(rows),'input_text_cases':checks,'invalid_categories':dict(kinds),'reference_discrepancies':errors,'cross_target_discrepancies':differences,'sha256':hashlib.sha256(raw).hexdigest()}
 if first is None:first=rows
print(json.dumps(result,indent=2));(P/'consumer_report.json').write_text(json.dumps(result,indent=2)+'\n')
assert all(not r['reference_discrepancies']and not r['cross_target_discrepancies']for r in result.values())
