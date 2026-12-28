"""Negative controls for the three-scenario CLI demo. Real runs are checked in CI."""
from contextlib import redirect_stdout
from io import StringIO
import unittest
from unittest.mock import Mock, patch

from check_examples import ROOT, cases, demo, main, q


class DemoGuards(unittest.TestCase):
    def setUp(self):
        self.suite = Mock(repo=ROOT, target="js", moon="moon")
        locations, payments, endpoints = cases(ROOT)[1:]
        self.nodes, self.rows, self.tls = locations[-1], payments[-1], endpoints[-1]

        self.hits = [self.rows[0]["result"][0], self.rows[2]["result"][0], self.rows[2]["result"][1]]
        self.stream = self.lines(self.hits)

    @staticmethod
    def lines(values):
        return "".join(q(value) + "\n" for value in values)

    def before_matches(self):
        return [(0, q(self.nodes), ""), (0, self.lines(self.rows), "")]

    def through_endpoints(self):
        return self.before_matches() + [(0, self.stream, ""), (0, q(self.tls), "")]

    def reject(self, runs, message):
        self.suite.invoke.side_effect = runs
        output = StringIO()
        with redirect_stdout(output), self.assertRaisesRegex(RuntimeError, message):
            demo(self.suite)
        self.assertNotIn("3/3", output.getvalue())

    def test_bad_exit_or_unexpected_diagnostic(self):
        self.reject([(3, q(self.nodes), "")], "exit 3")
        self.reject([(0, q(self.nodes), "warning")], "warning")

    def test_wrong_path_even_with_equal_names(self):
        self.reject([(0, q(self.nodes[::-1]), "")], "locations")

    def test_missing_empty_row(self):
        self.reject([(0, q(self.nodes), ""), (0, "".join(q(r) + "\n" for r in self.rows if r["result"]), "")],
                    "payments")

    def test_matches_reject_omissions_reordering_duplicates_and_envelopes(self):
        for output in (self.hits[:-1], self.hits[::-1], self.hits * 2, self.rows, [self.hits]):
            with self.subTest(output=output):
                self.reject(self.before_matches() + [(0, self.lines(output), "")], "unexpected matches")

    def test_matches_check_final_lf_exit_status_and_channel(self):
        self.reject(self.before_matches() + [(0, self.stream[:-1], "")], "truncated")
        self.reject(self.before_matches() + [(3, self.stream, "")], "matches: exit 3")
        self.reject(self.before_matches() + [(0, self.stream, "warning")], "warning")

    def test_number_in_place_of_boolean(self):
        self.tls[0]["value"]["tls"] = 0
        self.reject(self.through_endpoints(), "endpoints")

    @patch("check_examples.subprocess.run")
    def test_regex_error_is_not_success(self, run):
        run.return_value = Mock(returncode=0, stdout="Invalid service pattern\n", stderr="")
        self.reject(self.through_endpoints(), "I-Regexp")

    @patch("check_examples.subprocess.run")
    def test_regex_stderr_is_not_success(self, run):
        run.return_value = Mock(returncode=0, stdout=(
            "pay-api  full_match=true  search=true\n"
            "pay-支付  full_match=true  search=true\n"
            "repay-api  full_match=false  search=true\n"
            "pay-42  full_match=false  search=false\n"), stderr="unexpected warning")
        self.reject(self.through_endpoints(), "warning")

    def test_duplicate_result_fields(self):
        rows = "".join(q(row) + "\n" for row in self.rows)
        bad_rows = rows.replace('"line":1', '"line":12,"line":1', 1)
        bad_tls = q(self.tls).replace('"tls":false', '"tls":true,"tls":false', 1)
        bad_hit = self.stream.replace('"code":', '"code":"s","code":', 1)
        with patch("check_examples.subprocess.run") as run:
            for logs, hits, tls in [(bad_rows, self.stream, q(self.tls)),
                                    (rows, bad_hit, q(self.tls)), (rows, self.stream, bad_tls)]:
                self.suite.invoke.side_effect = [(0, q(self.nodes), ""), (0, logs, ""), (0, hits, ""), (0, tls, "")]
                with redirect_stdout(StringIO()), self.assertRaisesRegex(ValueError, "duplicate JSON member"):
                    demo(self.suite)
                run.assert_not_called()

    @patch("sys.argv", ["check_examples.py", "--demo"])
    @patch("check_examples.demo")
    def test_default_demo_is_js(self, show):
        main()
        show.assert_called_once()
        self.assertEqual(show.call_args.args[0].target, "js")

    @patch("sys.argv", ["check_examples.py"])
    @patch("check_examples.exercise")
    def test_incomplete_smoke_is_rejected(self, run):
        def missing(suite):
            suite.passed = 6 if suite.target == "wasm-gc" else 17
        run.side_effect = missing
        with self.assertRaisesRegex(RuntimeError, "wasm-gc: expected 7"):
            main()
