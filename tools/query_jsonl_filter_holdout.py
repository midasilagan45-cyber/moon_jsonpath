#!/usr/bin/env python3
"""Independent synthetic filter/first/exists oracle for real four-target CLI.
197 mixed JSON records in 5 modes, plus prefix prior to a malformed record.
"""
import argparse
from pathlib import Path
import os
import random
import tempfile
from query_jsonl_smoke import BatchSuite, TARGETS, ROOT, q, rows


def run(s):
    rng = random.Random(903451)
    docs = []
    for i in range(197):
        doc = {'items': [{'active': rng.choice([True, False]), 'id': rng.choice([None, False, 0, i, '键\n🍎\ufeff'])} for _ in range(rng.randrange(0, 9))]}
        docs.append({} if i % 11 == 0 else doc)
    source = ''.join(q(d)+('\r\n' if i % 2 else '\n') for i,d in enumerate(docs))[:-1]
    path = '$.items[?@.active == true].id'
    s.build()
    for mode in ('nodes','paths','values','first','exists'):
        expected = []
        for doc in docs:
            result = [{'path': f"$['items'][{i}]['id']", 'value': it['id']} for i,it in enumerate(doc.get('items',[])) if it['active']]
            values = [x['value'] for x in result]
            expected.append({'nodes': result, 'paths': [x['path'] for x in result], 'values': values,
                             'first': {'found': True, 'value': values[0]} if values else {'found': False}, 'exists': bool(values)}[mode])
        s.verify('filter_holdout_'+mode, s.args(path,mode,source),rows(*expected))
    raw = '\n'.join(q(d) for d in docs[:31])+'\n{"x":1,"x":2}\n'+q(docs[-1])
    s.verify('filter_holdout_prefix',s.args('$','values',raw),rows(*[[doc] for doc in docs[:31]]),code=4,kind='invalid_json',line=32)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--library',type=Path,default=ROOT)
    p.add_argument('--moon',default=os.environ.get('MOON_BIN','moon'))
    p.add_argument('--moonrun',default=os.environ.get('MOONRUN_BIN','moonrun'))
    p.add_argument('--node',default=os.environ.get('NODE_BIN','node'))
    p.add_argument('--targets',nargs='+',choices=TARGETS,default=list(TARGETS))
    a = p.parse_args()
    with tempfile.TemporaryDirectory(prefix='jsonl-filter-holdout-') as temp:
        for target in a.targets:
            work = Path(temp)/target; work.mkdir()
            run(BatchSuite(target,a.library.resolve(),a.moon,a.moonrun,a.node,work))
    print(q({'targets':a.targets,'verified_rows':1016*len(a.targets),'status':'PASS'}))

if __name__ == '__main__':
    main()
