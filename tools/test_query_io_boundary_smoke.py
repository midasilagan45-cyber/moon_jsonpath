"""Negative controls for boundary audit coverage, including python -O."""
import dataclasses
import hashlib
import unittest
import copy
import subprocess
from pathlib import Path
from unittest.mock import patch

from query_io_boundary_smoke import fixtures, validate_cases, matrix_errors, TARGETS, SOURCES, run_case


class MatrixGate(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.cases = fixtures()
        cls.records = []
        for case in cls.cases:
            for target in TARGETS:
                for source in SOURCES:
                    detail = None
                    if case.code:
                        detail = {"kind": case.kind, "exit_code": case.code, "line": case.line}
                    cls.records.append({
                        "case": case.name, "target": target, "source": source,
                        "status": "pass", "input_sha256": hashlib.sha256(case.data).hexdigest(),
                        "exit": case.code, "actual": case.expected,
                        "diagnostic": detail, "errors": [],
                    })

    def test_complete(self):
        self.assertEqual(matrix_errors(self.cases, self.records), [])

    def test_deleted_fixture(self):
        with self.assertRaises(ValueError):
            validate_cases(self.cases[:-1])

    def test_changed_oracle(self):
        cases = list(self.cases)
        cases[0] = dataclasses.replace(cases[0], expected=["wrong"])
        with self.assertRaises(ValueError):
            validate_cases(cases)

    def test_missing_process(self):
        self.assertTrue(matrix_errors(self.cases, self.records[:-1]))

    def test_duplicate_replaces_missing(self):
        records = self.records[:-1] + [self.records[0]]
        self.assertTrue(matrix_errors(self.cases, records))

    def test_unknown_process(self):
        records = list(self.records)
        records[0] = dict(records[0], target="other")
        self.assertTrue(matrix_errors(self.cases, records))

    def test_wrong_output_marked_pass(self):
        records = list(self.records)
        records[0] = dict(records[0], actual=["wrong"])
        self.assertTrue(matrix_errors(self.cases, records))

    def test_boolean_line_not_integer(self):
        records = copy.deepcopy(self.records)
        row = next(r for r in records if isinstance(r["actual"], list)
                   and r["actual"] and isinstance(r["actual"][0], dict)
                   and r["actual"][0]["line"] == 1)
        row["actual"][0]["line"] = True
        self.assertTrue(matrix_errors(self.cases, records))

    def test_boolean_exit_not_integer(self):
        records = list(self.records)
        i = next(i for i, row in enumerate(records) if row["exit"] == 0)
        records[i] = dict(records[i], exit=False)
        self.assertTrue(matrix_errors(self.cases, records))

    def test_raw_output_boolean_line_and_duplicate_member_rejected(self):
        case = next(c for c in self.cases if c.jsonl and not c.code)
        for raw in (b'{"line":true,"result":["first"]}\n',
                    b'{"line":0,"line":1,"result":["first"]}\n'):
            # Supply the otherwise correct subsequent records and replace only
            # the first row's line field. The process return code is successful.
            import json
            tail = b''.join(json.dumps(item).encode() + b'\n' for item in case.expected[1:])
            with self.subTest(raw=raw), patch("query_io_boundary_smoke.subprocess.run",
                 return_value=subprocess.CompletedProcess(["fake"],0,raw+tail,b"")):
                result = run_case(case, "js", "stdin", Path("fake"), ["fake"], Path("."))
                self.assertEqual(result["status"], "fail")

    def test_wrong_error_marked_pass(self):
        records = list(self.records)
        i = next(i for i, row in enumerate(records) if row["diagnostic"] and row["diagnostic"]["line"])
        detail = dict(records[i]["diagnostic"], line=999)
        records[i] = dict(records[i], diagnostic=detail)
        self.assertTrue(matrix_errors(self.cases, records))


if __name__ == "__main__":
    unittest.main()
