"""Independent error controls for the CI regular-test log fence."""
import tempfile
from pathlib import Path
import subprocess
import sys
import unittest

from check_ci_test_log import validated_summary
from verify_acceptance import REGULAR_MIN, TARGETS


def summary(total, passed, failed):
    return f"Total tests: {total}, passed: {passed}, failed: {failed}."


class CiTestLogTests(unittest.TestCase):
    def test_regular_floor_and_legitimate_additions(self):
        for n in (REGULAR_MIN, REGULAR_MIN + 12):
            with self.subTest(n=n):
                self.assertEqual(validated_summary(f"compiler output\n{summary(n, n, 0)}\n"), (n, n, 0))

    def test_reduced_or_empty_suite_is_not_a_pass(self):
        for n in (0, REGULAR_MIN - 1, REGULAR_MIN - 4):
            with self.subTest(n=n):
                self.assertIsNone(validated_summary(summary(n, n, 0)))

    def test_absent_or_duplicate_summary(self):
        good = summary(REGULAR_MIN, REGULAR_MIN, 0)
        for text in ("Warning: no test entry found.", "Total tests: ...",
                     good + "\n" + good, good + "\n" + summary(0, 0, 0)):
            with self.subTest(text=text):
                self.assertIsNone(validated_summary(text))

    def test_failed_and_inconsistent_totals(self):
        for passed, failed in ((REGULAR_MIN - 1, 1), (REGULAR_MIN - 1, 0),
                               (REGULAR_MIN + 1, 0), (REGULAR_MIN, 1)):
            with self.subTest(passed=passed, failed=failed):
                self.assertIsNone(validated_summary(summary(REGULAR_MIN, passed, failed)))

    def test_cli_valid_targets_and_actual_nonzero_exit_on_bad_log(self):
        script = Path(__file__).with_name("check_ci_test_log.py")
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "test.log"
            path.write_text(summary(REGULAR_MIN, REGULAR_MIN, 0), encoding="utf-8")
            for target in TARGETS:
                with self.subTest(target=target):
                    run = subprocess.run([sys.executable, str(script), "--target", target, str(path)],
                                         capture_output=True, text=True, check=False)
                    self.assertEqual(run.returncode, 0, run.stderr)
                    self.assertIn(f"CI {target}: {REGULAR_MIN}/{REGULAR_MIN} passed", run.stdout)
            path.write_text(summary(REGULAR_MIN - 4, REGULAR_MIN - 4, 0), encoding="utf-8")
            bad = subprocess.run([sys.executable, str(script), "--target", "js", str(path)],
                                 capture_output=True, text=True, check=False)
            self.assertNotEqual(bad.returncode, 0)
            self.assertIn("expected exactly one summary", bad.stderr)
            missing = subprocess.run([sys.executable, str(script), "--target", "native", str(path.with_name("missing"))],
                                     capture_output=True, text=True, check=False)
            self.assertNotEqual(missing.returncode, 0)
            self.assertIn("cannot read test summary", missing.stderr)


if __name__ == "__main__":
    unittest.main()
