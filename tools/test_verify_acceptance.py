#!/usr/bin/env python3
"""Negative controls for acceptance report validation (not real backend runs)."""
from pathlib import Path
import json
import tempfile
import unittest
import contextlib
import io
import subprocess
import sys
from unittest.mock import patch
from check_ci_test_log import validated_summary
import query_cli_smoke as cli
import query_document_numeric_holdout as numeric
import query_jsonl_smoke as jsonl
from verify_acceptance import REGULAR_MIN
import verify_acceptance as v


class AcceptanceFloorsTest(unittest.TestCase):
    def test_current_and_future_counts(self):
        for full, floor in ((False, v.REGULAR_MIN), (True, v.FULL_MIN)):
            self.assertTrue(v.test_counts_ok(floor, floor, 0, full))
            self.assertTrue(v.test_counts_ok(floor + 7, floor + 7, 0, full))
            self.assertFalse(v.test_counts_ok(floor - 1, floor - 1, 0, full))
            self.assertFalse(v.test_counts_ok(floor, floor - 1, 1, full))
        self.assertFalse(v.test_counts_ok(301, 301, 0, False))
        self.assertFalse(v.test_counts_ok(4728, 4728, 0, True))

    def test_aggregate_cannot_hide_a_missing_target(self):
        for minima in (v.CLI_MIN, v.JSONL_MIN, v.LEXER_MIN, v.NUMERIC_MIN, v.OUTPUT_FULL_MIN):
            self.assertTrue(v.target_counts_ok(minima, minima, sum(minima.values())))
            larger = dict(minima); larger['js'] += 5
            self.assertTrue(v.target_counts_ok(larger, minima, sum(larger.values())))
            masked = dict(minima); masked['js'] += 5; masked['native'] -= 5
            self.assertFalse(v.target_counts_ok(masked, minima, sum(masked.values())))
            missing = dict(minima); missing.pop('wasm'); missing['js'] += minima['wasm']
            self.assertFalse(v.target_counts_ok(missing, minima, sum(missing.values())))
            self.assertFalse(v.target_counts_ok(minima, minima, sum(minima.values()) + 1))
            invalid = dict(minima); invalid['js'] = True
            self.assertFalse(v.target_counts_ok(invalid, minima, sum(invalid.values())))

    def test_target_rows_reject_duplicates_and_failed_counts(self):
        rows = [{"target": t, "passed": n, "total": n, "failed": 0} for t, n in v.NUMERIC_MIN.items()]
        self.assertEqual(v.target_passes(rows, True), v.NUMERIC_MIN)
        self.assertIsNone(v.target_passes(rows + [rows[0]], True))
        changed = [dict(r) for r in rows]; changed[0]['failed'] = 1
        self.assertIsNone(v.target_passes(changed, True))
        changed = [dict(r) for r in rows]; changed[0]['passed'] = True
        self.assertIsNone(v.target_passes(changed, True))
        changed = [dict(r) for r in rows]; changed[0]['total'] += 1
        self.assertIsNone(v.target_passes(changed, True))

    def test_duplicate_json_members_fail(self):
        with self.assertRaises(ValueError):
            v.json_rows('{"jsonl_passed":138,"targets":{"js":29,"js":41}}', 'jsonl_passed')
        self.assertEqual(v.json_rows('noise\n{"status":"SUMMARY"}', 'status'), [{"status": "SUMMARY"}])

    def test_host_conditional_output_minima(self):
        for posix, full, expected in ((False, False, (4, 2, 2, 2)), (True, False, (8, 6, 6, 6)),
                                      (True, True, (20, 18, 13, 18))):
            minima = v.output_minima(posix, full)
            self.assertEqual(minima, dict(zip(v.TARGETS, expected)))
            missing = dict(minima)
            missing["js"] -= 1
            self.assertFalse(v.target_counts_ok(missing, minima, sum(missing.values())))

    def test_published_floors_match_the_runner(self):
        lines = (v.ROOT / "docs/acceptance-runner.md").read_text(encoding="utf-8").splitlines()
        expected = {
            "常规测试": dict.fromkeys(v.TARGETS, v.REGULAR_MIN),
            "完整测试": dict.fromkeys(v.TARGETS, v.FULL_MIN),
            "单文档": v.CLI_MIN,
            "JSON Lines": v.JSONL_MIN,
            "长查询 Unicode": v.LEXER_MIN,
            "长十进制文档": v.NUMERIC_MIN,
            "输出（Linux /dev/full）": v.OUTPUT_FULL_MIN,
            "输出（POSIX 无 /dev/full）": v.output_minima(True, False),
            "输出（非 POSIX）": v.output_minima(False, False),
        }
        for title, counts in expected.items():
            rows = [line for line in lines if line.startswith(f"| {title} |")]
            self.assertEqual(len(rows), 1, title)
            actual = [int(item.strip()) for item in rows[0].strip("|").split("|")[1:]]
            self.assertEqual(actual, [counts[t] for t in v.TARGETS], title)

    def test_io_boundary_requires_complete_raw_records_and_artifacts(self):
        probe = v.io_boundary
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "evidence"; out.mkdir()
            work = Path(tmp) / "checkout"; work.mkdir()
            artifacts = {}
            records = []
            for case in probe.fixtures():
                for target in probe.TARGETS:
                    for source in probe.SOURCES:
                        detail = {"kind": case.kind, "exit_code": case.code, "line": case.line} if case.code else None
                        records.append({"case": case.name, "target": target, "source": source,
                                        "status": "pass", "input_sha256": v.hashlib.sha256(case.data).hexdigest(),
                                        "exit": case.code, "actual": case.expected,
                                        "diagnostic": detail, "errors": []})
            for target in probe.TARGETS:
                ext = {"js": "js", "native": "exe", "wasm": "wasm"}[target]
                artifact = work / f"_build/{target}/release/build/cmd/query/query.{ext}"
                artifact.parent.mkdir(parents=True)
                artifact.write_bytes(target.encode())
                artifacts[target] = v.sha(artifact)
                (out / f"build-{target}.log").write_text("synthetic unit fixture")
            summary = {"status": "pass", "cases": probe.EXPECTED_CASES,
                       "total": probe.EXPECTED_TOTAL, "fixture_manifest_sha256": probe.FIXTURE_MANIFEST_SHA256,
                       "failure": [], "matrix_errors": [], "artifact_sha256": artifacts,
                       "counts": {t: {"pass": n, "total": n} for t, n in v.IO_BOUNDARY_COUNTS.items()}}
            def write_summary(value):
                (out / "summary.json").write_text(json.dumps(value))
            def write_rows(value):
                (out / "results.jsonl").write_text("\n".join(map(json.dumps, value)) + "\n")
            write_summary(summary); write_rows(records)
            self.assertTrue(v.io_boundary_evidence_ok(out, work))
            for changed in (
                dict(summary, total=162),
                dict(summary, counts={"js": {"pass": 112, "total": 112}, "native": {"pass": 56, "total": 56}}),
                dict(summary, fixture_manifest_sha256="0" * 64),
                dict(summary, artifact_sha256=dict(artifacts, wasm="0" * 64)),
            ):
                with self.subTest(changed=changed):
                    write_summary(changed)
                    self.assertFalse(v.io_boundary_evidence_ok(out, work))
            write_summary(summary)
            for changed in (records[:-1], records[:-1] + [records[0]],
                            [dict(records[0], actual=["wrong"])] + records[1:]):
                write_rows(changed)
                self.assertFalse(v.io_boundary_evidence_ok(out, work))
            write_rows(records)
            (out / "build-js.log").rename(out / "missing-build-js.log")
            self.assertFalse(v.io_boundary_evidence_ok(out, work))

    def test_missing_consumer_report_and_log_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp); logs = out/'logs'; logs.mkdir()
            (logs/'workspace.log').write_text('synthetic unit fixture\n')
            expected = {'x': 1, 'enabled': True}; (out/'expected-report.json').write_text(json.dumps(expected))
            markers = []
            for t in v.TARGETS:
                for kind in ('check', 'build', 'run'):
                    (logs/f'{kind}-{t}.log').write_text('synthetic unit fixture\n')
                (out/f'report-{t}.json').write_text(json.dumps(expected))
                markers.append(f'{t}: external audit application check/build/run/report OK')
            output = '\n'.join(markers)
            self.assertTrue(v.consumer_evidence_ok(out, out, output, True))
            (out/'report-native.json').write_text('{"x":1,"enabled":1}')
            self.assertFalse(v.consumer_evidence_ok(out, out, output, True))
            (out/'report-native.json').write_text('{"x":2}')
            self.assertFalse(v.consumer_evidence_ok(out, out, output, True))
            (out/'report-native.json').write_text(json.dumps(expected))
            (logs/'run-wasm.log').unlink()
            self.assertFalse(v.consumer_evidence_ok(out, out, output, True))

    def test_smoke_requires_real_api_receipt_and_matching_interfaces(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp); logs = out/'logs'; logs.mkdir(); (out/'iregexp').mkdir()
            for p in ('pkg.generated.mbti','iregexp/pkg.generated.mbti'):
                (out/p).write_text('synthetic interface fixture\n')
            (logs/'workspace.log').write_text('unit fixture\n')
            (logs/'library-info.log').write_text('unit fixture\n')
            (logs/'interfaces.sha256').write_text('\n'.join(f'{v.sha(out/p)}  {p}' for p in ('pkg.generated.mbti','iregexp/pkg.generated.mbti'))+'\n')
            marks=[]
            for t in v.TARGETS:
                for kind in ('check', 'build', 'run'):
                    (logs/f'consumer-{kind}-{t}.log').write_text('unit fixture\n'+('CONSUMER_SMOKE_OK\n' if kind=='run' else ''))
                (logs/f'library-cli-{t}.log').write_text('MoonBit 语言实战\nMatches (4)\n')
                marks.append(f'{t}: check/build/run/CLI OK')
            marks.append('All four external consumer and demo targets passed; public declarations unchanged.')
            output='\n'.join(marks)
            self.assertTrue(v.consumer_evidence_ok(out, out, output, False))
            self.assertFalse(v.consumer_evidence_ok(out, out, output+'\n'+marks[0], False))
            (logs/'consumer-run-js.log').write_text('synthetic missing real marker\n')
            self.assertFalse(v.consumer_evidence_ok(out, out, output, False))
            (logs/'consumer-run-js.log').write_text('CONSUMER_SMOKE_OK\n')
            (out/'pkg.generated.mbti').write_text('unexpected interface change')
            self.assertFalse(v.consumer_evidence_ok(out, out, output, False))


class GateRegressions(unittest.TestCase):
    def test_first_boolean_and_jsonl_line_types(self):
        for cls,out,expected in ((cli.Suite,'{"found":1}',{'found': True}),
                                 (jsonl.BatchSuite,'{"line":true,"result":{"found":0}}\n',jsonl.rows({'found':False}))):
            s=cls('js',Path('.'),'moon','moonrun','node',Path('.'))
            with self.subTest(cls=cls.__name__), patch.object(s,'invoke',return_value=(0,out,'')), self.assertRaises(RuntimeError):
                (s.success if cls is cli.Suite else s.verify)('synthetic',[],expected)
        s=cli.Suite('js',Path('.'),'moon','moonrun','node',Path('.'))
        for invalid,expected in (('0',False), ('1',True), ('{"found":0}',{'found':False})):
            with self.subTest(invalid=invalid),patch.object(s,'invoke',return_value=(0,invalid,'')),self.assertRaises(RuntimeError):
                s.success('synthetic',[],expected)
        for out,expected in (('true',True), ('false',False), ('[1.0]',[1])):
            with self.subTest(out=out),patch.object(s,'invoke',return_value=(0,out,'')),contextlib.redirect_stdout(io.StringIO()):
                s.success('synthetic',[],expected)

    def test_numeric_diagnostic_channel_and_code(self):
        case={'name':'invalid-1','query':'$','raw':'{','mode':'values','batch':False,'expected_error':'invalid_json'}
        err={'error':{'kind':'invalid_json','exit_code':4,'message':'synthetic'}}; valid=json.dumps(err)
        def outcome(stdout,stderr):
            def response(argv,**kwargs):
                if 'js.js' in str(argv[:2]):out,err=stdout,stderr
                elif 'wasm-gc.wasm' in str(argv[:2]):out,err=valid,''
                else:out,err='',valid
                return subprocess.CompletedProcess(argv,4,out.encode(),err.encode())
            with tempfile.TemporaryDirectory() as root, patch.object(numeric,'cases',return_value=[case]),patch.object(sys,'argv',['probe','--artifacts',root,'--work',root,'--expect-pass']),patch.object(numeric.subprocess,'run',side_effect=response),contextlib.redirect_stdout(io.StringIO()):
                try: numeric.main(); return 0
                except SystemExit as e: return e.code
        self.assertEqual(outcome('',valid),0)
        for out,error in ((valid,''),('[]',valid),('',json.dumps({'error':dict(err['error'],exit_code=0)}))):
            with self.subTest(out=out,error=error):self.assertNotEqual(outcome(out,error),0)

    def test_full_summary_lines_but_no_partial_or_embedded_candidates(self):
        good=f'Total tests: {REGULAR_MIN}, passed: {REGULAR_MIN}, failed: 0.'
        self.assertEqual(validated_summary(good+'\n'),(REGULAR_MIN,REGULAR_MIN,0))
        self.assertIsNone(validated_summary('Example: "'+good+'"\nWarning: no tests found.'))
        self.assertIsNone(validated_summary(good+'\nTotal tests: 3, passed: 2, failed: '))


if __name__ == '__main__':
    unittest.main()
