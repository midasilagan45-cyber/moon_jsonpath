import json
import unittest

import compare_releases as compare


class CompareTests(unittest.TestCase):
    def test_distribution_and_pairs(self):
        tests = compare.corpus()
        self.assertEqual(len(tests), 753)
        self.assertEqual(sum(bool(c.get("invalid_selector")) for c in tests), 270)
        self.assertEqual(sum("results" in c for c in tests), 9)
        for t in tests:
            options = compare.alternatives(t)
            self.assertEqual(not options, bool(t.get("invalid_selector")))
            for values, paths in options:
                self.assertEqual(len(values), len(paths))
        with self.assertRaises(ValueError):
            compare.alternatives({"results": [[], []], "results_paths": [[]]})

    def test_scenario_source_locations(self):
        samples = compare.scenarios()
        self.assertEqual([len(t["result"]) for t in samples], [2, 1, 0, 2, 2])
        self.assertEqual(samples[1]["result_paths"], ["$['spans'][1]"])
        self.assertEqual(samples[3]["result_paths"], ["$['spans'][0]", "$['spans'][1]"])
        self.assertEqual([t["name"] for t in samples], [
            "locations", "payments-1", "payments-2", "payments-3", "endpoints"])
        for sample in samples:
            self.assertEqual(len(sample["result_paths"]), len(sample["result"]))

    @staticmethod
    def record(index, case):
        out = {"values": case["result"], "paths": case["result_paths"], "consistent": True}
        return {"id": index, "own": out, "peer": out}

    def test_incomplete_unknown_or_duplicate_rows_cannot_pass(self):
        cases = compare.corpus()[:2]
        first = self.record(0, cases[0])
        last = dict(id=1, own="rejected", peer="accepted")
        good = [first, last]
        report = compare.report(good, cases)
        self.assertEqual((report["own"], report["peer"]), (2, 1))
        self.assertEqual(report["exceptions"][0]["id"], 1)
        for bad in [good + good, good[:1], [first, first], [last, first],
                    [dict(first, id=False), last], [first, dict(last, peer="invalid")],
                    [dict(first, own={}), last], [first, dict(last, extra=0)]]:
            with self.assertRaises(ValueError):
                compare.report(bad, cases)

    def test_project_counts_stay_outside_cts(self):
        samples = compare.scenarios()
        rows = [self.record(753 + i, t) for i, t in enumerate(samples)]
        r = compare.report(rows, samples, offset=753)
        self.assertEqual((r["own"], r["peer"], r["count"]), (5, 5, 5))
        with self.assertRaises(ValueError):
            compare.report(rows, samples)

    def test_values_and_paths_must_use_the_same_permutation(self):
        case = dict(results=[[False, 1], [1, False]], results_paths=[["a", "b"], ["b", "a"]])
        record = dict(values=[False, 1], paths=["b", "a"], consistent=True)
        self.assertEqual(compare.outcome(record, case), "path_mismatch")
        self.assertEqual(compare.outcome(dict(record, values=[1, False]), case), "ok")
        self.assertEqual(compare.outcome(dict(record, values=[1, 0]), case), "value_mismatch")
        self.assertEqual(compare.outcome(dict(record, consistent=False), case), "value_api_mismatch")
        self.assertEqual(compare.outcome("rejected", case), "rejected_valid")

    def test_jsonl_splits_only_at_physical_newlines(self):
        sample = compare.corpus()[524]
        row = self.record(524, sample)
        raw = json.dumps(row, ensure_ascii=False) + "\n"
        self.assertIn("\u2028", raw)
        self.assertEqual(compare.parse_lines(raw), [row])
        with self.assertRaises(RuntimeError):
            compare.parse_lines(raw[:-1])
        with self.assertRaises(ValueError):
            compare.parse_lines('{"id":0,"id":1}\n')

    def test_generated_program_has_no_expected_values(self):
        case = dict(selector="$.x", document={}, result=["not-an-input"], result_paths=["never"])
        source = compare.generate([case])
        self.assertNotIn("not-an-input", source)
        self.assertNotIn("never", source)

    def test_saved_observations_cover_all_targets_and_examples(self):
        targets = compare.replay()
        self.assertEqual(set(targets), set(compare.TARGETS))
        for data in targets.values():
            self.assertEqual(data["cts"]["count"], 753)
            self.assertEqual(data["examples"]["count"], 5)

    def test_modified_archive_is_rejected_before_use(self):
        from pathlib import Path
        from tempfile import TemporaryDirectory
        with TemporaryDirectory() as temp:
            invalid = Path(temp) / "bad.zip"
            invalid.write_bytes(compare.ARCHIVE.read_bytes() + b"extra")
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                compare.replay(invalid)

    def test_strict_comparison_accepts_only_matching_nonempty_subsets(self):
        recorded = compare.replay()
        compare.verify_recorded({"js": recorded["js"]}, recorded)
        for bad in [{}, {"unknown": recorded["js"]},
                    {"js": dict(recorded["js"], sha256="wrong")},
                    {"js": dict(recorded["js"], examples={})}]:
            with self.assertRaises(ValueError):
                compare.verify_recorded(bad, recorded)
