#!/usr/bin/env python3
"""Paired public parse microbenchmark in two independent committed checkouts."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import random
import resource
import shutil
import statistics
import subprocess

CASES = {'simple': (100000, 2), 'union': (60000, 3), 'wildcard': (60000, 3),
         'literal_filter': (40000, 3), 'function_filter': (40000, 3),
         'nested_function': (30000, 1)}
TARGETS = ('js', 'native')


def summarize(rows, trials):
    result = {}
    for target in TARGETS:
        for case in CASES:
            pairs = [{r['arm']: r for r in rows if r['target'] == target
                      and r['case'] == case and r['pair'] == i}
                     for i in range(trials)]
            result[target+'/'+case] = {
                metric: {'ratio': statistics.median(x['A1'][metric]/x['B'][metric] for x in pairs),
                         'AA': statistics.median(x['A1'][metric]/x['A2'][metric] for x in pairs),
                         'wins': sum(x['A1'][metric] > x['B'][metric] for x in pairs)}
                for metric in ('elapsed_us', 'cpu')}
    return result


def main():
    arg = argparse.ArgumentParser(description=__doc__)
    arg.add_argument('--repo', type=Path, default=Path.cwd())
    arg.add_argument('--baseline', required=True)
    arg.add_argument('--candidate', default='HEAD')
    arg.add_argument('--out', type=Path, required=True, help='new output directory outside the repository')
    arg.add_argument('--cpu', type=int, default=None, help='optional Linux CPU affinity')
    arg.add_argument('--trials', type=int, default=7)
    args = arg.parse_args()
    if args.trials < 1:
        arg.error('trials must be positive')
    repo, out = args.repo.resolve(), args.out.resolve()
    if out == repo or repo in out.parents:
        arg.error('output must be outside the source checkout')
    out.mkdir(parents=True, exist_ok=False)
    template = Path(__file__).resolve().parent / 'parser_public_benchmark'
    dirs = {}
    for arm, revision in [('A', args.baseline), ('B', args.candidate)]:
        sha = subprocess.check_output(['git', '-C', str(repo), 'rev-parse', '--verify', revision+'^{commit}'], text=True).strip()
        target = out / arm
        subprocess.run(['git', 'clone', '--local', '--no-checkout', str(repo), str(target)], check=True)
        subprocess.run(['git', '-C', str(target), 'checkout', '--detach', sha], check=True)
        dest = target / 'cmd' / 'parser_public_bench'
        dest.mkdir(exist_ok=False)
        for name in ('main.mbt', 'moon.pkg'):
            shutil.copyfile(template / (name+'.txt'), dest / name)
        for backend in TARGETS:
            subprocess.run(['moon', 'build', 'cmd/parser_public_bench', '--target', backend,
                            '--release', '--frozen', '--deny-warn', '-j', '1'], cwd=target, check=True)
        dirs[arm] = target
    rng = random.Random(202612271951)
    rows = []
    with (out/'raw.jsonl').open('x') as stream:
        for target in TARGETS:
            for case, (reps, segments) in CASES.items():
                for trial in range(args.trials):
                    order = ['A1', 'A2', 'B']
                    rng.shuffle(order)
                    for arm in order:
                        path = dirs['B' if arm == 'B' else 'A'] / ('_build/'+target+'/release/build/cmd/parser_public_bench/parser_public_bench.'+('js' if target == 'js' else 'exe'))
                        command = (['taskset', '-c', str(args.cpu)] if args.cpu is not None else []) + (['node', str(path)] if target == 'js' else [str(path)])
                        before = resource.getrusage(resource.RUSAGE_CHILDREN)
                        r = subprocess.run(command, env=dict(os.environ, PARSER_CASE=case), capture_output=True, text=True, timeout=60)
                        after = resource.getrusage(resource.RUSAGE_CHILDREN)
                        fields = r.stdout.strip().split(',')
                        ok = (r.returncode == 0 and not r.stderr and len(fields) == 4 and fields[0] == case
                              and int(fields[1]) == reps and int(fields[2]) == reps*segments and float(fields[3]) > 0)
                        row = dict(target=target, case=case, pair=trial, arm=arm,
                                   elapsed_us=float(fields[3]) if ok else None,
                                   cpu=after.ru_utime+after.ru_stime-before.ru_utime-before.ru_stime,
                                   ok=ok, sha=hashlib.sha256(path.read_bytes()).hexdigest(), stderr=r.stderr[:500])
                        stream.write(json.dumps(row)+'\n'); stream.flush()
                        if not ok:
                            raise RuntimeError(row)
                        rows.append(row)
    summary = summarize(rows, args.trials)
    (out/'summary.json').write_text(json.dumps(summary, indent=2)+'\n')
    print(json.dumps(summary, indent=2))

if __name__ == '__main__':
    main()
