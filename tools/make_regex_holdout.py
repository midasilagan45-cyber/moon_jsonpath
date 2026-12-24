#!/usr/bin/env python3
"""Generate independent deterministic I-Regexp holdout cases.

Matching oracle uses Python re only on a common regular-expression subset;
generation maps I-Regexp dot to [^\r\n] explicitly. A separate grammar
oracle recognizes a six-token character-class alphabet plus range order.
No implementation data or third-party case corpus is reused.
"""
from itertools import product
from pathlib import Path
import argparse
import functools
import json
import random
import re

rng = random.Random(95350485)


def esc(s):
    return json.dumps(s, ensure_ascii=False)


ATOMS = [("a", "a"), ("b", "b"), ("c", "c"), ("🙂", "🙂"), ("ा", "ा"),
         ("\\-", "\\-"), ("\\n", "\\n"), ("\\r", "\\r"), ("\\|", "\\|"),
         ("\\t", "\\t"), (".", r"[^\r\n]"), ("[ab]", "[ab]"),
         ("[a-c]", "[a-c]"), ("[^b]", "[^b]"), ("[-a]", "[-a]"),
         ("[a-]", "[a-]"), ("[a\\-c]", "[a\\-c]")]
QUANTIFIERS = ["", "", "?", "*", "+", "{0}", "{1,2}", "{2,3}", "{1,}"]


def piece(depth):
    if depth and rng.random() < 0.4:
        a, b = alternation(depth - 1)
        a, b = "(" + a + ")", "(" + b + ")"
    else:
        a, b = rng.choice(ATOMS)
    q = rng.choice(QUANTIFIERS)
    return a + q, b + q


def sequence(depth):
    pairs = [piece(depth) for _ in range(rng.randint(0, 3))]
    return "".join(a for a, _ in pairs), "".join(b for _, b in pairs)


def alternation(depth):
    pairs = [sequence(depth) for _ in range(1 if rng.random() < .65 else 2)]
    return "|".join(a for a, _ in pairs), "|".join(b for _, b in pairs)


def matching_tests():
    words = ["", "a", "b", "ab", "aab", "🙂", "ा", "\n", "\r", "-", "a-b", "a\rb"]
    letters = ["a", "b", "c", "🙂", "ा", "-", "|", "\n", "\r", "\t", "x"]
    for _ in range(16):
        words.append("".join(rng.choice(letters) for _ in range(rng.randint(0, 6))))
    patterns = set()
    cases = []
    while len(cases) < 120:
        pattern, oracle = alternation(3)
        if pattern in patterns:
            continue
        patterns.add(pattern)
        r = re.compile(oracle)
        cases.append((pattern, [
            (s, bool(r.fullmatch(s)), bool(r.search(s))) for s in words
        ]))
    body = []
    for idx, (pattern, checks) in enumerate(cases):
        body.extend(["///|", f'test "holdout matching {idx:03d}" {{',
                     f"  let re = @iregexp.compile({esc(pattern)})"])
        for s, full, search in checks:
            body.append(f"  assert_eq(re.full_match({esc(s)}), {str(full).lower()})")
            body.append(f"  assert_eq(re.search({esc(s)}), {str(search).lower()})")
        body.extend(["}", ""])
    return body, len(cases) * len(words) * 2


TOKENS = ["a", "b", "^", "-", r"\-", r"\p{L}"]
SCALARS = {"a": "a", "b": "b", "^": "^", r"\-": "-"}


def valid_body(tokens):
    @functools.lru_cache(None)
    def cce1(i):
        if i >= len(tokens):
            return ()
        token = tokens[i]
        if token == r"\p{L}":
            return (i + 1,)
        if token not in SCALARS:
            return ()
        ends = [i + 1]
        if i + 2 < len(tokens) and tokens[i + 1] == "-" and tokens[i + 2] in SCALARS:
            if ord(SCALARS[token]) <= ord(SCALARS[tokens[i + 2]]):
                ends.append(i + 3)
        return tuple(ends)

    @functools.lru_cache(None)
    def suffix(i):
        if i == len(tokens) or (i == len(tokens) - 1 and tokens[i] == "-"):
            return True
        return any(suffix(j) for j in cce1(i))

    if not tokens:
        return False
    first = (1,) if tokens[0] == "-" else cce1(0)
    return any(suffix(i) for i in first)


def grammar_tests():
    cases = []
    for k in range(1, 5):
        for tokens in product(TOKENS, repeat=k):
            # Leading ^ is the negation marker; the special [^] is invalid.
            expected = valid_body(tokens[1:] if tokens[0] == "^" else tokens)
            pattern = "[" + "".join(tokens) + "]"
            cases.append((pattern, expected))
    body = ["///|", "fn holdout_parses(pattern : String) -> Bool {",
            "  try { ignore(@iregexp.parse(pattern)); true } catch { _ => false }", "}", ""]
    for i in range(0, len(cases), 48):
        body.extend(["///|", f'test "holdout grammar {i//48:03d}" {{'])
        for pattern, expected in cases[i:i+48]:
            body.append(f"  assert_eq(holdout_parses({esc(pattern)}), {str(expected).lower()}, msg={esc(pattern)})")
        body.extend(["}", ""])
    return body, len(cases)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("out", type=Path, nargs="?", default=Path("iregexp/generated_holdout_test.mbt"))
    args = parser.parse_args()
    matches, match_count = matching_tests()
    grammar, grammar_count = grammar_tests()
    args.out.write_text("\n".join(matches + grammar), encoding="utf-8")
    print(f"matching assertions={match_count}; grammar assertions={grammar_count}")
