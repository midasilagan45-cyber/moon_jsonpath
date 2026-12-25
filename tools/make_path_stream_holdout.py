#!/usr/bin/env python3
"""Independent path/value checks for the private trail across resumed stages.

This uses the previous standalone Python ordered-list oracle, not the
candidate's path cursor, with a distinct seed and deeper/direct/branching
workloads. Expected segments, values and normalized strings are fixed before
the same generated tests are run on either implementation.
"""
from pathlib import Path
import random
import make_first_match_holdout as oracle

RNG = random.Random(2026122508)
oracle.RNG = RNG
KEYS = ["a", "b", "hit", "group", "🙂", "a'b", "line\nbreak", "\\", "\x00", "00", ""]
oracle.KEYS = KEYS


def nested_path(depth):
    """Construct one path amongst heterogeneous sibling branches."""
    value = RNG.choice(oracle.SCALARS)
    path = ()
    for i in range(depth):
        if RNG.random() < .5:
            sibs = [oracle.tree(2) for _ in range(RNG.randint(0, 3))]
            at = RNG.randrange(len(sibs) + 1)
            sibs.insert(at, value)
            value = sibs
            path = (at,) + path
        else:
            keys = RNG.sample(KEYS, RNG.randint(1, 4))
            actual = RNG.choice(keys)
            value = {k: value if k == actual else oracle.tree(1) for k in keys}
            path = (actual,) + path
    return value, path


def direct_segment(node, token):
    """Select the target, often in mixed unions or negative slices."""
    if isinstance(token, int):
        mode = RNG.randrange(5)
        if mode == 0:
            selector = ("wild",)
        elif mode == 1:
            selector = ("index", token - len(node))
        elif mode == 2:
            selector = ("slice", None, None, -1)
        elif mode == 3:
            selector = ("slice", token, token+1, 1)
        else:
            selector = ("index", token)
    else:
        selector = ("wild",) if RNG.random() < .25 else ("name", token)
    sels = [selector]
    if RNG.random() < .15:
        sels.insert(0, ("name", "__missing__"))
    if RNG.random() < .12:
        sels.append(selector)
    return sels


def directed_case():
    doc, target = nested_path(RNG.randint(5, 22))
    node = doc
    segments = []
    i = 0
    while i < len(target):
        hop = 1 if RNG.random() < .7 else RNG.randint(1, min(4, len(target)-i))
        for part in target[i:i+hop-1]:
            node = node[part]
        token = target[i+hop-1]
        segments.append((hop > 1 or RNG.random() < .12, direct_segment(node, token)))
        node = node[token]
        i += hop
    return doc, segments


def patterned_case():
    width = RNG.randint(1, 4)
    def leaf(i):
        return {"hit": i, "group": [{"hit": None}, {"hit": -i}]}
    doc = {"group": [{"children": [leaf(i), {}, {"hit": 100+i}]} for i in range(width)],
           "tail": {"group": [{"children": [leaf(-i), {"hit": i}]} for i in range(width)]}}
    first = [(True, [("name", "group")]), (False, [("slice", None, None, -1), ("index", 0)])]
    middle = [
        (False, [("name", "children"), ("name", "children")]),
        (False, [("index", -1), ("index", 0)]),
    ] if RNG.random() < .5 else [
        (True, [("name", "children"), ("name", "group")]),
        (False, [("wild",)]),
    ]
    last = [(True, [("name", "hit"), ("name", "hit")])] if RNG.random() < .5 else [
        (True, [("name", "group"), ("name", "hit")]),
        (False, [("slice", None, None, -1), ("wild",)]),
        (True, [("name", "hit")]),
    ]
    return doc, first + middle + last


def cases():
    out = []
    while len(out) < 100:
        doc = oracle.tree(5)
        segments = [(RNG.random() < .38, [oracle.random_sel() for _ in range(RNG.randint(1, 3))])
                    for _ in range(RNG.randint(2, 7))]
        try:
            got = oracle.evaluate(doc, segments, limit=180)
        except ValueError:
            continue
        out.append((doc, segments, got))
    while len(out) < 220:
        doc, segments = directed_case()
        try:
            got = oracle.evaluate(doc, segments, limit=160)
        except ValueError:
            continue
        if len(segments) < 2 or not got:
            continue
        out.append((doc, segments, got))
    while len(out) < 280:
        doc, segments = patterned_case()
        try:
            got = oracle.evaluate(doc, segments, limit=180)
        except ValueError:
            continue
        if not got:
            continue
        out.append((doc, segments, got))
    return out


def generate():
    q, jdoc = oracle.q, oracle.jdoc
    groups = cases()
    lines = []
    matches = 0
    for i, (doc, segments, got) in enumerate(groups):
        paths = [oracle.normalized(p) for _, p in got]
        values = [v for v, _ in got]
        steps = [list(p) for _, p in got]
        matches += len(got)
        lines += [
            "///|", f'test "independent private path trail {i:03}" {{',
            f"  let doc = @json.parse({jdoc(doc)})",
            f"  let query = @jsonpath.parse({q(oracle.query_text(segments))})",
            f"  let expected_values = @json.parse({jdoc(values)})",
            f"  let expected_steps = @json.parse({jdoc(steps)})",
            f"  let expected_paths : Array[String] = {q(paths)}",
            "  let nodes = query.eval(doc)",
            "  assert_eq(nodes.map(fn(n) { n.path.to_string() }), expected_paths)",
            "  assert_eq(query.eval_paths(doc), expected_paths)",
            "  assert_eq(Json::array(nodes.map(fn(n) { n.value })), expected_values)",
            "  let actual_steps = nodes.map(fn(n) {",
            "    Json::array(n.path.segments.map(fn(step) {",
            "      match step {",
            "        @jsonpath.PathSegment::Name(s) => Json::string(s)",
            "        @jsonpath.PathSegment::Index(i) => Json::number(i.to_double())",
            "      }",
            "    }))",
            "  })",
            "  assert_eq(Json::array(actual_steps), expected_steps)",
            "}", ""
        ]
    Path("generated_path_stream_holdout_test.mbt").write_text("\n".join(lines))
    print(f"groups={len(groups)} assertions={len(groups)*4} matched_nodes={matches} seed=2026122508")


if __name__ == "__main__":
    generate()
