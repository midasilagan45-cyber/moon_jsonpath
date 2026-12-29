"""The optional network demo must fail closed on bad inputs and incorrect results."""
from io import BytesIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import demo_openapi as demo


class DemoTest(unittest.TestCase):
    def setUp(self):
        # The reference uses the HTTP method and path, even with unrelated names.
        self.document = {"paths": {
            "/x/scale": {"patch": {"operationId": "first"}, "get": {"operationId": "patchFakeScale"}},
            "/y/scale": {"patch": {"operationId": "second"}, "parameters": []},
            "/z": {"patch": {"operationId": "patchAnotherScale"}},
        }}
        self.first = {"path": "$['paths']['/x/scale']['patch']['operationId']", "value": "first"}
        self.second = {"path": "$['paths']['/y/scale']['patch']['operationId']", "value": "second"}
        self.expected = {n["path"]: n["value"] for n in (self.first, self.second)}
        self.suite = Mock(target="js")

    def outputs(self, *rows):
        self.suite.invoke.side_effect = [(0, json.dumps(row), "") for row in rows]

    def test_reference(self):
        self.assertEqual(demo.reference(self.document), (3, 4, self.expected))

    def test_pinned_bytes_only(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "swagger.json"
            path.write_bytes(b'{"paths":{}}')
            with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                demo.read_spec(path)
            with patch.object(demo, "urlopen", return_value=BytesIO(path.read_bytes())) as fetch:
                with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                    demo.read_spec(None)
                fetch.assert_called_once_with(demo.URL, timeout=45)

    def test_order_and_exact_reselection(self):
        self.outputs([self.second, self.first], [self.second], [self.first])
        self.assertEqual(demo.verify(self.suite, "fixture", self.expected), [self.first, self.second])
        queries = [args.args[0][1] for args in self.suite.invoke.call_args_list]
        self.assertEqual(queries, [demo.QUERY, self.second["path"], self.first["path"]])

    def test_missing_extra_duplicate_or_wrong_value(self):
        for rows in ([self.first], [self.first, self.second, self.first], [self.first, self.first],
                     [self.first, dict(self.second, value="first")],
                     [self.first, dict(self.second, path="$['other']")]):
            with self.subTest(rows=rows):
                self.outputs(rows)
                with self.assertRaisesRegex(RuntimeError, "disagree"):
                    demo.verify(self.suite, "fixture", self.expected)

    def test_replay_cannot_return_different_path(self):
        self.outputs([self.first, self.second], [dict(self.first, path="$")])
        with self.assertRaisesRegex(RuntimeError, "failed to reselect"):
            demo.verify(self.suite, "fixture", self.expected)

    def test_invalid_output_or_error(self):
        self.outputs([{"path": "$", "value": None}])
        with self.assertRaisesRegex(RuntimeError, "located string"):
            demo.nodes(self.suite, "fixture", demo.QUERY)
        self.suite.invoke.side_effect = [(1, "[]", "unreadable")]
        with self.assertRaisesRegex(RuntimeError, "unreadable"):
            demo.nodes(self.suite, "fixture", demo.QUERY)
