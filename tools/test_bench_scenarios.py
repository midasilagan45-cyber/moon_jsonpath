"""Paired measurement controls. Synthetic controls plus a read-only replay of the real archive."""
from contextlib import redirect_stdout
import copy
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from bench_filters import run_groups
from bench_scenarios import REPS, fixture, scenarios
from report_scenarios import grade


def group(peer, candidate=1, stable=1, twin=1):
    return {name: [1, 1, value] for name, value in
            zip(("candidate", "peer", "stable", "stableTwin"), (candidate, peer, stable, twin))}


class ScenarioTests(unittest.TestCase):
    def test_batches_are_ordered_in_both_modes(self):
        data, counts = fixture(scenarios()[::-1])
        cases = json.loads(data.split(b"#|", 1)[1].split(b"\n", 1)[0])
        self.assertEqual(len(cases), 6)
        for mode, reps in REPS.items():
            self.assertEqual(list(counts[mode].values()), [2, 3, 2])
            case = next(row for row in cases if row[0] == mode + "-payments")
            self.assertEqual(case[2:4], [mode == "direct", reps])
            self.assertEqual(len(case[4]), 3)
            self.assertEqual(list(map(len, case[5])), [1, 0, 2])
            self.assertEqual(case[5][0][0]["service"], "pay-db")

    def test_no_partial_or_mixed_inputs(self):
        docs = scenarios()
        mixed = copy.deepcopy(docs)
        mixed[2]["selector"] += ".name"
        for bad in (docs[:-1], docs + docs[:1], mixed):
            with self.assertRaises(ValueError):
                fixture(bad)

    def test_an_extra_rejected_item_still_changes_the_workload(self):
        docs = scenarios()
        docs[0]["document"]["products"].append({"stock": 0, "price": 199})
        with self.assertRaisesRegex(ValueError, "differs from the pinned"):
            fixture(docs)

    def test_symmetric_strict_wins_and_ties(self):
        for a, b, expected in ((1.05, 1, "Git"), (1, 1.05, "MoonJSON"), (1.04, 1, "—"), (1, 1, "—")):
            rows = [group(a, b)] * 8 + [group(1)] * 2
            self.assertEqual(grade([rows, rows])["verdict"], expected)
            self.assertEqual(grade([rows, rows[1:] + [group(1)]])["verdict"], "—")

    def test_flag_drift_and_reject_incomplete_runs(self):
        valid = [group(1.5)] * 10
        self.assertFalse(grade([valid, valid])["flag"])
        for noisy in (0.89, 1.11):
            self.assertTrue(grade([valid, [group(1.5, stable=noisy)] * 10])["flag"])
        for incomplete in ([valid], [valid, valid[:-1]], [valid, valid, valid]):
            with self.assertRaises(ValueError):
                grade(incomplete)

    def test_filter_and_scenario_loops_keep_distinct_budgets(self):
        with tempfile.TemporaryDirectory() as temp, patch("bench_filters.measure") as measure:
            measure.side_effect = lambda cmd, case, n, hits, cpu: [n, n * hits, 1, 1, 1, 1]
            commands = dict.fromkeys(["stable", "stableTwin", "candidate", "peer"])
            counts = {"pod_type": 1, "all_ops": 2}
            with redirect_stdout(io.StringIO()):
                run_groups(Path(temp), "js", "openapi", commands, list(counts), counts, 250, 2)
            self.assertEqual(measure.call_count, 160)
            self.assertEqual({(c.args[1], c.args[2]) for c in measure.call_args_list},
                             {("pod_type", 150000), ("all_ops", 250)})

    def test_checked_archive_reproduces_every_cell(self):
        import zipfile
        from report_scenarios import ARCHIVE, ARCHIVE_SHA256, REVISION, evaluate, sha

        self.assertEqual(sha(ARCHIVE), ARCHIVE_SHA256)
        with zipfile.ZipFile(ARCHIVE) as kit:
            revision, rows = evaluate(zipfile.Path(kit), archived=True)
        self.assertEqual(revision, REVISION)
        self.assertEqual(len(rows), 24)
        self.assertEqual(sum(r["flag"] for r in rows), 6)
        self.assertEqual(sum(r["verdict"] == "Git" for r in rows), 16)
        self.assertEqual(sum(r["verdict"] == "MoonJSON" for r in rows), 4)
        self.assertEqual({r["case"] for r in rows if r["verdict"] == "MoonJSON"}, {"direct-payments"})
