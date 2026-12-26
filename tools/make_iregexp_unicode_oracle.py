#!/usr/bin/env python3
"""Independent RFC 9485/9535 Boolean oracle and Unicode 17 range checks.

No MoonBit parser, Thompson implementation, Python re, or backend categories
are used to compute matching expectations. The pinned Unicode data is parsed
independently into a direct scalar-to-category array.
"""
from pathlib import Path
import argparse, hashlib, json, random, functools
CATS="Lu Ll Lt Lm Lo Mn Mc Me Nd Nl No Pc Pd Ps Pe Pi Pf Po Zs Zl Zp Sm Sc Sk So Cc Cf Co Cn Cs".split()
GIVEN="d62e5bab70ca74f099343f71224fa051cb1fdd61a1ab45c0488c44cfc0b6102e"
SEED=202612251203
def moonq(s):
    out='"'
    for c in s:
        if c in ('\\','"'):out+='\\'+c
        elif ord(c)<32 or ord(c)>=127:out+=r'\u{'+format(ord(c),'x')+'}'
        else:out+=c
    return out+'"'
def load(p):
    raw=p.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=GIVEN:
        raise SystemExit("Unrecognized Unicode data; expected pinned Unicode 17.0.0 SHA-256")
    rows=[]
    for line in raw.decode().splitlines():
        x=line.partition('#')[0].strip()
        if not x:continue
        a,b=map(str.strip,x.split(';'))
        ns=a.split('..');rows.append((int(ns[0],16),int(ns[-1],16),b))
    rows.sort()
    tbl=bytearray(0x110000);pos=0
    for lo,hi,cat in rows:
        if lo!=pos or hi<lo or hi>=len(tbl):
            raise ValueError(f"Gap, overlap, or out-of-range Unicode interval at {lo:#x}..{hi:#x}")
        tbl[lo:hi+1]=bytes([CATS.index(cat)])*(hi-lo+1);pos=hi+1
    if pos!=len(tbl):
        raise ValueError("Unicode ranges do not cover all code points")
    return rows,tbl
def sc(c):
    # Escapes permitted by RFC 9485; avoid importing another regex dialect.
    if c=='\n':return r'\n'
    if c=='\r':return r'\r'
    if c=='\t':return r'\t'
    if c in r'\|.[]-^?*+{}()':return '\\'+c
    return c
def ast_pattern(node):
    tag,*a=node
    if tag=='empty':return ''
    if tag=='lit':return sc(a[0])
    if tag=='dot':return '.'
    if tag=='cat':return ('\\P{'if a[1] else '\\p{')+a[0]+'}'
    if tag=='class':
        return '['+('^'if a[0] else '')+''.join(
            sc(i[1])if i[0]=='lit' else sc(i[1])+'-'+sc(i[2])if i[0]=='range'else ast_pattern(i)for i in a[1])+']'
    if tag=='seq':return ''.join('('+ast_pattern(x)+')' for x in a[0])
    if tag=='alt':return '('+'|'.join(ast_pattern(x)for x in a[0])+')'
    inner,lo,hi=a;return '('+ast_pattern(inner)+')'+'{'+str(lo)+((','+str(hi))if hi is not None and hi!=lo else ',' if hi is None else '')+'}'
def match(node,s,tbl):
    def cls(x,c):
        tag,*a=x
        if tag=='lit':return c==a[0]
        if tag=='range':return ord(a[0])<=ord(c)<=ord(a[1])
        if tag=='cat':return (CATS[tbl[ord(c)]].startswith(a[0])) != a[1]
        if tag=='dot':return c not in '\r\n'
        if tag=='class':return any(cls(i,c)for i in a[1]) != a[0]
        raise ValueError(x)
    @functools.lru_cache(None)
    def ends(x,p):
        tag,*a=x
        if tag=='empty':return frozenset([p])
        if tag in {'lit','range','dot','cat','class'}:
            return frozenset([p+1])if p<len(s)and cls(x,s[p])else frozenset()
        if tag=='alt':return frozenset(q for child in a[0] for q in ends(child,p))
        if tag=='seq':
            cur={p}
            for child in a[0]:cur={q for r in cur for q in ends(child,r)}
            return frozenset(cur)
        child,lo,hi=a;cur={p}
        for _ in range(lo):cur={q for r in cur for q in ends(child,r)}
        out=set(cur)
        if hi is None:
            # Reachability closure on finite string boundaries, including
            # zero-length steps. This differs from Thompson-state simulation.
            stack=list(cur)
            while stack:
                r=stack.pop()
                for q in ends(child,r):
                    if q not in out:out.add(q);stack.append(q)
        else:
            for _ in range(hi-lo):
                cur={q for r in cur for q in ends(child,r)};out|=cur
        return frozenset(out)
    return len(s) in ends(node,0),any(ends(node,p)for p in range(len(s)+1))
def corpus(rows,tbl):
    rng=random.Random(SEED)
    atoms=["a","Z","𝟎","𐐀","𐐨","汉","क","ा","\u0301","🙂","\x00","\r","\n","\t","\u0085","\u2028","\u2029","\u0378","\uD7FF","\uE000","\U000F0000","\U0010FFFF","-","^","[","]","|","\\","$", "é","e"]
    # Every exact Unicode category has a representative, including 17.0
    # assigned/nonassigned boundaries and supplementary planes.
    for cat in CATS[:-1]:
        for lo,hi,ty in rows:
            if ty==cat:
                atoms.append(chr(lo));break
    for _ in range(36):
        lo,hi,ty=rng.choice(rows)
        if ty!="Cs":atoms.extend([chr(lo),chr(hi)])
    cats=CATS[:-1]+list("LMNPZSC")
    def prop():return ("cat",rng.choice(cats),rng.random()<.36)
    def literal():return ("lit",rng.choice(atoms))
    def gen_class(wide=False):
        its=[]
        for _ in range(rng.randint(8,38)if wide else rng.randint(1,7)):
            z=rng.randrange(3)
            if z==0:its.append(literal())
            elif z==1:its.append(prop())
            else:
                lo,hi=sorted(rng.sample(atoms,2),key=ord);its.append(("range",lo,hi))
        return ("class",rng.random()<.45,tuple(its))
    def node(depth):
        z=rng.randrange(6 if depth else 3)
        if z==0:return literal()if rng.random()<.7 else ("dot",)
        if z==1:return prop()
        if z==2:return gen_class(rng.random()<.18)
        if z==3:return ("seq",tuple(node(depth-1)for _ in range(rng.randint(0,3))))
        if z==4:return ("alt",tuple(node(depth-1)for _ in range(rng.randint(2,3))))
        lo=rng.randrange(3);hi=rng.choice([None,lo,lo+1,lo+2])
        return ("rep",node(depth-1),lo,hi)
    explicit=[
       ("dot",),("empty",),("class",False,(("cat","L",False),("cat","L",True))),
       ("class",True,(("cat","L",True),)),
       ("class",True,(("cat","L",False),("cat","N",False))),
       ("class",False,(("range","\uD7FF","\uE000"),)),
       ("class",False,tuple(("cat",c,False)for c in CATS[:-1])),
       ("class",True,tuple(("cat",c,False)for c in CATS[:-1])),
       ("rep",("alt",(("empty",),("cat","M",False))),2,None),
       ("rep",("rep",("class",False,(("cat","So",False),("lit","a"))),0,2),2,3),
       ("seq",(("lit","e"),("cat","Mn",False))),
    ]
    patterns=list(explicit);seen={ast_pattern(x)for x in patterns}
    while len(patterns)<180:
        x=node(3);p=ast_pattern(x)
        if p not in seen and len(p)<500:
            patterns.append(x);seen.add(p)
    tests=[];records=[]
    texts0=["", "a","Z","𝟎","𐐀","𐐨","汉","का","e\u0301","é","🙂","\x00","\r","\n","\u0085","\u2028","\u2029","\uD7FF","\uE000","\U0010FFFF"]
    for j,x in enumerate(patterns):
        p=ast_pattern(x);texts=texts0+[rng.choice(atoms)for _ in range(5)]+[''.join(rng.choices(atoms,k=rng.randrange(1,7)))for _ in range(7)]
        vals=[(s,*match(x,s,tbl))for s in texts]
        tests+=["///|",f'test "independent Unicode language {j:03d}" {{',f"  let r = @iregexp.compile({moonq(p)})"]
        for s,f,g in vals:
            tests.append(f'  assert_eq(r.full_match({moonq(s)}), {str(f).lower()})')
            tests.append(f'  assert_eq(r.search({moonq(s)}), {str(g).lower()})')
        tests+=["}",""];records.append((p,vals))
    # Syntax and unsupported constructs, based solely on ABNF membership.
    normal=set(range(0x00,0x28))|{44,45}|set(range(0x2f,0x3f))|set(range(0x40,0x5b))|set(range(0x5e,0x7b))|{0x7e,0x7f}
    single_esc=set("()*+-.?[\\]^nrt{|}")
    tests+=["///|",'test "RFC ASCII atom and single escape grammar" {']
    def accepts(p):return f'((Ok(@iregexp.compile({moonq(p)})) catch {{ e => Err(e) }}) is Ok(_))'
    for c in range(128):
        # '.', parentheses/groups, '[' etc are not ordinary literals; period is its own valid atom.
        exp=c in normal or c==ord('.')
        tests.append(f'  assert_eq({accepts(chr(c))}, {str(exp).lower()})' if chr(c)!='|' else f'  assert_true({accepts("|")})')
        tests.append(f'  assert_eq({accepts(chr(92)+chr(c))}, {str(chr(c)in single_esc).lower()})')
    tests+=["}","","///|",'test "RFC class endpoint and category grammar" {']
    valid=["[-]","[--]","[-a-z]","[a-z-]","[a\\-b]","[\\--a]","[\\[-\\]]","[\\p{L}-]","[^^]","[^-a]","[a-a]","[\uD7FF-\uE000]"]
    invalid=["[]","[^]","[a-b-c]","[a--]","[--a]","[\\p{L}-a]","[a-\\p{L}]","[\\p{L}--]","[a-\\-]","[[a]]","[a-z-[x]]","a**","a{,2}","a{3,2}","a{1,2}?",r"\d",r"\w",r"\s",r"\$",r"\x41",r"\p{Cs}",r"\p{Letter}",r"\p{l}",r"\p{LC}",r"\P{Cased_Letter}"]
    for p in valid+invalid:tests.append(f'  assert_eq({accepts(p)}, {str(p in valid).lower()})')
    for cat in cats+["Cs","LC","L&","Letter","l","lu","Zz",""]:
        tests.append(f'  assert_eq(@iregexp.is_valid_category({moonq(cat)}), {str(cat in cats).lower()})')
    tests+=["}",""]
    # Exhaustive scalar-category membership: exact category and umbrella for
    # all 1,112,064 scalar values, using raw source intervals (no table reuse).
    for cat in CATS[:-1]:
        intervals=[(a,b)for a,b,c in rows if c==cat]
        tests+=["///|",f'test "Unicode 17 full scalar membership {cat}" {{',f'  for (lo, hi) in [{",".join(f"({a},{b})"for a,b in intervals)}] {{','    for cp in lo..<(hi + 1) {','      let c = cp.to_char().unwrap()',
                f'      if !@iregexp.matches_category(c, {moonq(cat)}) || !@iregexp.matches_category(c, {moonq(cat[0])}) {{ abort("Unicode scalar category mismatch at \\{{cp}}") }}','    }','  }','}',""]
    # Negative category membership at all parsed run boundaries, each other
    # category and major class validated, not just table self consistency.
    bound=sorted({p for a,b,c in rows if c!="Cs" for p in (a,b) if not 0xd800<=p<=0xdfff})
    for j in range(0,len(bound),128):
        samples=",".join(f'({p},{moonq(CATS[tbl[p]])})'for p in bound[j:j+128])
        tests+=["///|",f'test "Unicode 17 boundary complement {j//128:03d}" {{',f'  for (cp, reference) in [{samples}] {{','    let c = cp.to_char().unwrap()',
                f'    for cat in [{",".join(moonq(c)for c in cats)}] {{','      let expected = if cat.length() == 1 { reference[0] == cat[0] } else { reference == cat }','      if @iregexp.matches_category(c, cat) != expected { abort("Unicode complement mismatch at \\{cp}") }','    }','  }','}',""]
    # Integration with RFC 9535 ValueType, negation, empty matches and cache.
    itests=[]
    for j in range(18):
        rows2=[];flags=[]
        for k in range(35):
            if k%9==0:rec={"s":None,"p":""};flag=(False,False)
            elif k%9==1:rec={"p":""};flag=(False,False)
            elif k%9==2:rec={"s":"a","p":rng.choice(invalid)};flag=(False,False)
            elif k%9==3:rec={"s":"a","p":3};flag=(False,False)
            else:
                p,vals=records[(j*11+k*7)%len(records)];s,f,g=rng.choice(vals);rec={"s":s,"p":p};flag=f,g
            rows2.append(rec);flags.append(flag)
        data=json.dumps(rows2,ensure_ascii=True,separators=(',',':'))
        itests+=["///|",f'test "RFC 9535 independent Unicode integration {j:02d}" {{',f'  let doc = @json.parse({moonq(data)})','  let registry = @jsonpath.FuncRegistry::default()']
        for q,pred in [("$[?match(@.s,@.p)]",lambda f,g:f),("$[?search(@.s,@.p)]",lambda f,g:g),("$[?!match(@.s,@.p)]",lambda f,g:not f),("$[?search(@.s,@.p)&&!match(@.s,@.p)]",lambda f,g:g and not f)]:
            paths=[f"$[{i}]"for i,(f,g)in enumerate(flags)if pred(f,g)]
            itests.append(f'  assert_eq(@jsonpath.query_paths({moonq(q)}, doc, registry~), [{",".join(map(moonq,paths))}])')
        itests+=["}",""]
    return "\n".join(tests),"\n".join(itests), len(patterns),len(bound)
if __name__=="__main__":
    a=argparse.ArgumentParser();a.add_argument("ucd",type=Path);args=a.parse_args()
    rows,tbl=load(args.ucd);direct,integ,np,nb=corpus(rows,tbl)
    Path("iregexp/generated_unicode_integrity_holdout_test.mbt").write_text(direct)
    Path("generated_regex_integrity_holdout_test.mbt").write_text(integ)
    print(f"patterns={np}; direct_language_assertions={np*32*2}; Unicode_scalars={0x110000-2048}; category_boundary_samples={nb}; integration_groups=18; seed={SEED}")
