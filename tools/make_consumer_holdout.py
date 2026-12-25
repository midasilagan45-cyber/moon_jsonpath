#!/usr/bin/env python3
"""Independent grammar oracle for RFC 9535 singular paths and function names.

All validity/offset decisions are calculated in Python from grammar parts and
Unicode scalar strings, not from MoonBit parser results. Fixed seed 2026122511.
"""
import json
import random
import re
from pathlib import Path

RNG = random.Random(2026122511)
NAMES = ["a", "中", "😀", "a😀z", "a'b", "back\\slash", "é", "é", "￿", "𐀀"]
BLANKS = ["", " ", "\t", "\r\n", " \t"]
ALPHABET = "abcdefghijklmnopqrstuvwxyz"
SUFFIX = ALPHABET + "0123456789_"


def q(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def selector(name):
    return q(name)  # JSON double quoted name, same escapes used by RFC 9535.


def raw_doc(value):
    return q(q(value))


def expected(query, pos, msg, kind="TypeError"):
    return (f"Some(@jsonpath.JsonPathError::{kind}({pos},{q(msg)}))")


def main():
    lines = [
        "///|",
        "fn consumer_holdout_error(text : String, registry : @jsonpath.FuncRegistry) -> @jsonpath.JsonPathError? {",
        "  try { ignore(@jsonpath.parse(text,registry=registry)); None } catch { e => Some(e) }",
        "}", "",
    ]
    for i in range(100):
        key = RNG.choice(NAMES)
        is_index = i % 3 == 0
        before, inside, after, between = (RNG.choice(BLANKS) for _ in range(4))
        if i % 4 == 0:
            inside = after = ""
        elif not inside and not after:
            after = " "
        arg = f'@{before}[{inside}{0 if is_index else selector(key)}{after}]'
        arg_suffix = ""
        child = [key] if is_index else {key:key}
        if i % 5 == 0:
            # Add a second valid bracket segment and permitted separator S.
            arg_suffix = between + "[0]"
            child = [[key]] if is_index else {key:[key]}
        arg += arg_suffix
        doc = [child]
        val_query = "$[?length(" + arg + ")==" + str(len(key)) + "]"
        nodes_query = "$[?count(" + arg + ")==1]"
        existence = "$[?" + arg + "]"
        wrapped = "$[?length(value(" + arg + "))==" + str(len(key)) + "]"
        lines += [
            "///|", f'test "independent singular argument grammar {i:03}" {{',
            f"  let doc = @json.parse({raw_doc(doc)})",
        ]
        if inside or after:
            lines.append("  let registry = @jsonpath.FuncRegistry::default()")
            # Offending token is after the first internal S, not a UTF16 index.
            pos = len("$[?length(" + "@" + before + "[" + inside)
            if not inside:
                pos += len(str(0) if is_index else selector(key)) + len(after)
            err = expected(val_query, pos, "function 'length' expects ValueType; whitespace inside singular selector")
            lines.append(f"  assert_eq(consumer_holdout_error({q(val_query)},registry),{err})")
        else:
            lines.append(f'  assert_eq(@jsonpath.query_paths({q(val_query)},doc),["$[0]"])')
        for query in [nodes_query, existence, wrapped]:
            lines.append(f'  assert_eq(@jsonpath.query_paths({q(query)},doc),["$[0]"])')
        lines += ["}", ""]
    for i in range(72):
        name = RNG.choice(ALPHABET) + "".join(RNG.choice(SUFFIX) for _ in range(RNG.randrange(12)))
        mode = i % 6
        if mode == 1: name = name[0].upper() + name[1:]
        if mode == 2: name = "_" + name
        if mode == 3: name += "😀"
        if mode == 4: name = "中文" + name
        if mode == 5: name += "Z"
        query = "$[?" + name + "()]"
        valid = re.fullmatch("[a-z][a-z0-9_]*", name, flags=re.ASCII) is not None
        lines += [
            "///|", f'test "independent function name grammar {i:03}" {{',
            "  let registry = @jsonpath.FuncRegistry::default()",
            f"  registry.register({q(name)},[],@jsonpath.FuncType::LogicalType,fn(_) {{ @jsonpath.FuncValue::Logical(true) }})",
            f"  assert_true(registry.get({q(name)}) is Some(_))",
        ]
        if valid:
            lines.append('  let doc = Json::array([Json::null()])')
            lines.append(f'  assert_eq(@jsonpath.query_paths({q(query)},doc,registry=registry),["$[0]"])')
        else:
            err = expected(query, 3, "invalid function name '" + name + "'", "ParseError")
            lines.append(f"  assert_eq(consumer_holdout_error({q(query)},registry),{err})")
        lines += ["}", ""]
    Path("generated_consumer_holdout_test.mbt").write_text("\n".join(lines), encoding="utf-8")
    print("independent groups=172 assertions=544 seed=2026122511")


if __name__ == "__main__":
    main()
