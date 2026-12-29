import gzip
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import bench_singular as bench


def fixture():
    # Synthetic unit-test data to verify grading, never used as measurements.
    values = {"stable": 2.0, "stableTwin": 2.0, "candidate": 1.0, "peer": 1.2}
    return [["js", case, phase, group, {
        arm: [n, n * hits, values[arm], .1, .1, 1] for arm in bench.order(phase, group)
    }] for phase in range(2) for case, n, hits in bench.CASES for group in range(10)]


class SingularStudy(unittest.TestCase):
    def test_shape(self):
        self.assertEqual(len(bench.CASES), 15)
        self.assertEqual(len(set(case for case, _, _ in bench.CASES)), 15)
        self.assertEqual(bench.QUERIES["index"], "$.api.operations[0].operationId")
        for key, count, hits in bench.CASES:
            mode, name = key.split("-")
            self.assertEqual(count, 75000 if mode == "prepared" else 7500)
            self.assertEqual(hits, 0 if name == "missing" else 2 if name == "union" else 1)
        for peer in (False, True):
            adapter = bench.interface(peer)
            self.assertIn('name.has_prefix("first-")', adapter)
            self.assertEqual(adapter.count("@lib.compile(" if peer else "@lib.prepare_values("), 2)
            self.assertEqual(adapter.count("@lib.select(" if peer else "@lib.query_values("), 1)

    def test_both_rounds_and_independent_control(self):
        rows = fixture()
        key = ("js", "direct-index")
        proof = bench.evaluate(rows, ["js"])[key]
        self.assertEqual(proof["ratios"], [(1.2, 10), (1.2, 10)])
        self.assertEqual(proof["verdict"], "Git")
        self.assertFalse(proof["flag"])
        self.assertEqual(proof["faster"], [10, 10])
        self.assertEqual(proof["change"], "faster")
        for g in rows[len(rows) // 2:][:10]:
            g[-1]["peer"][2] = .8
            g[-1]["stableTwin"][2] = 3
        revised = bench.evaluate(rows, ["js"])[key]
        self.assertEqual(revised["ratios"], [(1.2, 10), (.8, 0)])
        self.assertEqual(revised["verdict"], "—")
        self.assertTrue(revised["flag"])
        self.assertEqual(revised["us"]["stableTwin"], 2.5)

    def test_control_requires_both_copies(self):
        key = ("js", "direct-index")
        rows = fixture()
        for item in rows:
            item[4]["stableTwin"][2] = .9
        self.assertEqual(bench.evaluate(rows, ["js"])[key]["change"], "inconclusive")
        for item in rows:
            item[4]["stable"][2] = .9
        slower = bench.evaluate(rows, ["js"])[key]
        self.assertEqual(slower["slower"], [10, 10])
        self.assertEqual(slower["change"], "slower")
        self.assertEqual(slower["verdict"], "Git")

    def test_incomplete_reordered_or_forged_groups(self):
        for index, value in [(0, "wasm"), (1, "direct-union"), (2, False), (3, 5), (4, {})]:
            rows = fixture()
            rows[0][index] = value
            with self.assertRaises(ValueError):
                bench.evaluate(rows, ["js"])
        rows = fixture()
        rows[0][4] = dict(reversed(rows[0][4].items()))
        for data in (rows, rows[1:], rows + rows[:1]):
            with self.assertRaises(ValueError):
                bench.evaluate(data, ["js"])

    def test_wrong_counts_nonfinite_or_zero(self):
        for index, value in [(0, 1), (1, 0), (2, False), (2, 0), (2, math.nan),
                             (3, math.inf), (4, -1), (5, 1.5)]:
            rows = fixture()
            rows[0][4]["candidate"][index] = value
            with self.assertRaises(ValueError):
                bench.evaluate(rows, ["js"])

    def test_metadata_and_source_integrity(self):
        with TemporaryDirectory() as folder:
            path = Path(folder) / "example.gz"
            data = {"manifest": bench.manifest(), "library": "a" * 64,
                    "targets": ["js"], "groups": fixture()}
            data["manifest"]["fixture"] = "a" * 64
            path.write_bytes(gzip.compress(json.dumps(data).encode()))
            with self.assertRaises(ValueError):
                bench.replay(path)
            with self.assertRaises(ValueError):
                bench.source_ids("--help")
            data.update(manifest=bench.manifest(), cpu=0, machine="test", sdk="moon", node="node",
                        base_library=bench.BASE_SOURCE, internal=bench.BASE_INTERNAL, native_objects={})
            path.write_bytes(gzip.compress(json.dumps(data).encode()))
            self.assertEqual(bench.read_archive(path), data)
            for key, value in (("sdk", ""), ("cpu", True), ("base_library", "wrong"),
                               ("internal", ""),
                               ("native_objects", {"stable": "b" * 64})):
                path.write_bytes(gzip.compress(json.dumps({**data, key: value}).encode()))
                with self.assertRaises(ValueError):
                    bench.read_archive(path)

    def test_internal_dependency_bound_separately(self):
        sources = {k: "a" * 64 for k in (
            "moon.mod", "moon.pkg", "eval.mbt", "iregexp/moon.pkg",
            "internal/decimal/moon.pkg", "internal/decimal/normalize.mbt",
        )}
        with patch.object(bench, "source_hashes", return_value=sources):
            library, internal = bench.source_ids("HEAD")
            data = {"library": library, "internal": internal}
            bench.check_library(data, "HEAD")
            sources["internal/decimal/normalize.mbt"] = "b" * 64
            with self.assertRaisesRegex(ValueError, "internal library"):
                bench.check_library(data, "HEAD")
            del sources["internal/decimal/normalize.mbt"]
            with self.assertRaisesRegex(ValueError, "internal decimal"):
                bench.source_ids("HEAD")

    def test_public_reference_recomputes_all_cells(self):
        path = bench.ROOT / "docs" / bench.REFERENCE
        data = bench.read_archive(path)
        report = bench.evaluate(data["groups"], data["targets"])
        self.assertEqual(data["internal"], bench.BASE_INTERNAL)
        self.assertEqual((len(report), 4 * len(data["groups"])), (60, 4800))
        # Counts and schedule are still valid after a time is edited.
        # The published file must also pass the independent byte check.
        data["groups"][0][-1]["candidate"][2] *= 1.01
        with TemporaryDirectory() as tmp:
            changed = Path(tmp) / bench.REFERENCE
            changed.write_bytes(gzip.compress(json.dumps(data).encode()))
            with self.assertRaisesRegex(ValueError, "Changed reference timings"):
                bench.read_archive(changed)

    def test_allocation_samples_belong_to_the_timed_objects(self):
        path = bench.ROOT / "docs" / bench.REFERENCE
        data = bench.read_archive(path)
        counts = bench.read_json((path.parent / "singular-allocations.json").read_bytes())
        self.assertEqual(counts["timings"], bench.sha(path))
        self.assertEqual(counts["base"], data["base_library"])
        self.assertEqual(counts["library"], data["library"])
        for arm in ("stable", "candidate"):
            self.assertEqual(counts[arm]["object"], data["native_objects"][arm])
            records = counts[arm]["cases"]
            self.assertEqual(set(records), {case for case, _, _ in bench.CASES})
            for name, n, _ in bench.CASES:
                self.assertEqual(records[name]["iterations"], n)
                samples = records[name]["samples"]
                self.assertEqual(len(samples), 3)
                self.assertEqual(samples, [samples[0]] * 3)
                calls, size = samples[0]
                self.assertTrue(0 < calls <= size)

    def test_offline_results_include_all_scenarios_and_all_warnings(self):
        folder = bench.ROOT / "docs"
        data = bench.read_archive(folder / bench.REFERENCE)
        table = bench.evaluate(data["groups"], data["targets"])
        self.assertEqual(bench.totals(list(table.values())), (60, 60, 0, 1187, 5))
        index = [v for (_, key), v in table.items() if key.endswith("-index")]
        self.assertEqual(bench.totals(index), (12, 12, 0, 238, 2))
        self.assertEqual(sum(v["change"] == "faster" for v in table.values()), 39)
        self.assertFalse(any(v["change"] == "slower" for v in table.values()))
        self.assertEqual(table["wasm-gc", "first-union"]["faster"], [6, 10])
        samples = bench.snapshot_rows(folder / "selector-scenarios.zip", data["library"])
        self.assertEqual(bench.totals(samples), (36, 36, 0, 719, 5))
        payments = [r for r in samples if r["case"].endswith("-payments")]
        self.assertEqual(bench.totals(payments), (12, 12, 0, 240, 0))

    def test_reject_unrelated_scenario_archive_or_library(self):
        archive = bench.ROOT / "docs" / "selector-scenarios.zip"
        with self.assertRaisesRegex(ValueError, "sources differ"):
            bench.snapshot_rows(archive, bench.BASE_SOURCE)
        with TemporaryDirectory() as tmp:
            changed = Path(tmp) / archive.name
            changed.write_bytes(archive.read_bytes() + b"trailing data")
            with self.assertRaisesRegex(ValueError, "Changed scenario archive"):
                bench.snapshot_rows(changed, bench.BASE_SOURCE)
