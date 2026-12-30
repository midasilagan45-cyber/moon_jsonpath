"""Check the string-only workload, the timing schedule and the paired thresholds."""
from copy import deepcopy
import contextlib
import io
from tempfile import TemporaryDirectory
import math
import unittest

import bench_iregexp as b


def example_rows():
    return [["js", name, phase, group,
             {k: [b.REPS, b.REPS * sum(flags), 1.0 if k != "peer" else 1.1, 0.2, 0.1, 1024]
              for k in b.positions(phase, group)}]
            for phase in range(2) for name, _, _, _, flags in b.fixture() for group in range(10)]


class RegexMeasurements(unittest.TestCase):
    def test_workload_and_versions(self):
        cases = b.fixture()
        self.assertEqual([sum(row[-1]) for row in cases], [12, 16, 8, 12])
        self.assertEqual([len(row[3]) for row in cases], [20] * 4)
        for text, answers in (
            ("repay-api", [False, True, False, True]),
            ("pay-支付", [True] * 4), ("pay-𐐀", [True] * 4),
            ("pay-😀", [True, True, False, False]),
            ("pay-abc9", [True, True, False, True]),
            ("pay-x\n", [False, True, False, True]),
        ):
            self.assertEqual([row[4][row[3].index(text)] for row in cases], answers)
        self.assertIn(b.OWN, b.versions("0.3.3"))
        self.assertNotIn(b.OWN, b.versions("sha256:" + "d" * 64))
        with self.assertRaises(ValueError):
            b.versions("0.3.2")

    def test_balanced_and_complete(self):
        for phase in range(2):
            for group in range(0, 10, 2):
                a, c = (b.positions(phase, i) for i in (group, group + 1))
                self.assertEqual(a, c[::-1])
                self.assertCountEqual(a, b.MODES)
        rows = example_rows()
        wrong = sorted(rows, key=lambda row: ([c[0] for c in b.fixture()].index(row[1]), row[2], row[3]))
        for bad in (rows[:-1], rows + rows[:1], rows[1:] + rows[:1], wrong):
            with self.assertRaises(ValueError):
                b.evaluate(bad, b.fixture(), ["js"])
        for index, value in ((0, 5), (1, 10), (2, 0), (2, math.inf), (2, math.nan), (3, 0), (4, 0), (5, True)):
            bad = deepcopy(rows)
            bad[-1][4]["reuse"][index] = value
            with self.assertRaises(ValueError):
                b.evaluate(bad, b.fixture(), ["js"])
        rows[0][4].pop("twin")
        with self.assertRaises(ValueError):
            b.evaluate(rows, b.fixture(), ["js"])

    def test_two_rounds_required_and_noise_exposed(self):
        rows = example_rows()

        def cell():
            return b.evaluate(rows, b.fixture(), ["js"])["js", "simple-full"]

        self.assertEqual(cell()["peer/direct"]["winner"], "direct")
        self.assertEqual(cell()["direct/reuse"]["winner"], "-")
        self.assertFalse(cell()["flag"])
        for row in rows[:10]:
            row[4]["twin"][2] = 2
        self.assertTrue(cell()["flag"])
        for row in rows[:3]:
            row[4]["peer"][2] = 0.9
        self.assertEqual(cell()["peer/direct"]["winner"], "-")
        rows[2][4]["peer"][2] = 1.1
        self.assertEqual(cell()["peer/direct"]["winner"], "direct")
        for row in rows[40:50]:
            row[4]["peer"][2] = 1.04
        self.assertEqual(cell()["peer/direct"]["winner"], "-")
        for row in rows:
            row[4]["peer"][2] = 0.8
            row[4]["reuse"][2] = 0.2
        self.assertEqual(cell()["peer/direct"]["winner"], "peer")
        self.assertEqual(cell()["direct/reuse"]["winner"], "reuse")


    def test_changes_compare_same_call_lifetimes(self):
        cases = b.fixture() + b.additional_cases()
        self.assertEqual([sum(r[-1]) for r in cases[4:]], [8, 9, 11, 9, 3])
        self.assertTrue(all(len(case[3]) == 20 and len(case[4]) == 20 for case in cases))
        rows = [["native", name, phase, group,
                 {k: [b.REPS, b.REPS * sum(flags), 2.0 if k in ("new", "old-reuse") else 1.0,
                      0.2, 0.1, 1024] for k in b.positions(phase, group, True)}]
                for phase in range(2) for name, _, _, _, flags in cases for group in range(10)]
        table = b.evaluate(rows, cases, ["native"], True)
        for cell in table.values():
            self.assertEqual(cell["old/new"]["winner"], "old")
            self.assertEqual(cell["old-reuse/new-reuse"]["winner"], "new-reuse")
            self.assertNotIn("flag", cell)
        with self.assertRaises(ValueError):
            b.evaluate(rows, cases, ["native"])
        with self.assertRaises(ValueError):
            b.evaluate(rows, cases, ["native", "native"], True)

    def test_heap_probe_requires_both_controls(self):
        from check_iregexp_heap import DOCUMENT_BYTES, verify
        good = dict(copy=100, raw=DOCUMENT_BYTES, regex=250, cache=1000)
        verify(good)
        for key, value in (("raw", 0), ("copy", DOCUMENT_BYTES),
                           ("regex", DOCUMENT_BYTES // 4), ("cache", DOCUMENT_BYTES // 4)):
            with self.assertRaises(ValueError):
                verify({**good, key: value})

    def test_released_archive(self):
        path = b.ROOT / "docs/iregexp-releases.json.gz"
        self.assertEqual(b.hashlib.sha256(path.read_bytes()).hexdigest(),
                         "3aa63b0a944009e7dd4e4ca542d7ad2d99616e2e8cf0b53bf57678fc6b0aab46")
        with TemporaryDirectory() as tmp:
            wrong = b.Path(tmp) / path.name
            wrong.write_bytes(path.read_bytes() + b"x")
            with self.assertRaisesRegex(ValueError, "Changed reference archive"):
                b.replay(wrong)
        with contextlib.redirect_stdout(io.StringIO()):
            table = b.replay(path)
        self.assertEqual(len(table), 16)
        for cell in table.values():
            self.assertEqual(cell["peer/direct"]["winner"], "peer")
            self.assertEqual(cell["direct/reuse"]["winner"], "reuse")
            self.assertFalse(cell["flag"])


    def test_git_controls_keep_independent_inputs_and_true_fallbacks(self):
        cases = b.workloads(4)
        self.assertEqual(cases[:2], b.timed_extra()[-2:])
        self.assertEqual([r[0] for r in cases[2:]], [
            "edge-code", "verb", "tag", "deep", "late", "split", "wrong-class"])
        self.assertEqual([sum(r[-1]) for r in cases], [9, 3, 6, 10, 10, 10, 7, 6, 11])
        self.assertTrue(all(len(r[3]) == len(r[4]) == 20 for r in cases))
        for bad in (True, 4.0, "4", -1, 5):
            with self.assertRaises(ValueError):
                b.workloads(bad)
        old, new = ["sha256:" + d * 64 for d in "ab"]
        self.assertEqual(b.versions(new, True, old), {"old": old, "new": new})
        for invalid in ("main", b.LOCK[b.OWN][0], old[:-1]):
            with self.assertRaises(ValueError):
                b.versions(new, True, invalid)
            with self.assertRaises(ValueError):
                b.versions(invalid, True, old)

    def test_control_replay_binds_both_versions_and_native_objects(self):
        from unittest.mock import patch
        cases = b.controls()
        old, new = ["sha256:" + d * 64 for d in "ab"]
        groups = [["native", name, phase, group, {
            k: [b.REPS, b.REPS * sum(flags), 2.0 if k in ("old", "new-reuse") else 1.0, 1.0, 0.1, 1024]
            for k in b.positions(phase, group, True)}]
            for phase in range(2) for name, _, _, _, flags in cases for group in range(10)]
        record = dict(format=4, library=new, versions=b.versions(new, True, old),
                      fingerprint=b.fingerprint(cases), targets=["native"], groups=groups,
                      native_objects={"old": "1" * 64, "new": "2" * 64})
        with TemporaryDirectory() as tmp, patch.object(b, "library_id", side_effect={"a": old, "b": new}.__getitem__):
            path = b.Path(tmp) / "control.gz"

            def check(data, after="b", before="a"):
                path.write_bytes(b.gzip.compress(b.json.dumps(data).encode()))
                return b.validated(path, after, before)[1]

            cells = check(record)
            self.assertEqual(len(cells), 9)
            for cell in cells.values():
                self.assertEqual(cell["old/new"]["winner"], "new")
                self.assertEqual(cell["old-reuse/new-reuse"]["winner"], "old-reuse")
            for after, before in (("a", "a"), ("b", "b"), ("a", "b")):
                with self.assertRaises(ValueError):
                    check(record, after, before)
            for changed in (dict(groups=groups[:-1]), dict(versions=b.versions(old, True, new)),
                            dict(native_objects=None), dict(native_objects={"old": "1" * 64}),
                            dict(native_objects={"old": "x" * 64, "new": "2" * 64})):
                with self.assertRaises(ValueError):
                    check({**record, **changed})
            with self.assertRaisesRegex(ValueError, "identical"):
                check({**record, "versions": {"new": new, "old": new}}, "b", "b")

    def test_four_extra_workloads(self):
        from compare_iregexp import reference
        archived = reference()
        rows = b.fixture() + b.additional_cases()
        for results in archived["results"].values():
            eligible = [case for i, case in enumerate(rows) if i >= len(b.fixture())
                        and results["git"][i] == results["peer"][i]]
            self.assertEqual(b.timed_extra(), eligible)
        with contextlib.redirect_stdout(io.StringIO()):
            table = b.replay(b.ROOT / "docs/iregexp-extra.json.gz")
        self.assertEqual(len(table), 16)
        self.assertEqual(sum(cell["flag"] for cell in table.values()), 2)
        for (_, name), cell in table.items():
            expected = "peer" if name.startswith("fallback-") else "direct"
            self.assertEqual(cell["peer/direct"]["winner"], expected)

    def test_git_archive(self):
        with contextlib.redirect_stdout(io.StringIO()):
            table = b.replay(b.ROOT / "docs/iregexp-git.json.gz")
        self.assertEqual(len(table), 16)
        self.assertEqual(sum(cell["flag"] for cell in table.values()), 4)
        for cell in table.values():
            self.assertEqual(cell["peer/direct"]["winner"], "direct")
            self.assertEqual([w for _, w in cell["peer/direct"]["ratio"]], [10, 10])

    def test_delta_needs_only_this_library_in_the_cache(self):
        import bench_support
        from unittest.mock import patch
        with TemporaryDirectory() as tmp, patch.dict(b.os.environ, {"MOON_HOME": tmp}):
            registry = b.Path(tmp) / "registry"
            payload = b"local archive"
            entry = {"name": b.OWN, "version": "0.3.3", "checksum": b.hashlib.sha256(payload).hexdigest()}
            index = registry / "index/user" / (b.OWN + ".index")
            index.parent.mkdir(parents=True)
            index.write_text(b.json.dumps(entry), encoding="utf-8")
            cache = registry / "cache" / b.OWN / "0.3.3.zip"
            cache.parent.mkdir(parents=True)
            cache.write_bytes(payload)
            with patch.dict(bench_support.LOCK, {b.OWN: ("0.3.3", entry["checksum"])}):
                packages = b.archives(b.Path(tmp), True, include_own=True, include_peer=False)
                self.assertEqual(packages, {b.OWN: payload})
                with self.assertRaises(ValueError):
                    b.archives(b.Path(tmp), True, include_peer=False)


    def test_same_lifetime_release_comparison(self):
        with contextlib.redirect_stdout(io.StringIO()):
            table = b.replay(b.ROOT / "docs/iregexp-changes.json.gz")
        self.assertEqual(len(table), 36)
        for (target, name), value in table.items():
            fallback = name.startswith("fallback-")
            self.assertEqual(value["old/new"]["winner"], "-" if fallback else "new")
            reuse = not fallback or (target == "wasm-gc" and name == "fallback-full")
            self.assertEqual(value["old-reuse/new-reuse"]["winner"], "new-reuse" if reuse else "-")

    def test_standalone_direct_comparisons_and_second_observation(self):
        from compare_iregexp import reference
        correct = reference()
        docs = b.ROOT / "docs"
        old = b.validated(docs / "iregexp-extra.json.gz")[0]
        for name, fmt, flags in (("runs", 3, 3), ("services", 1, 6)):
            data, cells = b.validated(docs / ("iregexp-" + name + ".json.gz"))
            self.assertEqual(data["format"], fmt)
            self.assertEqual(data["targets"], list(b.TARGETS))
            self.assertEqual(data["library"], correct["library"])
            self.assertEqual(data["versions"], old["versions"])
            if name == "runs":
                self.assertEqual(data["fingerprint"], old["fingerprint"])
            self.assertEqual(len(cells), 16)
            self.assertEqual(sum(cell["flag"] for cell in cells.values()), flags)
            self.assertEqual(sum(c["direct/reuse"]["winner"] == "reuse" for c in cells.values()), 15)
            for (target, case), cell in cells.items():
                self.assertEqual(cell["peer/direct"]["winner"], "direct")
                self.assertEqual([w for _, w in cell["peer/direct"]["ratio"]], [10, 10])
                for phase in range(2):
                    rows = [r[-1] for r in data["groups"] if r[:3] == [target, case, phase]]
                    # Each twin uses the same binary as direct. It is not a new independent trial.
                    ratio, wins = b.compare(rows, "peer", "twin")
                    self.assertGreaterEqual(ratio, 1.05)
                    self.assertEqual(wins, 10)

    def test_run_controls_include_the_regression(self):
        from compare_iregexp import reference
        docs = b.ROOT / "docs"
        old = b.validated(docs / "iregexp-extra.json.gz")[0]
        data, cells = b.validated(docs / "iregexp-controls.json.gz")
        self.assertEqual(data["format"], 4)
        self.assertEqual(data["versions"], {"old": old["library"], "new": reference()["library"]})
        self.assertEqual(len(cells), 36)
        for (target, name), cell in cells.items():
            general = name in ("late", "split", "wrong-class")
            self.assertEqual(cell["old/new"]["winner"], "-" if general else "new")
            winner = "-" if general else "new-reuse"
            if (target, name) == ("wasm-gc", "split"):
                winner = "old-reuse"
            self.assertEqual(cell["old-reuse/new-reuse"]["winner"], winner)

    def test_run_allocation_records_identify_the_timed_objects(self):
        docs = b.ROOT / "docs"
        raw = (docs / "iregexp-run-allocations.json").read_bytes()
        self.assertEqual(b.hashlib.sha256(raw.replace(b"\r\n", b"\n")).hexdigest(),
                         "d875eec249ff102e48ad64d78d8172ca36dac7ca1fa237557ad24c14b9bc1cb1")
        probes = b.read_json(raw)
        self.assertEqual(set(probes), {"runs", "services", "controls-new", "controls-old"})
        for name, record in probes.items():
            task, _, side = name.partition("-")
            side = side or "own"
            path = docs / ("iregexp-" + task + ".json.gz")
            data, _ = b.validated(path)
            library = data["library"] if side == "own" else data["versions"][side]
            self.assertEqual(record["side"], side)
            self.assertEqual(record["timings_sha256"], b.ARCHIVES[path.name])
            self.assertEqual(record["object"], data["native_objects"][side])
            self.assertEqual(record["library"], library)
            self.assertEqual(set(record["counts"]), {
                case + "-" + mode for case, *_ in b.workloads(data["format"]) for mode in ("direct", "reuse")
            })
            for rows in record["counts"].values():
                self.assertEqual(rows, [rows[0]] * 3)
                reps, calls, size = rows[0]
                self.assertTrue(all(type(x) is int for x in rows[0]))
                self.assertEqual(reps, b.REPS)
                self.assertLessEqual(0, calls)
                self.assertLessEqual(calls, size)

    def test_repeat_reuses_the_three_fallback_cases(self):
        raw = (b.ROOT / "docs/iregexp-reuse-repeat.json").read_bytes()
        self.assertEqual(b.hashlib.sha256(raw.replace(b"\r\n", b"\n")).hexdigest(),
                         "f438b8773b50eae6cf1a94788a8978033c4473d51717dd37c903dca3e1c77202")
        data = b.read_json(raw)
        controls = b.validated(b.ROOT / "docs/iregexp-controls.json.gz")[0]
        self.assertEqual(data["original"], b.ARCHIVES["iregexp-controls.json.gz"])
        self.assertEqual(data["source"], controls["versions"])
        self.assertEqual(data["cpu"], controls["cpu"])
        self.assertEqual(len(data["rows"]), 60)
        aliases = {"old": "old", "new": "new", "old-reuse": "old2", "new-reuse": "new2"}
        for phase in range(2):
            for case, _, _, _, flags in b.controls()[-3:]:
                rows = [r for r in data["rows"] if r[:2] == [phase, case]]
                self.assertEqual([row[2] for row in rows], list(range(10)))
                for _, _, group, values in rows:
                    self.assertEqual(list(values), [aliases[k] for k in b.positions(phase, group, True)])
                    for row in values.values():
                        self.assertEqual(row[:2], [b.REPS, b.REPS * sum(flags)])
                if case == "split":
                    pairs = [r[-1] for r in rows]
                    for suffix, ratios in (("", (0.990, 1.006)), ("2", (0.811, 1.022))):
                        ratio, _ = b.compare(pairs, "old" + suffix, "new" + suffix)
                        self.assertEqual(round(ratio, 3), ratios[phase])
