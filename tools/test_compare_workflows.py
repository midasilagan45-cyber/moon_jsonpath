"""Regression and negative controls for the published workflow comparison."""
import json
import unittest
from unittest.mock import patch

from compare_workflows import ARMS, RULES, documents, expected, functions, metric, verify_rows


class Workflows(unittest.TestCase):
    def test_payment_example(self):
        docs = documents()
        self.assertEqual(len(docs), 21)
        self.assertEqual([sum(len(expected(d, rule)) for d in docs) for rule in RULES], [13, 20])
        self.assertEqual([len(expected(d, "match")) for d in docs[:3]], [1, 0, 2])
        self.assertEqual([len(expected(d, "search")) for d in docs[:3]], [1, 1, 2])
        self.assertEqual(expected(docs[1], "search")[0]["service"], "repay-api")

    def test_independent_expectations(self):
        names = ["pay-支付", "pay-api\n", "repay-api", "pay-\r", "pay-", None, 1, "pay-\u2028"]
        doc = {"spans": [{"service": x, "level": "ERROR"} for x in names]}
        for rule, indices in [("match", [0, 4, 7]), ("search", [0, 1, 2, 3, 4, 7])]:
            self.assertEqual(expected(doc, rule), [doc["spans"][i] for i in indices])

    def test_scope_and_changes(self):
        funcs = dict(functions())
        self.assertEqual(set(funcs), {f"{arm}_{i}" for arm in ARMS for i in range(2)})
        for arm in ARMS:
            before, after = [funcs[f"{arm}_{i}"].replace(f"{arm}_{i}", "pick").splitlines() for i in range(2)]
            m = metric(before, after)
            self.assertEqual(m["lines"], [8, 7] if arm == "std" else [4, 4])
            self.assertEqual(m["removed"], 2 if arm == "std" else 1)
            self.assertEqual(m["added"], 1)
        with patch("compare_workflows.GUIDE") as guide:
            guide.read_text.return_value = "empty"
            with self.assertRaisesRegex(RuntimeError, "三个函数"):
                list(functions())

    def test_output_cannot_skip_a_rule_or_arm(self):
        oracle = [[[1, 1, 2], [0, 3]]]
        good = oracle[0] * len(ARMS)
        verify_rows(json.dumps(good).encode(), oracle)
        for bad in (good[1:], good + [[1]], good[::-1]):
            with self.assertRaises(RuntimeError):
                verify_rows(json.dumps(bad).encode(), oracle)
        for i in range(len(ARMS) * len(RULES)):
            for wrong in ([1, 2], [1, 2, 1], [True, 1, 2], [False, 3]):
                bad = good.copy()
                bad[i] = wrong
                with self.subTest(i=i, wrong=wrong), self.assertRaises(RuntimeError):
                    verify_rows(json.dumps(bad).encode(), oracle)
        with self.assertRaisesRegex(RuntimeError, "行数"):
            verify_rows(b"", oracle)
