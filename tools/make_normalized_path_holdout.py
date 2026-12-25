#!/usr/bin/env python3
"""Independent RFC 9535 §2.7 oracle for canonical paths and real re-selection."""
import json
import random
from pathlib import Path


def quote(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def member(name):
    # This reference iterates Python Unicode code points. It neither uses
    # MoonBit code units nor shares implementation tables with the library.
    special = {"\b": r"\b", "\f": r"\f", "\n": r"\n", "\r": r"\r",
               "\t": r"\t", "'": r"\'", "\\": r"\\"}
    def char(c):
        if c in special:
            return special[c]
        return rf"\u{ord(c):04x}" if ord(c) < 0x20 else c
    return "['" + "".join(map(char, name)) + "']"


def path(parts):
    return "$" + "".join(member(p) if isinstance(p, str) else f"[{p}]" for p in parts)


def corpus():
    rng = random.Random(95350207)
    yield from ([], [0], [""], ["'", "\\", "/", 0, chr(31), 7])
    for i in range(32):
        yield [chr(i), 0, chr(31 - i)]
    pool = list("az09_'\\/\x00\x07\b\t\n\f\r\x1f.[]\"")
    pool += list(map(chr, [0x7f, 0x80, 0x301, 0xd7ff, 0xe000, 0xffff,
                           0x10000, 0x1f642, 0x10ffff]))
    for n in (0, 1, 2, 3, 4, 7, 8, 15, 16, 31, 32, 63, 64, 127):
        for special in ("'", "\\", "\x00", "\x1e", "🙂", "한", "\n", "\x0b"):
            yield ["x" * n + special + "🙂" * 3, 0]
    for _ in range(80):
        yield ["".join(rng.choices(pool, k=rng.randrange(1, 30))), rng.randrange(3),
               "".join(rng.choices(pool, k=rng.randrange(30)))]


def main():
    lines = []
    cases = list(corpus())
    for i, parts in enumerate(cases):
        leaf = {"ok": i}
        value = leaf
        constructor = "let p = @jsonpath.NormalizedPath::root()"
        for part in parts:
            constructor += (".push_name(" + quote(part) + ")" if isinstance(part, str)
                            else f".push_index({part})")
        for part in reversed(parts):
            value = ({part: value} if isinstance(part, str) else [None] * part + [value])
        lines.extend([
            "///|", f'test "independent normalized path and round-trip {i:03d}" {{',
            "  " + constructor,
            "  let doc = @json.parse(" + quote(json.dumps(value, ensure_ascii=True, separators=(",", ":"))) + ")",
            "  let expected = " + quote(path(parts)),
            "  assert_eq(p.to_string(), expected)",
            "  assert_eq(@jsonpath.query_paths(expected, doc), [expected])",
            "  assert_eq(@jsonpath.query_values(expected, doc), [@json.parse(" + quote(json.dumps(leaf)) + ")])",
            "}", "",
        ])
    destination = Path(__file__).resolve().parents[1] / "generated_normalized_path_holdout_test.mbt"
    destination.write_text("\n".join(lines), encoding="utf-8")
    print(f"{len(cases)} independent canonical paths -> {destination.name}")


if __name__ == "__main__":
    main()
