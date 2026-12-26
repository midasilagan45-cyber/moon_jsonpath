#!/usr/bin/env python3
"""Read only the pinned public Kubernetes schema; never call a cluster."""
import argparse, json, hashlib, pathlib, subprocess, re, collections
from time import monotonic
P=argparse.ArgumentParser(); P.add_argument('--data',type=pathlib.Path,required=True);P.add_argument('--native',type=pathlib.Path,required=True); P.add_argument('--wasm',type=pathlib.Path,required=True);P.add_argument('--moonrun',type=pathlib.Path,required=True);P.add_argument('--out',type=pathlib.Path,required=True);a=P.parse_args()
def require(condition, message):
    if not condition:
        raise SystemExit(f"OpenAPI audit failed: {message}")

raw=a.data.read_bytes()
require(hashlib.sha256(raw).hexdigest()=='d3b0cdc2fda15c753206d25ab459dc7c12df64e2fd652b6809687471ea751c37', 'input SHA-256 differs from pinned schema')
doc=json.loads(raw); paths=doc['paths']; defs=doc['definitions']; a.out.mkdir(parents=True,exist_ok=False)
path=lambda *parts:'$'+''.join("['"+v.replace('\\','\\\\').replace("'","\\'")+"']" for v in parts)
ops=[(p,m,o) for p,v in paths.items() if isinstance(v,dict) for m,o in v.items() if isinstance(o,dict) and 'operationId' in o]
row=lambda p,v:{'path':p,'value':v}
cases=[('list-operation-ids','$.paths.*[?@.operationId && match(@.operationId, "list.*")].operationId',[row(path('paths',p,m,'operationId'),o['operationId']) for p,m,o in ops if isinstance(o['operationId'],str) and re.fullmatch('list.*',o['operationId'])]),('at-least-three-required-fields','$.definitions[?@.required && count(@.required[*]) >= 3].required',[row(path('definitions',k,'required'),v['required']) for k,v in defs.items() if isinstance(v.get('required'),list) and len(v['required'])>=3]),('group-version-kind',"$.definitions[?@['x-kubernetes-group-version-kind']]['x-kubernetes-group-version-kind']",[row(path('definitions',k,'x-kubernetes-group-version-kind'),v['x-kubernetes-group-version-kind']) for k,v in defs.items() if 'x-kubernetes-group-version-kind' in v]),('response-200',"$.paths.*[?@.operationId && @.responses['200']].operationId",[row(path('paths',p,m,'operationId'),o['operationId']) for p,m,o in ops if isinstance(o.get('responses'),dict) and '200' in o['responses']]),('pod-containers',"$['definitions']['io.k8s.api.core.v1.PodSpec']['properties']['containers']",[row(path('definitions','io.k8s.api.core.v1.PodSpec','properties','containers'),defs['io.k8s.api.core.v1.PodSpec']['properties']['containers'])]),('array-ref-properties',"$.definitions.*.properties[?@.type == 'array' && @.items['$ref']].items['$ref']",[row(path('definitions',k,'properties',name,'items','$ref'),p['items']['$ref']) for k,v in defs.items() for name,p in v.get('properties',{}).items() if isinstance(p,dict) and p.get('type')=='array' and isinstance(p.get('items'),dict) and '$ref' in p['items']])]
policy=a.out/'read-policy.json';policy.write_text(json.dumps({'fs':{'read':[str(a.data.resolve().parent)]}})); canon=lambda x:json.dumps(x,ensure_ascii=False,sort_keys=True,separators=(',',':')); report=[]
for name,query,expected in cases:
 require(bool(expected), f'{name}: independent expected results are empty')
 (a.out/f'{name}.expected.json').write_text(json.dumps(expected,ensure_ascii=False,indent=2)+'\n')
 for target,prefix in [('native',[str(a.native.resolve())]),('wasm',[str(a.moonrun.resolve()),'--policy',str(policy.resolve()),str(a.wasm.resolve()),'--'])]:
  t=monotonic();r=subprocess.run([*prefix,'--query',query,'--file',str(a.data.resolve()),'--mode','nodes'],capture_output=True,text=True,timeout=90);elapsed=monotonic()-t
  (a.out/f'{name}.{target}.json').write_text(r.stdout);(a.out/f'{name}.{target}.stderr').write_text(r.stderr)
  require(r.returncode==0 and not r.stderr, f'{name}/{target}: exit={r.returncode}; stderr={r.stderr[:500]!r}')
  try:
   actual=json.loads(r.stdout)
  except json.JSONDecodeError as exc:
   raise SystemExit(f'OpenAPI audit failed: {name}/{target}: invalid JSON output') from exc
  require(isinstance(actual,list), f'{name}/{target}: expected JSON array')
  require(len(actual)==len(expected) and collections.Counter(map(canon,actual))==collections.Counter(map(canon,expected)), f'{name}/{target}: observed {len(actual)} matches, expected {len(expected)} with identical paths and values')
  report.append({'case':name,'target':target,'matches':len(actual),'seconds':elapsed,'actual_sha256':hashlib.sha256(r.stdout.encode()).hexdigest()});print(name,target,len(actual),'PASS',flush=True)
(a.out/'report.json').write_text(json.dumps({'source_commit':'f28b4c9efbca5c5c0af716d9f2d5702667ee8a45','data_sha256':hashlib.sha256(raw).hexdigest(),'bytes':len(raw),'operations':len(ops),'paths':len(paths),'definitions':len(defs),'results':report},indent=2)+'\n')
