#!/usr/bin/env python3
"""Actual CLI processes: long Unicode query, escaped name and exact diagnostics."""
from json_value_equal import json_value_equal
from pathlib import Path
import argparse
import json
import os
import tempfile
from query_cli_smoke import Suite, TARGETS, ROOT, q, check


def verify(suite):
    s = suite
    s.build()
    raw_name = ("中文🙂" * 4500) + "last"
    query = "$['" + raw_name + "']"
    raw = q({raw_name: None})
    s.success("long_raw_unicode_value", ["--query", query, "--json", raw, "--mode", "first"],
              {"found": True, "value": None})
    key = ("a🙂\n\\'" * 2000)
    query = "$['" + ("a\\uD83D\\uDE42\\n\\\\\\'" * 2000) + "']"
    s.success("escaped_long_member", ["--query", query, "--json", q({key: 42}), "--mode", "values"], [42])
    ascii_key = "hello123_" * 6000
    s.success("long_dot_shorthand", ["--query", "$." + ascii_key, "--json", q({ascii_key: "ok"}), "--mode", "first"],
              {"found": True, "value": "ok"})
    unicode_prefix = "$['" + ("🙂中" * 5000)
    for label, text, pos, message in [
        ("late_escape_scalar", unicode_prefix + "\\q']", len(unicode_prefix), "invalid escape sequence"),
        ("late_bad_hex_scalar", unicode_prefix + "\\u12G4']", len(unicode_prefix) + 4, "invalid hex digit"),
        ("late_raw_control_scalar", unicode_prefix + "\x1f']", len(unicode_prefix), "unescaped control"),
        ("long_unterminated", unicode_prefix, 2, "unterminated string literal"),
        ("early_reject_long_tail", "$#" + "🙂" * 5000, 1, "unexpected character"),
        ("dotted_scalar_offset", "$." + "🙂" * 5000 + "#", 5002, "unexpected character"),
    ]:
        s.failure(label, ["--query", text, "--mode", "check"], 5, "query_lex", pos=pos, message_contains=message)
    union = "$[" + "'x'," * 1999 + "'x']"
    s.success("wide_union_duplicate_values", ["--query", union, "--json", '{"x":3}', "--mode", "values"], [3] * 2000)
    deep = "$[?" + "length(" * 200 + "@" + ")" * 200 + "==1]"
    s.success("deep_function_check_mode", ["--query", deep, "--mode", "check"], {"valid": True})
    # Same long query reused across JSON Lines records, with the established
    # per-record root/line semantics. No stderr or truncated output.
    key = "a🙂中" * 3000
    query = "$['" + key + "']"
    text = q({key: True}) + "\n" + q({key: False})
    rc, out, err = s.invoke(["--jsonl", "--query", query, "--mode", "first", "--json", text])
    check(rc == 0 and not err and out.endswith("\n"), f"{s.target} long JSONL output/exit")
    check(json_value_equal([json.loads(x) for x in out[:-1].split("\n")], [
        {"line": 1, "result": {"found": True, "value": True}},
        {"line": 2, "result": {"found": True, "value": False}},
    ]), f"{s.target} long JSONL actual result")
    s.pass_("batch_long_query_reuse", 0)
    s.failure("batch_invalid_query_before_record",
              ["--jsonl", "--query", unicode_prefix + "\\q']", "--mode", "first", "--json", "null\ntrue"],
              5, "query_lex", pos=len(unicode_prefix), message_contains="invalid escape sequence")
    if s.target in ("js", "native", "wasm"):
        f = s.work / "long-key.json"
        value = q({key: "found"}).encode("utf-8")
        f.write_bytes(value)
        s.success("file_long_unicode_key", ["--query", query, "--file", str(f), "--mode", "first"],
                  {"found": True, "value": "found"})
        check(f.read_bytes() == value, "file input changed")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--library", type=Path, default=ROOT)
    p.add_argument("--moon", default=os.environ.get("MOON_BIN", "moon"))
    p.add_argument("--moonrun", default=os.environ.get("MOONRUN_BIN", "moonrun"))
    p.add_argument("--node", default=os.environ.get("NODE_BIN", "node"))
    p.add_argument("--targets", nargs="+", choices=TARGETS, default=list(TARGETS))
    a = p.parse_args()
    counts = {}
    with tempfile.TemporaryDirectory(prefix="jsonpath-parser-span-cli-") as tmp:
        for t in a.targets:
            work = Path(tmp) / t
            work.mkdir()
            s = Suite(t, a.library.resolve(), a.moon, a.moonrun, a.node, work)
            verify(s)
            counts[t] = s.passed
    print(q({"lexer_cli_passed": sum(counts.values()), "targets": counts, "status": "PASS"}))


if __name__ == "__main__":
    main()
