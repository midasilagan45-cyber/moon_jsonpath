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

    def test_per_document_compilation_has_distinct_names_and_identical_queries(self):
        from bench_scenarios import ONCE_REPS, adapter, payment_counts

        def parse(data):
            return json.loads(data.split(b"#|", 1)[1].split(b"\n", 1)[0])

        first, counts = fixture(scenarios(), single_use=True)
        original = [row for row in parse(fixture(scenarios())[0]) if row[0].startswith("direct-")]
        for row in original:
            row[0] = row[0].replace("direct-", "first-")
        self.assertEqual(parse(first), original)
        self.assertEqual(ONCE_REPS, {"first": 2500})
        self.assertEqual(payment_counts(counts), {"first": {"first-payments": 3}})
        for peer, prepare, evaluate in ((False, "prepare_values(path)", "eval_values"),
                                        (True, "compile(path[:])", "select")):
            code = adapter(peer, single_use=True)
            self.assertLess(code.index("fn(doc)"), code.index(prepare))
            self.assertLess(code.index(prepare), code.index("q." + evaluate + "(doc)"))
            self.assertNotIn("query_values(", code)
            self.assertNotIn("select(doc, path", code)

    def test_single_use_rejects_mixed_mode_manifest_before_reading_timings(self):
        from bench_scenarios import single_use_adapters
        from report_scenarios import evaluate
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for mode, adapters in ((None, single_use_adapters()), ("prepared", {}), ("first", {}),
                                   ("first", {**single_use_adapters(), "peer": "0" * 64})):
                (root / "environment.json").write_text(json.dumps({"selection_mode": mode, "adapters": adapters}))
                with self.assertRaisesRegex(ValueError, "Unexpected"):
                    evaluate(root)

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
        from bench_scenarios import DESCENDANT, FIELD_FILTER, PREPARED_FIELD, REVISION, SHORT_MATCH, main
        for args, expected in ((["--git-control"], REVISION),
                               (["--git-control", "930de15"], SHORT_MATCH),
                               (["--git-control", "f1441bb"], FIELD_FILTER),
                               (["--git-control", "3cbf8d6"], DESCENDANT),
                               (["--git-control", "6329212"], PREPARED_FIELD)):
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

    def test_source_identity_includes_names_and_bytes(self):
        from report_scenarios import verify_source_files
        wanted = {"nested/test.mbt": "1" * 64}
        self.assertEqual(verify_source_files(wanted, wanted.copy()), 1)
        for changed in ({"nested/test.mbt": "0" * 64}, {}, {**wanted, "moon.pkg": "1" * 64}):
            with self.assertRaisesRegex(ValueError, "Different MoonBit"):
                verify_source_files(wanted, changed)

    def test_source_check_uses_unfiltered_git_blobs(self):
        import hashlib
        from report_scenarios import source_hashes
        tree = (b"100644 blob ab\tnested/mod.mbt\0" b"100644 blob ba\tnested/moon.pkg\0"
                b"100644 blob 00\tcase_test.mbt\0" b"100644 blob 10\tcase_wbtest.mbt\0"
                b"120000 blob 20\talias.mbt\0" b"100644 blob 30\tREADME.md\0")
        data = b"ab blob 2\nx\n\nba blob 0\n\n"
        with patch("report_scenarios.subprocess.check_output", side_effect=[tree, data]) as git:
            self.assertEqual(source_hashes("HEAD"), {"nested/mod.mbt": hashlib.sha256(b"x\n").hexdigest(),
                                                     "nested/moon.pkg": hashlib.sha256(b"").hexdigest()})
            self.assertEqual(git.call_args.args[0], ["git", "cat-file", "--batch"])
            self.assertEqual(git.call_args.kwargs["input"], b"ab\nba\n")
        for malformed in (data[:-1], data + b"\n", data.replace(b"ab blob", b"xx blob")):
            with patch("report_scenarios.subprocess.check_output", side_effect=[tree, malformed]):
                with self.assertRaisesRegex(ValueError, "Git"):
                    source_hashes("HEAD")

    def test_source_check_rejects_inapplicable_inputs_before_git(self):
        from report_scenarios import FIELD_STUDY, FIELD_SHA256, SHORT_MATCH, check_source
        with patch("report_scenarios.subprocess.check_output") as git:
            for ref in ("--all", "main", "HEAD^", "abcdef", "", "1" * 41):
                with self.assertRaisesRegex(ValueError, "commit ID"):
                    check_source(FIELD_STUDY, FIELD_SHA256, SHORT_MATCH, ref)
            with self.assertRaisesRegex(ValueError, "archive digest"):
                check_source(FIELD_STUDY, "0" * 64, SHORT_MATCH, "HEAD")
            with self.assertRaisesRegex(ValueError, "Unexpected Git control"):
                check_source(FIELD_STUDY, FIELD_SHA256, "0" * 40, "HEAD")
            git.assert_not_called()

    def test_walk_study_replays_both_inputs_and_native_counters(self):
        from bench_scenarios import FIELD_FILTER
        from report_scenarios import walk_study
        primary, extra, allocations = walk_study()
        self.assertEqual(len(primary[1]), 24)
        self.assertEqual(len(extra[1]), 16)
        self.assertEqual(allocations, [(176, 4524), (45, 1328)])
        self.assertTrue(all(row["control"] == FIELD_FILTER for row in primary[1] + extra[1]))
        for case in ("direct-payments", "direct-endpoints", "walk"):
            hits = [r for r in primary[1] + extra[1] if r["case"] == case]
            self.assertEqual(len(hits), 4)
            self.assertTrue(all(row["verdict"] == "Git" for row in hits))
        self.assertEqual(sum(row["flag"] for row in extra[1]), 7)
        self.assertEqual({r["target"] for r in extra[1] if r["verdict"] == "MoonJSON"}, {"js", "wasm"})

    def test_control_and_fixture_must_identify_the_same_openapi_experiment(self):
        import zipfile
        from report_scenarios import FIELD_STUDY, WALK_STUDY, openapi_results
        with zipfile.ZipFile(FIELD_STUDY) as first, zipfile.ZipFile(WALK_STUDY) as second:
            a, b = [json.loads(z.read("openapi/environment.json")) for z in (first, second)]
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                for left, right in ((a, b), (b, a)):
                    for key in ("stable", "counts", "reps", "fixture"):
                        (root / "environment.json").write_text(json.dumps({**left, key: right[key]}))
                        with self.assertRaisesRegex(ValueError, "Unexpected OpenAPI"):
                            openapi_results(root)

    def test_prepared_study_distinguishes_reuse_and_single_use(self):
        from bench_scenarios import DESCENDANT
        from report_scenarios import prepared_study
        primary, extra, first, allocations = prepared_study()
        self.assertEqual([len(table) for _, table in (primary, extra, first)], [24, 16, 12])
        self.assertEqual(allocations, [(71, 2388), (14, 384)])
        self.assertEqual(first[0], extra[0])
        self.assertTrue(all(row["control"] == DESCENDANT for row in primary[1] + extra[1] + first[1]))
        self.assertTrue(all(row["case"].startswith("prepared-") for row in extra[1]))
        self.assertEqual({r["case"] for r in first[1]}, {"first-payments", "first-catalog", "first-endpoints"})
        self.assertEqual(sum(row["verdict"] == "Git" for row in first[1]), 8)
        for case in ("direct-payments", "prepared-payments", "direct-endpoints"):
            rows = [row for row in primary[1] if row["case"] == case]
            self.assertEqual(len(rows), 4)
            self.assertTrue(all(row["verdict"] == "Git" for row in rows))

    def test_single_use_replay_rejects_mixed_inputs_and_log_changes(self):
        import zipfile
        from report_scenarios import PREPARED_STUDY, first_results, main
        with zipfile.ZipFile(PREPARED_STUDY) as kit, tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            manifest = json.loads(kit.read("first/environment.json"))
            manifest["targets"] = ["wasm"]
            path = root / "environment.json"
            (root / "wasm").mkdir()
            for name in ("fixture.mbt", "wasm/raw.jsonl", "wasm/summary.jsonl"):
                (root / name).write_bytes(kit.read("first/" + name))
            path.write_text(json.dumps(manifest))
            with patch("sys.argv", ["report", "--run", str(root)]), redirect_stdout(io.StringIO()) as text:
                main()
                self.assertIn("first-payments", text.getvalue())
                self.assertNotIn("direct-payments", text.getvalue())
            for key, changed in (("workload", "direct"), ("script", "0" * 64), ("reps", REPS["prepared"]),
                                 ("counts", {"direct-payments": 0}), ("stable", "a" * 40), ("targets", [])):
                path.write_text(json.dumps({**manifest, key: changed}))
                with self.assertRaisesRegex(ValueError, "Unexpected single-use"):
                    first_results(root)
            path.write_text(json.dumps(manifest))
            log = root / "wasm/summary.jsonl"
            log.write_bytes(log.read_bytes().replace(b"{", b"{ ", 1))
            with self.assertRaisesRegex(ValueError, "log hashes"):
                first_results(root)

    def test_prepared_openapi_rejects_direct_fixture(self):
        import zipfile
        from report_scenarios import PREPARED_STUDY, WALK_STUDY, openapi_results
        with zipfile.ZipFile(PREPARED_STUDY) as a, zipfile.ZipFile(WALK_STUDY) as b:
            prepared, direct = [json.loads(z.read("openapi/environment.json")) for z in (a, b)]
            self.assertEqual(prepared["counts"], direct["counts"])
            self.assertEqual(prepared["reps"], direct["reps"])
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                for digest in (None, direct["script"], "0" * 64):
                    changed = {**prepared, "script": digest}
                    (root / "environment.json").write_text(json.dumps(changed))
                    with self.assertRaisesRegex(ValueError, "Unexpected OpenAPI"):
                        openapi_results(root)
                for src, other in ((direct, prepared), (prepared, direct)):
                    for key in ("stable", "fixture"):
                        (root / "environment.json").write_text(json.dumps({**src, key: other[key]}))
                        with self.assertRaisesRegex(ValueError, "Unexpected OpenAPI"):
                            openapi_results(root)

    def test_once_study_replays_all_three_routes_and_reports_the_index_loss(self):
        from report_scenarios import once_study, payment_spread
        primary, independent, first, allocations = once_study()
        self.assertEqual(allocations, [(398, 11958), (284, 8130)])
        for block, count, leads, groups, flags in ((primary, 24, 24, 480, 10),
                                                   (first, 12, 12, 238, 5),
                                                   (independent, 16, 12, 266, 5)):
            self.assertEqual(block[0], primary[0])
            self.assertEqual(len(block[1]), count)
            self.assertEqual(sum(r["verdict"] == "Git" for r in block[1]), leads)
            self.assertEqual(sum(n for row in block[1] for _, n in row["ratios"]), groups)
            self.assertEqual(sum(row["flag"] for row in block[1]), flags)
        self.assertEqual([(r["target"], r["case"]) for r in independent[1] if r["verdict"] == "MoonJSON"],
                         [("wasm", "first-index")])
        self.assertEqual([(mode, round(lo, 3), above, wider, noisy)
                          for mode, lo, above, wider, noisy in payment_spread()],
                         [("direct", 1.284, 80, 80, 38), ("prepared", 2.643, 80, 80, 48),
                          ("first", 1.089, 80, 77, 43)])

    def test_single_use_logs_cannot_be_relabelled_or_substituted(self):
        import zipfile
        from report_scenarios import ONCE_STUDY, evaluate, openapi_results
        with zipfile.ZipFile(ONCE_STUDY) as z, tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / "environment.json"
            (root / "fixture.mbt").write_bytes(z.read("first/fixture.mbt"))
            for folder, reader in (("first", evaluate), ("openapi", openapi_results)):
                data = json.loads(z.read(folder + "/environment.json"))
                for key, new in (("adapters", {}), ("selection_mode", "direct"),
                                 ("counts", {}), ("fixture", "f" * 64), ("reps", REPS)):
                    path.write_text(json.dumps({**data, key: new}))
                    with self.assertRaises(ValueError, msg=key):
                        reader(root)
            data = json.loads(z.read("first/environment.json"))
            data["targets"] = ["js"]
            path.write_text(json.dumps(data))
            d = root / "js" / "first"
            d.mkdir(parents=True)
            for name in ("raw.jsonl", "summary.jsonl"):
                (d / name).write_bytes(z.read("first/js/first/" + name))
            self.assertEqual(len(evaluate(root)[1]), 3)
            (d / "raw.jsonl").write_bytes(z.read("scenarios/js/direct/raw.jsonl"))
            with self.assertRaises(ValueError):
                evaluate(root)

    def test_chart_and_readme_use_the_replayed_groups(self):
        from xml.etree import ElementTree
        from render_payment_chart import DEST, TARGETS, MODES, chart
        from report_scenarios import once_study, ROOT
        svg = chart()
        self.assertEqual(DEST.read_text(encoding="utf-8"), svg)
        ElementTree.fromstring(svg)
        primary, _, first, _ = once_study()
        rows = {(row["target"], row["case"]): row for row in primary[1] + first[1]}
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("](docs/payment-comparison.svg)", readme)
        for backend, label in TARGETS:
            fields = [label]
            for mode, _ in MODES:
                cell = rows[backend, mode + "-payments"]
                self.assertEqual([w for _, w in cell["ratios"]], [10, 10])
                text = " / ".join(f"{r:.3f}" for r, _ in cell["ratios"])
                fields.append(text + (" †" if cell["flag"] else ""))
            self.assertIn("| " + " | ".join(fields) + " |", readme.splitlines())
