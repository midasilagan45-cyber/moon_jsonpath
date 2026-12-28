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

    def test_payment_subset_and_git_control_use_the_same_fixture(self):
        from bench_scenarios import OWN, PEER, locked_packages, payment_counts
        _, counts = fixture(scenarios())
        self.assertEqual(payment_counts(counts), {
            "prepared": {"prepared-payments": 3}, "direct": {"direct-payments": 3},
        })
        self.assertIn(OWN, locked_packages(False))
        self.assertNotIn(OWN, locked_packages(True))
        self.assertIn(PEER, locked_packages(True))

    def test_replay_rejects_inconsistent_selection_or_control(self):
        import zipfile
        from report_scenarios import ARCHIVE, REVISION, evaluate
        with zipfile.ZipFile(ARCHIVE) as kit, tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = json.loads(kit.read("environment.json"))
            (root / "fixture.mbt").write_bytes(kit.read("fixture.mbt"))
            for bad in ({"selection": "payments"}, {"selection": "other"}, {"stable": REVISION}):
                (root / "environment.json").write_text(json.dumps({**data, **bad}))
                with self.assertRaisesRegex(ValueError, "Unexpected coverage"):
                    evaluate(root)

    def test_two_control_ranges_are_recomputed_from_payment_archive(self):
        from report_scenarios import display, payment_study
        revision, rows = payment_study()
        direct = {r["target"]: r for r in rows if r["case"] == "direct-payments"}
        expected = {"js": (1.695, 1.856), "wasm": (1.710, 1.733),
                    "wasm-gc": (1.630, 1.743), "native": (1.956, 1.998)}
        self.assertEqual(set(direct), set(expected))
        for target, limits in expected.items():
            self.assertEqual(tuple(round(x, 3) for x in direct[target]["control_range"]), limits)
            self.assertEqual(direct[target]["both_wins"], [10, 10])
            self.assertEqual(direct[target]["verdict"], "—")
        with redirect_stdout(io.StringIO()) as text:
            display(revision, rows)
        self.assertIn("js | direct-payments | 1.695–1.856 | 10 / 10 | 1.005 / 1.068 | 5 / 8", text.getvalue())

    def test_git_control_option_resolves_only_pinned_commits(self):
        from bench_scenarios import REVISION, SHORT_MATCH, main
        for args, expected in ((["--git-control"], REVISION),
                               (["--git-control", "930de15"], SHORT_MATCH)):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp) / "run"
                with (patch("sys.argv", ["bench", *args, "--out", str(root)]),
                      patch("bench_scenarios.sys.platform", "linux"),
                      patch("bench_scenarios.os.sched_getaffinity", create=True, return_value={2}),
                      patch("bench_scenarios.committed", return_value="a" * 40),
                      patch("bench_scenarios.source") as sources,
                      patch("bench_scenarios.archives", side_effect=InterruptedError),
                      patch("bench_scenarios.subprocess.check_output", return_value="test")):
                    with self.assertRaises(InterruptedError):
                        main()
                manifest = json.loads((root / "environment.json").read_text())
                self.assertEqual(manifest["stable"], expected)
                self.assertEqual(manifest["candidate"], "a" * 40)
                self.assertEqual([c.args[0] for c in sources.call_args_list], ["a" * 40, expected])

    def test_field_study_replays_both_builds_and_native_counters(self):
        from bench_scenarios import SHORT_MATCH
        from report_scenarios import display, field_study
        primary, extra, allocations = field_study()
        self.assertEqual(len(primary[1]), 24)
        self.assertEqual(len(extra[1]), 12)
        self.assertEqual(allocations, [(404, 12426), (176, 5658)])
        payments = [r for r in primary[1] if r["case"] == "direct-payments"]
        self.assertEqual(len(payments), 4)
        for row in payments:
            self.assertEqual(row["control"], SHORT_MATCH)
            self.assertEqual(row["verdict"], "Git")
            self.assertFalse(row["flag"])
            self.assertEqual([wins for _, wins in row["ratios"]], [10, 10])
        self.assertEqual({r["target"] for r in extra[1] if r["verdict"] == "MoonJSON"},
                         {"js", "wasm", "native"})
        self.assertEqual({r["case"] for r in extra[1] if r["verdict"] == "MoonJSON"}, {"index"})
        with redirect_stdout(io.StringIO()) as text:
            display(*primary)
        self.assertIn("930de15 / Git | Wins vs both", text.getvalue())
        self.assertNotIn("86ce61f / Git", text.getvalue())

    def test_run_reads_a_single_openapi_target_and_rejects_fixture_drift(self):
        import zipfile
        from report_scenarios import FIELD_STUDY, main
        with zipfile.ZipFile(FIELD_STUDY) as kit, tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            manifest = json.loads(kit.read("openapi/environment.json"))
            manifest["targets"] = ["native"]
            for case in ("read", "either", "index"):
                dest = root / "native" / case
                dest.mkdir(parents=True)
                for leaf in ("raw.jsonl", "summary.jsonl"):
                    (dest / leaf).write_bytes(kit.read(f"openapi/native/{case}/{leaf}"))
            path = root / "environment.json"
            path.write_text(json.dumps(manifest))
            with patch("sys.argv", ["report", "--run", str(root)]), redirect_stdout(io.StringIO()) as text:
                main()
                self.assertIn("Git 2 MoonJSON 1 undecided 0", text.getvalue())
                path.write_text(json.dumps({**manifest, "fixture": "0" * 64}))
                with self.assertRaisesRegex(ValueError, "Unexpected OpenAPI"):
                    main()
