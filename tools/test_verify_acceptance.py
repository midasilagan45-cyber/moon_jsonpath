#!/usr/bin/env python3
"""Negative controls for acceptance report validation (not real backend runs)."""
from pathlib import Path
import json
import tempfile
import unittest
import verify_acceptance as v


class AcceptanceFloorsTest(unittest.TestCase):
    def test_current_and_future_counts(self):
        self.assertTrue(v.test_counts_ok(234, 234, 0, False))
        self.assertTrue(v.test_counts_ok(4661, 4661, 0, True))
        self.assertTrue(v.test_counts_ok(240, 240, 0, False))
        self.assertTrue(v.test_counts_ok(4669, 4669, 0, True))
        self.assertFalse(v.test_counts_ok(233, 233, 0, False))
        self.assertFalse(v.test_counts_ok(4660, 4660, 0, True))
        self.assertFalse(v.test_counts_ok(4661, 4660, 1, True))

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
        self.assertEqual(v.output_minima(False, False), dict.fromkeys(v.TARGETS, 2))
        self.assertEqual(v.output_minima(True, False), dict.fromkeys(v.TARGETS, 5))
        self.assertEqual(v.output_minima(True, True), v.OUTPUT_FULL_MIN)

    def test_missing_consumer_report_and_log_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp); logs = out/'logs'; logs.mkdir()
            (logs/'workspace.log').write_text('synthetic unit fixture\n')
            expected = {'x': 1}; (out/'expected-report.json').write_text(json.dumps(expected))
            markers = []
            for t in v.TARGETS:
                for kind in ('check', 'build', 'run'):
                    (logs/f'{kind}-{t}.log').write_text('synthetic unit fixture\n')
                (out/f'report-{t}.json').write_text(json.dumps(expected))
                markers.append(f'{t}: external audit application check/build/run/report OK')
            output = '\n'.join(markers)
            self.assertTrue(v.consumer_evidence_ok(out, out, output, True))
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


if __name__ == '__main__':
    unittest.main()
