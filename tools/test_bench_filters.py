"""Negative controls for the optional release benchmark. No SDK or network."""
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import bench_filters as bench
import bench_support as support


class BenchmarkTests(unittest.TestCase):
    def test_each_process_order_includes_a_control(self):
        for phase in range(2):
            groups = [bench.order(phase, i) for i in range(10)]
            for seq in groups:
                self.assertCountEqual(seq, bench.ARMS)
            for a, b in zip(groups[::2], groups[1::2]):
                self.assertEqual(a, b[::-1])
            for column in zip(*groups[:4]):
                self.assertCountEqual(column, bench.ARMS)

    def test_wrong_or_nonfinite_output_cannot_win(self):
        parse = lambda s: bench.parse_time(s, "rare", 2500, 1)
        self.assertEqual(parse("rare,2500,2500,0.1\n"), [2500, 2500, 0.1])
        for row in ("common,2500,2500,1", "rare,2500,2499,1", "rare,2499,2499,1",
                    "rare,2500,2500,-1", "rare,2500,2500,nan", "rare,2500,2500,inf",
                    "rare,2500,2500,0", "rare,2500,2500,1\nrare,2500,2500,1"):
            with self.subTest(row=row), self.assertRaises(ValueError):
                parse(row)

    def test_median_uses_paired_times(self):
        rows = []
        for a, b in [(1, 3), (10, 2), (10, 40), (10, 100), (30, 60)] * 2:
            rows.append({arm: [1, 1, value, 1, 1, 32] for arm, value in
                         zip(bench.ARMS, [a, a, b, 2 * b])})
        with self.assertRaises(ValueError):
            bench.summary(rows[:-1])
        result = bench.summary(rows)
        self.assertAlmostEqual(result["ratios"]["stable"], 1 / 3)
        self.assertEqual(result["both_wins"], 2)
        self.assertEqual(result["wins_vs_peer"], 10)
        self.assertEqual(result["ratios"]["peer"], 2)

    def test_missing_reordered_and_tampered_groups(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            value = [2, 0, 1.5, 0.5, 0.4, 16]
            records, summaries = [], []
            for phase in range(2):
                rows = []
                for i in range(10):
                    order = bench.order(phase, i)
                    row = {arm: value for arm in order}
                    rows.append(row)
                    records.append(dict(target="js", case="none", phase=phase, group=i, order=order, rows=row))
                summaries.append(dict(target="js", case="none", phase=phase, **bench.summary(rows)))

            def check(raw, stats):
                for name, lines in (("raw", raw), ("summary", stats)):
                    (path / (name + ".jsonl")).write_text("\n".join(map(json.dumps, lines)))
                return bench.verify_saved(path, "js", ["none"], {"none": 0}, 2)

            self.assertEqual(len(check(records, summaries)), 2)
            for bad in (records[:-1], records[::-1], records[:10] * 2):
                with self.assertRaises(ValueError):
                    check(bad, summaries)
            summaries[0]["both_wins"] = 10
            with self.assertRaises(ValueError):
                check(records, summaries)

    def test_only_named_final_artifact_is_used(self):
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp)
            (out / ".demo.unoptimized.wasm").touch()
            (out / "other.wasm").touch()
            with self.assertRaises(RuntimeError):
                support.artifact(out, "demo.wasm")
            (out / "demo.wasm").touch()
            self.assertEqual(support.artifact(out, "demo.wasm"), out / "demo.wasm")
            (out / "child").mkdir()
            (out / "child/demo.wasm").touch()
            with self.assertRaises(RuntimeError):
                support.artifact(out, "demo.wasm")

    def test_untracked_nested_manifest_is_detected(self):
        with tempfile.TemporaryDirectory() as temp:
            repo = Path(temp)
            subprocess.run(["git", "init", "-q"], cwd=repo, check=True)
            nested = repo / "internal" / "decimal"
            nested.mkdir(parents=True)
            (nested / "moon.pkg").touch()
            with patch.object(bench, "ROOT", repo), self.assertRaisesRegex(ValueError, "Commit the library"):
                bench.committed()

    def test_archive_and_destination_checks(self):
        with self.assertRaises(ValueError):
            support.verified(b"modified", "0" * 64, "test")
        with self.assertRaises(ValueError):
            support.fresh(support.ROOT / "_build")
        archive = io.BytesIO()
        with zipfile.ZipFile(archive, "w") as z:
            z.writestr("../other", "unexpected")
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp)
            with self.assertRaises(FileExistsError):
                support.fresh(out)
            with self.assertRaises(ValueError):
                support.install(out, {"module/lib": archive.getvalue()})
            self.assertFalse((out / ".mooncakes/module/other").exists())
