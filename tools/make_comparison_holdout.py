#!/usr/bin/env python3
"""Independent RFC 9535 Unicode scalar and JSON comparison oracle.

Python str ordering is lexicographic by Unicode code point; all generated
characters are scalars (no surrogate code points). Structural equality
explicitly separates bool from number and Nothing from JSON null.
"""
import json
import random
from pathlib import Path

RNG=random.Random(2026122510)
OPS=["==","!=","<","<=",">",">="]
MISSING=object()
BOUNDARIES=[0,1,9,10,31,32,65,90,97,122,127,128,0x00E9,0x0301,
            0x200D,0x2028,0x2029,0xD7FF,0xE000,0xE001,0xFFFD,0xFFFF,
            0x10000,0x10001,0x103FF,0x10400,0x1F600,0x1F642,0x10FFFE,0x10FFFF]
SCALARS=[chr(n) for n in BOUNDARIES]
KEYS=["a","b","x","é","🙂","\x00","z"]


def q(s):return json.dumps(s,ensure_ascii=False,separators=(",",":"))
def jdoc(value):return q(json.dumps(value,ensure_ascii=True,separators=(",",":")))


def random_scalar():
    if RNG.random()<.7:return RNG.choice(SCALARS)
    while True:
        n=RNG.randrange(0x110000)
        if not 0xD800<=n<=0xDFFF:return chr(n)


def string(n=None):
    if n is None:n=RNG.randrange(9)
    return "".join(random_scalar() for _ in range(n))


def order_strings():
    groups=[]
    targeted=[
      ("z","aa"),("aa","z"),("e\u0301","é"),("a😀","b"),
      ("\ue000a","\U00010000"),("😀","\ue000\ue000"),
      ("a\U00010000","a\ue000a"),("\uffffx","\U00010000"),
      ("\U000103ff","\U00010400"),("\U0010fffe","\U0010ffff"),
      ("",""),("","\x00"),("\x00z","\x01"),("🙂","🙂\x00"),
    ]
    # Mixed BMP / supplementary values with equal UTF-16 lengths, as well
    # as prefix comparisons and asymmetries between code point/UTF16 counts.
    for i in range(60):
        pairs=[]
        for _ in range(9):
            a,b=RNG.choice(targeted)
            prefix=string(RNG.randrange(4))
            a,b=prefix+a,prefix+b
            if RNG.random()<.5:a,b=b,a
            pairs.append((a,b))
        groups.append(pairs)
    for i in range(100):
        pairs=[]
        for _ in range(8):
            a=string()
            mode=RNG.randrange(4)
            if mode==0:b=a
            elif mode==1:b=a+string(RNG.randint(1,3))
            elif mode==2:
                prefix=string(RNG.randint(0,5));a=prefix+a;b=prefix+string()
            else:b=string()
            pairs.append((a,b))
        groups.append(pairs)
    # A first unequal scalar may occur on either side of chunk boundaries
    # and after a shared high surrogate. Python orders actual scalars.
    for i in range(48):
        prefix=("a"*RNG.choice([15,16,17,63,64,65,127,128,129,255,256,257])+
                "😀"*RNG.randrange(4))
        pairs=[(prefix+a,prefix+b) for a,b in RNG.sample(targeted,6)]
        pairs += [(prefix,prefix),(prefix,prefix+"x")]
        groups.append(pairs)
    return groups


def num(x):return type(x) in (int,float)


def equal(a,b):
    if a is MISSING or b is MISSING:return a is b
    if num(a) and num(b):return a==b
    if type(a)!=type(b):return False
    if isinstance(a,list):return len(a)==len(b) and all(equal(x,y) for x,y in zip(a,b))
    if isinstance(a,dict):return a.keys()==b.keys() and all(equal(a[k],b[k]) for k in a)
    return a==b


def less(a,b):
    return (num(a) and num(b) and a<b) or (isinstance(a,str) and isinstance(b,str) and a<b)


def compare(a,b,op):
    if op=="==":return equal(a,b)
    if op=="!=":return not equal(a,b)
    if op=="<":return less(a,b)
    if op==">":return less(b,a)
    if op=="<=":return less(a,b) or equal(a,b)
    return less(b,a) or equal(a,b)


def tree(depth):
    if depth<=0 or RNG.random()<.5:
        return RNG.choice([None,False,True,0,1,-1,-0.0,1.5,-3.5,string()])
    if RNG.random()<.6:return [tree(depth-1) for _ in range(RNG.randrange(5))]
    return {k:tree(depth-1) for k in RNG.sample(KEYS,RNG.randrange(4))}


def reorder(value):
    if isinstance(value,dict):return {k:reorder(value[k]) for k in reversed(list(value))}
    if isinstance(value,list):return [reorder(x) for x in value]
    return value


def mixed_cases():
    for i in range(120):
        rows=[]
        for _ in range(9):
            a=tree(4) if RNG.random()<.86 else MISSING
            mode=RNG.randrange(4)
            b=reorder(a) if mode==0 else a if mode==1 else tree(4) if RNG.random()<.86 else MISSING
            row={}
            if a is not MISSING:row["a"]=a
            if b is not MISSING:row["b"]=b
            rows.append(row)
        yield rows


def expected(rows,op):
    return [f"$[{i}]" for i,r in enumerate(rows) if compare(r.get("a",MISSING),r.get("b",MISSING),op)]


def tests():
    lines=[]
    groups=order_strings()
    for i,pairs in enumerate(groups):
        rows=[{"a":a,"b":b,"la":len(a),"lb":len(b)} for a,b in pairs]
        lines+=["///|",f'test "independent Unicode scalar order {i:03}" {{',f"  let doc=@json.parse({jdoc(rows)})"]
        for op in OPS:
            lines.append(f"  assert_eq(@jsonpath.query_paths({q('$[?@.a '+op+' @.b]')},doc),{q(expected(rows,op))})")
        allpaths=[f"$[{k}]" for k in range(len(rows))]
        lines += [f"  assert_eq(@jsonpath.query_paths({q('$[?length(@.a)==@.la && length(@.b)==@.lb]')},doc),{q(allpaths)})","}",""]
    mixed=list(mixed_cases())
    for i,rows in enumerate(mixed):
        lines+=["///|",f'test "independent mixed structural comparison {i:03}" {{',f"  let doc=@json.parse({jdoc(rows)})"]
        for op in OPS:
            lines.append(f"  assert_eq(@jsonpath.query_paths({q('$[?@.a '+op+' @.b]')},doc),{q(expected(rows,op))})")
        lines += ["}",""]
    Path("generated_comparison_holdout_test.mbt").write_text("\n".join(lines))
    print(f"unicode_groups={len(groups)} mixed_groups={len(mixed)} assertions={len(groups)*7+len(mixed)*6} seed=2026122510")


if __name__=="__main__":
    tests()
