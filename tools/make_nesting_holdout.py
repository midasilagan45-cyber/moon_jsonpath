#!/usr/bin/env python3
"""Fresh deterministic AST/graph/diagnostic/matching holdout, independent of MoonBit.
Uses a small grammar generator, a separate Python Thompson graph builder, and
Python re only for common regular-language semantics (dot corrected for CR/LF).
"""
from pathlib import Path
import argparse
import json
import random
import re

rng = random.Random(2026122502)


def q(text):
    return json.dumps(text, ensure_ascii=False)


def ch(c):
    escaped = {"\n": r"\n", "\r": r"\r", "\t": r"\t", "'": r"\'", "\\": r"\\"}
    return "'" + escaped.get(c, c) + "'"


def collapse(kind, children):
    if not children:
        return ("empty",)
    if len(children) == 1:
        return children[0]
    return (kind, tuple(children))


def ast_text(node):
    tag, *args = node
    if tag == "empty":
        return "Expr::Empty"
    if tag == "literal":
        return f"Expr::Literal({ch(args[0])})"
    if tag == "dot":
        return "Expr::Dot"
    if tag == "class":
        neg, items = args
        it = []
        for item in items:
            if len(item) == 1:
                it.append(f"ClassItem::Single({ch(item[0])})")
            else:
                it.append(f"ClassItem::Range({ch(item[0])},{ch(item[1])})")
        return f"Expr::CharClass({str(neg).lower()},[{','.join(it)}])"
    if tag in ("seq", "alt"):
        return f"Expr::{tag.capitalize()}([{','.join(map(ast_text,args[0]))}])"
    child, lo, hi = args
    high = f"Some({hi})" if hi is not None else "None"
    return f"Expr::Repeat({ast_text(child)},{lo},{high})"


ATOMS = [
    ("a", "a", ("literal", "a"), "a"),
    ("b", "b", ("literal", "b"), "b"),
    ("🙂", "🙂", ("literal", "🙂"), "🙂"),
    ("\\(", "\\(", ("literal", "("), "("),
    ("\\)", "\\)", ("literal", ")"), ")"),
    ("\\|", "\\|", ("literal", "|"), "|"),
    ("\\n", "\\n", ("literal", "\n"), "\n"),
    ("\\r", "\\r", ("literal", "\r"), "\r"),
    (".", r"[^\r\n]", ("dot",), "中"),
    ("[ab]", "[ab]", ("class", False, (("a",), ("b",))), "a"),
    ("[a-c]", "[a-c]", ("class", False, (("a", "c"),)), "b"),
    ("[^x]", "[^x]", ("class", True, (("x",),)), "🙂"),
    ("[-a]", "[-a]", ("class", False, (("-",), ("a",))), "-"),
]
Q = [("", None), ("", None), ("?", (0, 1)), ("{0}", (0, 0)),
     ("{1}", (1, 1)), ("{2,3}", (2, 3)), ("{1,2}", (1, 2))]
UNBOUND = [("*", (0,None)), ("+", (1,None)), ("{2,}", (2,None))]


def gen_piece(depth):
    grouped = depth > 0 and rng.random() < .52
    if grouped:
        pattern, py, node, witness = gen_expr(depth - 1)
        pattern, py = "(" + pattern + ")", "(" + py + ")"
    else:
        pattern, py, node, witness = rng.choice(ATOMS)
    quant, bounds = rng.choice(Q if grouped else Q + UNBOUND)
    if bounds is not None:
        lo, hi = bounds
        node = ("repeat", node, lo, hi)
        witness *= lo
    return pattern + quant, py + quant, node, witness


def gen_expr(depth):
    branches = []
    for _ in range(rng.choice([1,1,1,2,3])):
        pieces = [gen_piece(depth) for _ in range(rng.randrange(4))]
        branches.append(("".join(x[0] for x in pieces),
                         "".join(x[1] for x in pieces),
                         collapse("seq", [x[2] for x in pieces]),
                         "".join(x[3] for x in pieces)))
    return ("|".join(x[0] for x in branches), "|".join(x[1] for x in branches),
            collapse("alt", [x[2] for x in branches]), rng.choice(branches)[3])


def graph(node):
    states = []

    def add(s):
        i = len(states)
        states.append(s)
        return i

    def epsilon(target):
        return f"E:{target};"

    def split(left, right):
        return f"S:{left}:{right};"

    def append(prefix, frag):
        if prefix is None:
            return frag
        states[prefix[1]] = epsilon(frag[0])
        return prefix[0], frag[1]

    def compile_expr(expr):
        kind, *args = expr
        if kind == "empty":
            i = add("A;")
            return i, i
        if kind in ("literal","dot","class"):
            end = add("A;")
            t = {"dot": f"D:{end};"}.get(kind)
            if kind == "literal":
                t = f"C:{ord(args[0])}:{end};"
            if kind == "class":
                t = f"K:{str(args[0]).lower()}:{len(args[1])}:{end};"
            return add(t), end
        if kind == "seq":
            result = None
            for child in args[0]:
                result = append(result, compile_expr(child))
            return result
        if kind == "alt":
            end = add("A;")
            head = None
            for child in args[0]:
                a,b = compile_expr(child)
                states[b] = epsilon(end)
                head = a if head is None else add(split(head,a))
            return head,end
        child,lo,hi=args
        result = None
        for _ in range(lo):
            result = append(result, compile_expr(child))
        if hi is None:
            end = add("A;")
            a,b = compile_expr(child)
            s = add(split(a,end))
            states[b] = epsilon(s)
            result = append(result, (s,end))
        else:
            for _ in range(hi-lo):
                end = add("A;")
                a,b = compile_expr(child)
                states[b] = epsilon(end)
                s = add(split(a,end))
                result = append(result, (s,end))
        if result is None:
            n=add("A;")
            result=(n,n)
        return result
    start, _ = compile_expr(node)
    return f"{start};" + "".join(states)


def match_tests():
    lines = ["""///|
fn nesting_graph_signature(re : Automaton) -> String {
  let b = StringBuilder()
  b.write_string("\\{re.start};")
  for state in re.states {
    b.write_string(match state {
      Transition::Accept => "A;"
      Transition::Epsilon(n) => "E:\\{n};"
      Transition::Split(a,c) => "S:\\{a}:\\{c};"
      Transition::Char(c,n) => "C:\\{c.to_int()}:\\{n};"
      Transition::Dot(n) => "D:\\{n};"
      Transition::Class(neg,items,n) => "K:\\{neg}:\\{items.length()}:\\{n};"
      Transition::Category(cat,neg,n) => "P:\\{cat}:\\{neg}:\\{n};"
    })
  }
  b.to_string()
}
"""]
    cases = []
    seen = set()
    while len(cases) < 100:
        pattern, oracle, ast, witness = gen_expr(4)
        if pattern in seen or len(pattern) > 110 or len(witness)>12:
            continue
        expected_graph = graph(ast)
        if len(expected_graph) > 6000:
            continue
        seen.add(pattern)
        r = re.compile(oracle)
        assert r.fullmatch(witness), (pattern,witness)
        words = ["","a","b","🙂","\r","\n","()","a|b",witness,"x"+witness+"z",
                 witness+"a", "a"+witness]
        for _ in range(8):
            words.append("".join(rng.choice("ab🙂x()|\r\n-") for _ in range(rng.randrange(7))))
        cases.append((pattern,ast,expected_graph,[(w, bool(r.fullmatch(w)), bool(r.search(w))) for w in words]))
    for idx,(pattern,ast,expected_graph,checks) in enumerate(cases):
        lines += ["///|",f'test "fresh nesting AST and graph {idx:03d}" {{',
                  f"  assert_eq(parse({q(pattern)}),{ast_text(ast)})",
                  f"  let re = compile({q(pattern)})",
                  # Inspect the compiled NFA when present. For the literal
                  # shortcut check the original graph independently, while
                  # matching the public compiled regex against the oracle below.
                  f"  let nfa = match re {{ General(x) => x; Simple(_) => compile_automaton({q(pattern)}) }}",
                  f"  assert_eq(nesting_graph_signature(nfa),{q(expected_graph)})"]
        for w,f,s in checks:
            lines.append(f"  assert_eq(re.full_match({q(w)}), {str(f).lower()})")
            lines.append(f"  assert_eq(re.search({q(w)}), {str(s).lower()})")
        lines += ["}", ""]
    return lines, len(cases)*42


def diagnostic_tests():
    lines=["""///|
fn generated_nesting_error(text : String) -> RegexError? {
  try { ignore(parse(text)); None } catch { e => Some(e) }
}
"""]
    cases=[]
    for i in range(15):
        p="🙂a"*rng.randrange(5)
        d=rng.randrange(1,25)
        valid=p+"("*d+"a"+")"*d
        missing=rng.randrange(1,d+1)
        cases += [
            (valid+")", f"RegexError::UnexpectedChar({len(valid)},')')"),
            (p+"("*d+"a"+")"*(d-missing),f"RegexError::UnclosedGroup({len(p)+missing-1})"),
            (valid+"?*",f"RegexError::UnexpectedChar({len(valid)+1},'*')"),
            (valid+"{3,1}", f"RegexError::InvalidQuantifier({len(valid)},{q('max quantifier is smaller than min')})"),
            (p+"("*d+r"\q"+")"*d,f"RegexError::InvalidEscape({len(p)+d},{q(chr(92)+'q')})"),
            (p+"("*d+"[a",f"RegexError::UnclosedClass({len(p)+d})")
        ]
    for i in range(0,len(cases),10):
        lines += ["///|",f'test "fresh nesting diagnostics {i//10:02d}" {{']
        for pattern,expected in cases[i:i+10]:
            lines.append(f"  assert_eq(generated_nesting_error({q(pattern)}), Some({expected}))")
        lines += ["}", ""]
    return lines,len(cases)


if __name__ == "__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("out",nargs="?",type=Path,default=Path("iregexp/generated_nesting_holdout_wbtest.mbt"))
    args=parser.parse_args()
    tests,n=match_tests()
    diagnostics,k=diagnostic_tests()
    args.out.write_text("\n".join(tests+diagnostics),encoding="utf-8")
    print(f"matching/AST/graph assertions={n}; exact diagnostic assertions={k}")
