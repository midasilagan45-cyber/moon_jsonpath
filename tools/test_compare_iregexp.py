"""Recompute the published set and distinguish failures from timing comparisons."""
from contextlib import redirect_stdout
from copy import deepcopy
from unittest.mock import patch
import io
import json
import os
import subprocess
import sys
import unittest

import compare_iregexp as c


class UnicodeResults(unittest.TestCase):
    def test_binaries_receive_inputs_but_no_expected_flags(self):
        rows = c.fixture() + c.additional_cases() + c.probes()
        raw = c.encode(rows).split("#|", 1)[1].splitlines()[0]
        self.assertEqual(json.loads(raw), [[p, f, ts] for _, p, f, ts, _ in rows])
        reverse = deepcopy(rows)
        reverse[0][-1][0] = not reverse[0][-1][0]
        self.assertEqual(c.encode(reverse), c.encode(rows))
        self.assertNotEqual(c.inputs(rows), c.inputs(reverse))

    def test_reference_release_git_and_reuse(self):
        data = c.reference()
        with redirect_stdout(io.StringIO()):
            c.assess(data, details=True)
        base = c.fixture() + c.additional_cases()
        want = c.expected(base)
        self.assertEqual(sum(map(len, want)), 180)
        for target, results in data["results"].items():
            self.assertEqual(len(results["peer"]), len(base) + len(c.probes()))
            for arm in ("release", "release-reuse", "git", "git-reuse"):
                self.assertEqual(results[arm], c.expected(base + c.probes()), (target, arm))
            diffs = {row[0]: len(row[-1]) - hits for row, hits in
                     zip(base, c.counts(results["peer"][:len(base)], want), strict=True) if hits != len(row[-1])}
            self.assertEqual(diffs, {"dot-full": 11}, target)

    def test_extended_preserves_original_cases_and_marks_returned_errors(self):
        data = c.reference(extended=True)
        with redirect_stdout(io.StringIO()):
            c.assess(data, extended=True)
        base, cases = c.study(True)
        expected = c.expected(cases)
        self.assertEqual(sum(map(len, expected[:len(base)])), 260)
        self.assertEqual(sum(map(len, expected[len(base):])), 172)
        self.assertEqual(expected[-5:], ["00111100", "00111000", "00100000", "00111100", expected[11]])
        original = c.reference()["results"]
        for target, results in data["results"].items():
            for key, flags in results.items():
                self.assertEqual(flags[:9], original[target][key][:9])
                self.assertEqual(flags[13:33], original[target][key][9:])
                if key != "peer":
                    self.assertEqual(flags, expected)
            peer = results["peer"]
            self.assertEqual(peer[11], "E" * 20)
            self.assertEqual(peer[-5], "E" * 8)
            self.assertEqual(peer[-4:], expected[-4:])
            self.assertEqual(sum(c.counts(peer[:13], expected[:13])), 229)
        raw = c.encode(cases, True).split("#|", 1)[1].splitlines()[0]
        self.assertEqual(json.loads(raw), [[p, f, ts] for _, p, f, ts, _ in cases])
        self.assertNotIn("try!", c.ERROR_ADAPTER)

    def test_errors_do_not_count_as_false_and_are_never_accepted_for_our_library(self):
        self.assertEqual(c.counts(["1E0"], ["100"]), [2])
        data = c.reference(extended=True)
        for arm, bit in [("git", "E"), ("release", "E"), ("peer", "2")]:
            bad = deepcopy(data)
            bad["results"]["js"][arm][0] = bit * 20
            with redirect_stdout(io.StringIO()), self.assertRaises(ValueError):
                c.assess(bad, extended=True)
        for field in ("error_adapter_sha256", "peer_program_sha256"):
            bad = deepcopy(data)
            bad[field] = "0" * 64
            with self.assertRaisesRegex(ValueError, field):
                c.assess(bad, extended=True)
        with self.assertRaisesRegex(ValueError, "format"):
            c.assess(c.reference(), extended=True)

    def test_source_guard(self):
        with patch.object(c, "library_id", return_value="other") as identify:
            with self.assertRaisesRegex(ValueError, "Different standalone"):
                c.reference("HEAD")
            identify.assert_called_once_with("HEAD")

    def test_replay_windows_pipe_and_utf8(self):
        for charset in ("gbk", "utf-8"):
            for script, args, marker in [
                ("compare_iregexp.py", ["--replay", "--details"],
                 r"\U0001f310" if charset == "gbk" else "🌐"),
                ("compare_iregexp.py", ["--replay", "--extended", "--details"], "returned errors: 20"),
                ("bench_iregexp.py", ["--replay", "docs/iregexp-extra.json.gz"], "us/batch"),
            ]:
                run = subprocess.run([sys.executable, "-B", "tools/" + script, *args], cwd=c.ROOT,
                                     env={**os.environ, "PYTHONIOENCODING": charset + ":strict"},
                                     capture_output=True, timeout=45, check=True)
                self.assertIn(marker, run.stdout.decode(charset))

    def test_probes_keep_literal_and_input_separate(self):
        cases = c.probes()
        data = dict(zip((row[0] for row in cases), c.expected(cases), strict=True))
        self.assertEqual(sum(map(len, data.values())), 120)
        for char in "a吉𠮷🌐𐐀":
            name = f"U+{ord(char):04X}"
            self.assertEqual(data[name + "-literal"], "100000")
            self.assertEqual(data[name + "-contains"], "111001")
            self.assertEqual(data[name + "-suffix"], "010000")
            self.assertEqual(data[name + "-one"], "100010")

    def test_reject_incomplete_or_malformed_observations(self):
        for bad in ("0" * 19, "2" + "0" * 19, True, [1] * 20):
            record = c.reference()
            record["results"]["js"]["peer"][0] = bad
            with redirect_stdout(io.StringIO()), self.assertRaises(ValueError):
                c.assess(record)
        for key in ("program_sha256", "registry", "cases_sha256", "order"):
            record = c.reference()
            record[key] = {}
            with self.assertRaises(ValueError):
                c.assess(record)
        record = c.reference()
        record["results"]["js"].pop("release-reuse")
        with redirect_stdout(io.StringIO()), self.assertRaises(ValueError):
            c.assess(record)
        record = c.reference()
        record["results"]["native"]["git"] = record["results"]["native"]["peer"]
        with redirect_stdout(io.StringIO()), self.assertRaises(ValueError):
            c.assess(record)


if __name__ == "__main__":
    unittest.main()
