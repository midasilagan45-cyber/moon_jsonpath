#!/usr/bin/env python3
"""Independent RFC 9485 scalar grammar plus regular-language derivative oracle.
Not an NFA implementation or project AST translation. Unicode 17 category
membership comes from independently bisected, pinned UCD source intervals.
"""
from pathlib import Path
import re, bisect, hashlib, functools, random, itertools, json
P=Path(__file__).resolve().parent
UCD_SHA='d62e5bab70ca74f099343f71224fa051cb1fdd61a1ab45c0488c44cfc0b6102e'
CATS=set('Lu Ll Lt Lm Lo Mn Mc Me Nd Nl No Pc Pd Ps Pe Pi Pf Po Zs Zl Zp Sm Sc Sk So Cc Cf Co Cn L M N P Z S C'.split())
class Invalid(Exception):pass
class OracleBound(Exception):pass
class UCD:
    def __init__(self,path):
        raw=Path(path).read_bytes();assert hashlib.sha256(raw).hexdigest()==UCD_SHA
        iv=[]
        for line in raw.decode().splitlines():
            line=line.split('#',1)[0].strip()
            if not line:continue
            region,kind=map(str.strip,line.split(';'))
            lo,*hi=region.split('..');iv.append((int(lo,16),int(hi[0],16)if hi else int(lo,16),kind))
        iv.sort();assert iv[0][0]==0 and iv[-1][1]==0x10ffff
        assert all(a[1]+1==b[0] for a,b in zip(iv,iv[1:]))
        self.starts=[r[0]for r in iv];self.labels=[r[2]for r in iv];self.intervals=iv
    def category(self,c):return self.labels[bisect.bisect_right(self.starts,ord(c))-1]
# Lexical scalar domain and grammar. The representation is solely the
# independent parser's own tree, never MoonBit public/internal AST.
def scalar(c):return c and not 0xd800<=ord(c)<=0xdfff
NORMAL_EXCLUDED=set('()*+.?[]\\{}|')
CLASS_EXCLUDED=set('-[\\]')
ESC={'n':'\n','r':'\r','t':'\t',**{c:c for c in '()*+-.?[\\]^{|}'}}
DIGITS=re.compile(r'[0-9]+')
class Parser:
    def __init__(self,pattern):self.s=pattern;self.i=0
    def peek(self):return self.s[self.i:self.i+1]
    def eat(self,t):
        if not self.s.startswith(t,self.i):raise Invalid((self.i,t))
        self.i+=len(t)
    def get(self):
        c=self.peek()
        if not scalar(c):raise Invalid((self.i,'scalar'))
        self.i+=1;return c
    def literal_escape(self):
        self.eat('\\');c=self.get()
        if c not in ESC:raise Invalid((self.i,'single scalar escape'))
        return ESC[c]
    def category(self):
        self.eat('\\');p=self.get();assert p in ('p','P');self.eat('{')
        end=self.s.find('}',self.i)
        if end<0:raise Invalid((self.i,'category close'))
        name=self.s[self.i:end];self.i=end+1
        if name not in CATS:raise Invalid((self.i,'category name'))
        return ('cat',name,p=='P')
    def classchar(self):
        if self.peek()=='\\':return self.literal_escape()
        c=self.get()
        if c in CLASS_EXCLUDED:raise Invalid((self.i,'class scalar endpoint'))
        return c
    def item(self):
        if self.s.startswith(('\\p','\\P'),self.i):return self.category()
        a=self.classchar()
        if self.peek()=='-' and self.s[self.i+1:self.i+2]!=']':
            self.eat('-');b=self.classchar()
            if ord(a)>ord(b):raise Invalid((self.i,'decreasing range'))
            return ('range',a,b)
        return ('lit',a)
    def charclass(self):
        self.eat('[');neg=self.peek()=='^'
        if neg:self.eat('^')
        if self.peek()=='-':self.eat('-');items=[('lit','-')]
        else:items=[self.item()]
        while self.peek()!=']':
            if self.peek()=='-'and self.s[self.i+1:self.i+2]==']':
                self.eat('-');items.append(('lit','-'));break
            items.append(self.item())
        self.eat(']');return ('cls',neg,tuple(items))
    def number(self):
        m=DIGITS.match(self.s,self.i)
        if not m:raise Invalid((self.i,'quant digits'))
        self.i=m.end()
        # Above-resource forms are distinguished from invalid grammar by this
        # audit's explicit oracle bound, not rejected as an RFC syntax claim.
        t=m.group().lstrip('0')or '0'
        if len(t)>4:raise OracleBound('outside bounded oracle')
        return int(t)
    def quant(self,a):
        c=self.peek()
        if c in ('?','*','+'):
            self.eat(c);lo,hi={'?':(0,1),'*':(0,None),'+':(1,None)}[c];return ('rep',a,lo,hi)
        if c!='{':return a
        self.eat('{');lo=self.number();hi=lo
        if self.peek()==',':
            self.eat(',');hi=None if self.peek()=='}'else self.number()
        self.eat('}')
        if hi is not None and hi<lo:raise Invalid((self.i,'decreasing quantifier'))
        return ('rep',a,lo,hi)
    def atom(self):
        c=self.peek()
        if c=='(':
            self.eat('(');a=self.alt();self.eat(')');return a
        if c=='.':self.eat('.');return ('dot',)
        if c=='[':return self.charclass()
        if self.s.startswith(('\\p','\\P'),self.i):return self.category()
        if c=='\\':return ('lit',self.literal_escape())
        c=self.get()
        if c in NORMAL_EXCLUDED:raise Invalid((self.i,'normal char'))
        return ('lit',c)
    def seq(self):
        parts=[]
        while self.peek() and self.peek()not in (')','|'):parts.append(self.quant(self.atom()))
        return ('seq',tuple(parts))
    def alt(self):
        branches=[self.seq()]
        while self.peek()=='|':self.eat('|');branches.append(self.seq())
        return ('alt',tuple(branches))
    def parse(self):
        a=self.alt()
        if self.i!=len(self.s):raise Invalid((self.i,'trailing regexp'))
        return a

ZERO=('zero',);EPS=('eps',);ANY=('any',)
def alt(xs):
    out=set()
    for x in xs:
        if x==ZERO:continue
        if x[0]=='or':out.update(x[1])
        else:out.add(x)
    if not out:return ZERO
    if len(out)==1:return next(iter(out))
    return ('or',frozenset(out))
def seq(xs):
    out=[]
    for x in xs:
        if x==ZERO:return ZERO
        if x==EPS:continue
        if x[0]=='and':out.extend(x[1])
        else:out.append(x)
    if not out:return EPS
    if len(out)==1:return out[0]
    return ('and',tuple(out))
def star(x):return EPS if x in (ZERO,EPS)else x if x[0]=='star'else ('star',x)
def atom_hit(a,c,category):
    tag,*v=a
    if tag=='lit':return c==v[0]
    if tag=='range':return ord(v[0])<=ord(c)<=ord(v[1])
    if tag=='dot':return c not in '\r\n'
    if tag=='any':return True
    if tag=='cat':return category.startswith(v[0])!=v[1]
    if tag=='cls':return any(atom_hit(item,c,category)for item in v[1])!=v[0]
    raise ValueError(a)

def expanded_size(a):
    tag,*v=a
    if tag in ('lit','dot','cat','cls'):return 1
    if tag in ('seq','alt'):return 1+sum(expanded_size(x)for x in v[0])
    if tag=='rep':
        child,lo,hi=v
        if lo>32 or (hi is not None and hi>32):raise OracleBound('large finite multiplicity')
        return 1+(hi if hi is not None else lo+1)*expanded_size(child)
    raise ValueError(a)
def lower(a):
    tag,*v=a
    if tag=='seq':return seq(lower(x)for x in v[0])
    if tag=='alt':return alt(lower(x)for x in v[0])
    if tag=='rep':
        child,lo,hi=v;x=lower(child)
        return seq([x]*lo + ([star(x)]if hi is None else [alt((EPS,x))]*(hi-lo)))
    return a

class DerivativeOracle:
    def __init__(self,tree,ucd):
        if expanded_size(tree)>400:raise OracleBound('algebra expression expansion')
        self.tree=tree;self.ucd=ucd;self.start=lower(tree)
        # Search is language composition Sigma* R Sigma*, not an NFA restart.
        self.search_start=seq([star(ANY),self.start,star(ANY)])
        self.nullable=functools.lru_cache(None)(self._nullable)
        self.derivative=functools.lru_cache(80000)(self._derivative)
    def _nullable(self,x):
        t=x[0]
        if t in ('eps','star'):return True
        if t=='and':return all(self.nullable(i)for i in x[1])
        if t=='or':return any(self.nullable(i)for i in x[1])
        return False
    def _derivative(self,x,c):
        tag=x[0]
        if tag in ('zero','eps'):return ZERO
        if tag=='or':return alt(self.derivative(i,c)for i in x[1])
        if tag=='and':
            terms=[];items=x[1]
            for j,i in enumerate(items):
                terms.append(seq([self.derivative(i,c),*items[j+1:]]))
                if not self.nullable(i):break
            return alt(terms)
        if tag=='star':return seq([self.derivative(x[1],c),x])
        return EPS if atom_hit(x,c,self.ucd.category(c))else ZERO
    def accepts(self,start,text):
        a=start
        for c in text:
            a=self.derivative(a,c)
            if a==ZERO:return False
        return self.nullable(a)
    def outcomes(self,text):return self.accepts(self.start,text),self.accepts(self.search_start,text)
    def close(self):self.nullable.cache_clear();self.derivative.cache_clear()

# Independent finite-language expansion for reference algorithm sanity.
# Only a small alphabet/length is used: no potentially exponential large input.
def finite_language(a,alphabet,n,ucd):
    def cat(ls,rs):return {x+y for x in ls for y in rs if len(x)+len(y)<=n}
    @functools.lru_cache(None)
    def go(a):
        t,*v=a
        if t=='seq':
            out={''}
            for x in v[0]:out=cat(out,go(x))
            return out
        if t=='alt':return set().union(*(go(x)for x in v[0]))
        if t=='rep':
            child,lo,hi=v;xs=go(child);out={''}
            for _ in range(lo):out=cat(out,xs)
            current=set(out)
            if hi is None:
                while True:
                    nxt=out|cat(out,xs)
                    if nxt==out:return out
                    out=nxt
            for _ in range(hi-lo):current=cat(current,xs);out|=current
            return out
        return {c for c in alphabet if atom_hit(a,c,ucd.category(c))}if n else set()
    return go(a)

def sample(tree,alphabet,rng,ucd):
    t,*v=tree
    if t=='seq':
        vals=[sample(x,alphabet,rng,ucd)for x in v[0]]
        return None if any(x is None for x in vals)else ''.join(vals)
    if t=='alt':
        choices=list(v[0]);rng.shuffle(choices)
        for x in choices:
            s=sample(x,alphabet,rng,ucd)
            if s is not None:return s
        return None
    if t=='rep':
        child,lo,hi=v;upper=min(hi if hi is not None else lo+3,lo+3)
        if upper<lo:return None
        vals=[sample(child,alphabet,rng,ucd)for _ in range(rng.randint(lo,upper))]
        return None if any(x is None for x in vals)else ''.join(vals)
    candidates=[c for c in alphabet if atom_hit(tree,c,ucd.category(c))]
    return rng.choice(candidates)if candidates else None
