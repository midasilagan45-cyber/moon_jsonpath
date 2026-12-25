#!/usr/bin/env python3
"""Reproduce the Native JSON Lines vs array workflow (Linux, standard library).

Build exact historical Git snapshots; verify all output IDs and physical lines.
Different output formats: this is a workflow and memory comparison, not a
claim that the JSONL evaluator is faster. Output artifacts are retained.
"""
import json
import sys
import time
import os

BASE = '5484bb17db8a38ca1c8dd6d82ef5dcd510094edf'
CANDIDATE = '3e45d9bfc49b28942123648da7f88ca8f6d250cd'


def measure_child():
    # New small parent process: do not inherit fixture-generation peak RSS.
    output, errors, *cmd = sys.argv[2:]
    with open(output, 'wb') as stdout, open(errors, 'wb') as stderr:
        start = time.perf_counter_ns()
        pid = os.fork()
        if pid == 0:
            os.dup2(stdout.fileno(), 1)
            os.dup2(stderr.fileno(), 2)
            try:
                os.execv(cmd[0], cmd)
            except OSError:
                os._exit(127)
        _, status, usage = os.wait4(pid, 0)
    print(json.dumps({'rc': os.waitstatus_to_exitcode(status),
                      'ms': (time.perf_counter_ns()-start)/1e6,
                      'rss_KiB': usage.ru_maxrss}))


def main():
    import argparse
    import hashlib
    from pathlib import Path
    import statistics
    import subprocess
    from verify_acceptance import snapshot

    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--library', type=Path, default=Path(__file__).resolve().parents[1])
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--base', default=BASE)
    p.add_argument('--candidate', default=CANDIDATE)
    p.add_argument('--trials', type=int, default=7)
    a = p.parse_args()
    if not sys.platform.startswith('linux') or a.trials < 1:
        p.error('requires Linux and a positive trial count')
    repo, out = a.library.resolve(), a.out.resolve()
    if repo == out or repo in out.parents:
        p.error('output must be outside the checkout')
    out.mkdir(parents=True, exist_ok=False)
    refs, paths = {'base': a.base, 'candidate': a.candidate}, {}
    for side, rev in refs.items():
        tree = out / side
        snapshot(repo, tree, rev)
        with (out/f'build-{side}.log').open('wb') as f:
            subprocess.run(['moon','build','--release','--target','native','--frozen','--deny-warn','-j','1','cmd/query'], cwd=tree, stdout=f, stderr=subprocess.STDOUT, check=True)
        paths[side] = tree/'_build/native/release/build/cmd/query/query.exe'
    summaries, fixtures = [], {}
    def encode(x):
        return json.dumps(x, ensure_ascii=False, separators=(',', ':')).encode()
    with (out/'samples.jsonl').open('w') as logs:
        for name, n, pad in [('small',100,64),('larger_records',6000,1900),('many_short',32000,48)]:
            ids = list(range(n))
            records = [encode({'payload': {'id': i, 'status': 'WARN' if i % 5 == 0 else 'INFO', 'message': 'scheduled update 🙂', 'detail': 'sample '+str(i)+' '+('x'*pad)}}) for i in ids]
            af, lf = out/(name+'.json'), out/(name+'.jsonl')
            af.write_bytes(b'['+b','.join(records)+b']'); lf.write_bytes(b'\n'.join(records)+b'\n'); del records
            fixtures[name] = {str(f.name): {'bytes': f.stat().st_size, 'sha256': hashlib.sha256(f.read_bytes()).hexdigest()} for f in (af,lf)}
            assert af.stat().st_size <= 16*1024**2 and lf.stat().st_size <= 16*1024**2
            variants = [('array_base','base',False),('array_candidate','candidate',False),('jsonl_candidate','candidate',True)]
            samples = {tag: [] for tag, _, _ in variants}
            for trial in range(a.trials):
                for tag, side, batch in (variants if trial % 2 == 0 else variants[::-1]):
                    f = lf if batch else af
                    output, errors = out/'stdout.tmp', out/'stderr.tmp'
                    cmd = [str(paths[side]),'--query','$.payload.id' if batch else '$[*].payload.id','--mode','values','--file',str(f)]
                    if batch: cmd += ['--jsonl']
                    sample = json.loads(subprocess.check_output([sys.executable,str(Path(__file__).resolve()),'--child',str(output),str(errors),*cmd], text=True))
                    assert sample['rc'] == 0 and not errors.read_bytes()
                    if batch:
                        raw = output.read_bytes(); assert raw.endswith(b'\n')
                        assert [json.loads(line) for line in raw.split(b'\n')[:-1]] == [{'line': i+1, 'result': [i]} for i in ids]
                    else: assert json.loads(output.read_bytes()) == ids
                    rec = dict(case=name, variant=tag, trial=trial, records=n, input_bytes=f.stat().st_size, output_bytes=output.stat().st_size, **sample)
                    logs.write(json.dumps(rec)+'\n'); logs.flush(); samples[tag].append(rec)
            for tag, values in samples.items():
                summaries.append(dict(case=name, variant=tag, records=n, input_bytes=values[0]['input_bytes'], output_bytes=values[0]['output_bytes'], median_ms=statistics.median(v['ms'] for v in values), median_rss_KiB=statistics.median(v['rss_KiB'] for v in values)))
    (out/'meta.json').write_text(json.dumps({'refs':refs,'fixtures':fixtures},indent=2)+'\n')
    (out/'summary.json').write_text(json.dumps(summaries,indent=2)+'\n')
    print(json.dumps(summaries,indent=2))

if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == '--child':
        measure_child()
    else:
        main()
