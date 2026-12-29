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
