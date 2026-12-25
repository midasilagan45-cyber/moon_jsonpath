#!/usr/bin/env python3
from pathlib import Path
import json,collections,hashlib
P=Path(__file__).resolve().parent
cases=[json.loads(x)for x in (P/'near_cases.jsonl').read_text().splitlines()]
report={};previous=None
for t in ['js','wasm','wasm-gc','native']:
    f=P/f'consumer-{t}.jsonl';raw=f.read_bytes().decode('utf-8');assert raw.endswith('\n');rows=[json.loads(x)for x in raw[:-1].split('\n')]
    assert len(rows)==len(cases),(t,len(rows));assert not (P/f'consumer-{t}.err').read_text(),t
    kinds=collections.Counter();fail=[]
    for c,r in zip(cases,rows):
        if c['id']!=r['id']or c['valid']!=r['valid']:fail.append((c['id'],'classification'));continue
        if c['valid']:
            if r['values']!=c['values']or r['paths']!=c['paths']:fail.append((c['id'],'result'))
        else:
            kinds[r['kind']]+=1
            if not 0<=r['position']<=len(c['query'])or not r['message']:fail.append((c['id'],'error bounds'))
    cross=[]if previous is None else [r['id']for a,r in zip(previous,rows)if a!=r]
    report[t]={'observations':len(rows),'invalid_categories':dict(kinds),'semantic_failures':fail,'cross_target_differences':cross,'sha256':hashlib.sha256(f.read_bytes()).hexdigest()}
    if previous is None:previous=rows
print(json.dumps(report,ensure_ascii=False,indent=2));(P/'cross_target_consumer_report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
assert all(not x['semantic_failures']and not x['cross_target_differences']for x in report.values())
