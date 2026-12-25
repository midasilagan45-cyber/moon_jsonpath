#!/usr/bin/env python3
"""Independent raw-character grammar and typed reference evaluator for a selected
RFC 9535 scope; no project tokenizer/AST or engine results used. RFC Appendix A
and sections 2.1, 2.3.1--2.5, plus the existing explicit binary64 policy.
The regex evaluation branch is used only for an approved simple pattern subset.
"""
import json, re, functools, pathlib, sys, random, math, collections
sys.setrecursionlimit(10000)
P=pathlib.Path(__file__).resolve().parent
MISSING=object()
class Fail(Exception):pass
class Unmodelled(Exception):pass
# Result signature first, then parameter signatures.
SIG={'length':'VV','count':'VN','value':'VN','match':'LVV','search':'LVV',
     'true':'NN','false':'LL','null':'VV','gate':'LVLN','pick':'NLNN',
     'yes':'L','zero_v':'V','idlogic':'LL','idvalue':'VV','idnodes':'NN','x_0':'V'}
STANDARD={k:SIG[k] for k in ('length','count','value','match','search')}
NUM=re.compile(r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?')
INT=re.compile(r'(?:0|-?[1-9][0-9]*)')
FN=re.compile(r'[a-z][a-z_0-9]*')
HEX=re.compile(r'[0-9a-fA-F]{4}')
B=' \t\r\n'
CMPS=('==','!=','<=','>=','<','>')
def namefirst(c):
    o=ord(c);return c=='_'or 'a'<=c<='z'or 'A'<=c<='Z'or 0x80<=o<=0xd7ff or 0xe000<=o<=0x10ffff
def namechar(c):return namefirst(c)or '0'<=c<='9'
def memo(fn):
    @functools.wraps(fn)
    def wrap(self,*a):
        key=(fn.__name__,self.i,a)
        if key in self.memo:
            result=self.memo[key]
            if result is None:raise Fail(key)
            value,self.i=result;return value
        i=self.i
        try:val=fn(self,*a)
        except Fail:
            self.memo[key]=None;self.i=i;raise
        self.memo[key]=(val,self.i);return val
    return wrap
class Parser:
    def __init__(self,text,sig=SIG):self.s=text;self.i=0;self.sig=sig;self.memo={}
    def eat(self,t):
        if not self.s.startswith(t,self.i):raise Fail((self.i,t))
        self.i+=len(t);return t
    def ws(self):
        while self.i<len(self.s)and self.s[self.i]in B:self.i+=1
    def alt(self,*functions):
        for f in functions:
            pos=self.i
            try:return f()
            except Fail:self.i=pos
        raise Fail((self.i,'alternatives'))
    def regex(self,r):
        m=r.match(self.s,self.i)
        if m is None:raise Fail((self.i,'regex'))
        self.i=m.end();return m.group()
    def peek(self):return self.s[self.i:self.i+1]
    def starts(self,t):return self.s.startswith(t,self.i)
    def shorthand(self):
        start=self.i;c=self.peek()
        if not c or not namefirst(c):raise Fail((self.i,'name'))
        self.i+=1
        while self.peek()and namechar(self.peek()):self.i+=1
        return self.s[start:self.i]
    def string(self):
        delim=self.peek()
        if delim not in ('"',"'"):raise Fail((self.i,'quote'))
        self.i+=1;out=[]
        esc={'b':'\b','f':'\f','n':'\n','r':'\r','t':'\t','/':'/','\\':'\\',delim:delim}
        while self.i<len(self.s):
            c=self.peek();self.i+=1
            if c==delim:return ''.join(out)
            if c=='\\':
                ch=self.peek()
                if not ch:raise Fail((self.i,'escape'))
                self.i+=1
                if ch in esc:out.append(esc[ch]);continue
                if ch!='u':raise Fail((self.i,'bad escape'))
                cp=int(self.regex(HEX),16)
                if 0xd800<=cp<=0xdbff:
                    self.eat('\\u');lo=int(self.regex(HEX),16)
                    if not 0xdc00<=lo<=0xdfff:raise Fail((self.i,'bad surrogate pair'))
                    cp=0x10000+((cp-0xd800)<<10)+(lo-0xdc00)
                elif 0xdc00<=cp<=0xdfff:raise Fail((self.i,'low surrogate'))
                out.append(chr(cp));continue
            cp=ord(c)
            if cp<32 or 0xd800<=cp<=0xdfff:raise Fail((self.i,'invalid scalar'))
            out.append(c)
        raise Fail((self.i,'unterminated string'))
    def integer(self):
        t=self.regex(INT)
        # Distinguish integer-only selector context from numeric literal syntax.
        if self.peek()and '0'<=self.peek()<='9':raise Fail((self.i,'leading zero'))
        try:x=int(t)
        except ValueError:raise Fail((self.i,'integer range'))
        if abs(x)>9007199254740991:raise Fail((self.i,'integer range'))
        return x
    def literal(self):
        if self.peek()in ('"',"'"):return ('lit',self.string())
        for word,val in [('true',True),('false',False),('null',None)]:
            if self.starts(word):self.eat(word);return ('lit',val)
        n=self.regex(NUM)
        # This bounded near-neighbour corpus does not rely on enormous-coefficient semantics.
        return ('lit',float(n))
    def parse_index(self):return ('i',self.integer())
    def slice(self):
        pos=self.i
        try:a=self.integer();self.ws()
        except Fail:self.i=pos;a=None
        self.eat(':');self.ws();pos=self.i
        try:b=self.integer();self.ws()
        except Fail:self.i=pos;b=None
        c=None
        if self.starts(':'):
            self.eat(':');self.ws();pos=self.i
            try:c=self.integer()
            except Fail:self.i=pos
        return ('s',a,b,c)
    def selector(self):
        if self.peek()in ('"',"'"):return ('n',self.string())
        if self.starts('*'):self.eat('*');return ('w',)
        if self.starts('?'):self.eat('?');self.ws();return ('f',self.expr())
        return self.alt(self.slice,self.parse_index)
    def segment(self,singular):
        d=False
        if self.starts('..'):
            if singular:raise Fail((self.i,'desc not singular'))
            self.eat('..');d=True
        elif self.starts('.'):
            self.eat('.')
            if not singular and self.starts('*'):self.eat('*');return (False,(('w',),))
            return (False,(('n',self.shorthand()),))
        if self.starts('['):
            self.eat('[')
            if singular:
                s=('n',self.string())if self.peek()in ('"',"'")else self.parse_index()
                self.eat(']');return (False,(s,))
            self.ws();sels=[self.selector()];self.ws()
            while self.starts(','):
                self.eat(',');self.ws();sels.append(self.selector());self.ws()
            self.eat(']');return(d,tuple(sels))
        if d:
            if self.starts('*'):self.eat('*');return (True,(('w',),))
            return (True,(('n',self.shorthand()),))
        raise Fail((self.i,'segment'))
    @memo
    def query(self,singular):
        c=self.peek()
        if c not in ('@','$'):raise Fail((self.i,'root/current'))
        self.i+=1;segs=[]
        while True:
            pos=self.i;self.ws()
            if not self.peek()in ('[','.'):self.i=pos;break
            # A segment-looking token must be parsed successfully. For singular
            # query attempts, this rejects a non-singular suffix rather than
            # allowing a parsed prefix to masquerade as a complete argument.
            segs.append(self.segment(singular))
        return ('q',c=='@',tuple(segs))
    @memo
    def function(self):
        name=self.regex(FN);self.eat('(');self.ws()
        if name not in self.sig:raise Fail((self.i,'unknown function'))
        sig=self.sig[name];args=[]
        for j,t in enumerate(sig[1:]):
            if j:self.eat(',');self.ws()
            args.append(self.argument(t));self.ws()
        self.eat(')');return ('call',name,tuple(args),sig[0])
    def as_fn(self,allowed):
        f=self.function()
        if f[3]not in allowed:raise Fail((self.i,'function type'))
        return f
    def argument(self,t):
        if t=='L':return self.expr()
        if t=='N':return self.alt(lambda:self.query(False),lambda:self.as_fn('N'))
        if t=='V':return self.comparable()
        raise Fail((self.i,'type'))
    @memo
    def comparable(self):return self.alt(lambda:self.query(True),lambda:self.as_fn('V'),self.literal)
    def cmp_expr(self):
        left=self.comparable();self.ws()
        op=next((x for x in CMPS if self.starts(x)),None)
        if op is None:raise Fail((self.i,'comparison'))
        self.eat(op);self.ws();right=self.comparable()
        return ('cmp',left,op,right)
    def test_expr(self):return self.alt(lambda:self.query(False),lambda:self.as_fn('LN'))
    def paren(self):
        self.eat('(');self.ws();e=self.expr();self.ws();self.eat(')');return e
    @memo
    def basic(self):
        if self.starts('!'):
            self.eat('!');self.ws();return ('not',self.alt(self.paren,self.test_expr))
        return self.alt(self.paren,self.cmp_expr,self.test_expr)
    def binary(self,term,op,tag):
        items=[term()]
        while True:
            pos=self.i;self.ws()
            if not self.starts(op):self.i=pos;break
            self.eat(op);self.ws();items.append(term())
        return items[0]if len(items)==1 else (tag,tuple(items))
    @memo
    def conj(self):return self.binary(self.basic,'&&','and')
    @memo
    def expr(self):return self.binary(self.conj,'||','or')
    def parse(self):
        if not self.starts('$'):raise Fail((self.i,'top root'))
        q=self.query(False)
        if self.i!=len(self.s):raise Fail((self.i,'trailing'))
        return q

def children(v,p):
    if type(v)==list:return [(x,p+(i,)) for i,x in enumerate(v)]
    if type(v)==dict:return [(x,p+(k,)) for k,x in v.items()]
    return []
def descend(v,p):
    yield v,p
    for x,q in children(v,p):yield from descend(x,q)
def eq(a,b):
    if a is MISSING or b is MISSING:return a is b
    if type(a)in (int,float)and type(b)in (int,float):return float(a)==float(b)
    if type(a)!=type(b):return False
    if type(a)==list:return len(a)==len(b)and all(eq(x,y)for x,y in zip(a,b))
    if type(a)==dict:return a.keys()==b.keys()and all(eq(a[k],b[k])for k in a)
    return a==b
def lt(a,b):
    if type(a)in (int,float)and type(b)in (int,float):return float(a)<float(b)
    return type(a)==type(b)==str and a<b
def cmp(a,b,o):
    if o=='==':return eq(a,b)
    if o=='!=':return not eq(a,b)
    if o=='<':return lt(a,b)
    if o=='<=':return lt(a,b)or eq(a,b)
    if o=='>':return lt(b,a)
    if o=='>=':return lt(b,a)or eq(a,b)
    raise Unmodelled(o)
def choose_value(nodes):return nodes[0][0]if len(nodes)==1 else MISSING
def select(s,v,p,root):
    kind,*a=s
    if kind=='n':return [(v[a[0]],p+(a[0],))]if type(v)==dict and a[0]in v else []
    if kind=='i':
        if type(v)!=list:return []
        k=a[0]+len(v)if a[0]<0 else a[0];return [(v[k],p+(k,))]if 0<=k<len(v)else []
    if kind=='w':return children(v,p)
    if kind=='s':return [(v[i],p+(i,))for i in range(*slice(*a).indices(len(v)))]if type(v)==list and a[2]!=0 else []
    if kind=='f':return [(x,q)for x,q in children(v,p)if evaluate(a[0],x,root,'L')]
    raise Unmodelled(s)
def nodes(q,current,root):
    _,rel,segs=q;result=[(current if rel else root,())]
    for d,ss in segs:
        out=[]
        for v,p in result:
            for w,k in (descend(v,p)if d else [(v,p)]):
                for s in ss:out.extend(select(s,w,k,root))
        result=out
    return result
SAFE_REGEX={'A+','[A-Z]+','x','🙂','中🙂','[0-9]+','a{2,3}',''}
def evaluate(e,current,root,typ):
    tag,*args=e
    if tag=='lit':assert typ=='V';return args[0]
    if tag=='q':
        n=nodes(e,current,root)
        return n if typ=='N' else bool(n)if typ=='L'else choose_value(n)
    if tag=='and':return all(evaluate(x,current,root,'L')for x in args[0])
    if tag=='or':return any(evaluate(x,current,root,'L')for x in args[0])
    if tag=='not':return not evaluate(args[0],current,root,'L')
    if tag=='cmp':return cmp(evaluate(args[0],current,root,'V'),evaluate(args[2],current,root,'V'),args[1])
    if tag=='call':
        name,aa,ret=args;v=[evaluate(x,current,root,t)for x,t in zip(aa,SIG[name][1:])]
        if name in ('idvalue','idnodes','idlogic','true','null'):res=v[0]
        elif name=='false':res=not v[0]
        elif name=='yes':res=True
        elif name in ('zero_v','x_0'):res=0
        elif name=='length':res=len(v[0])if type(v[0])in (str,list,dict)else MISSING
        elif name=='count':res=len(v[0])
        elif name=='value':res=choose_value(v[0])
        elif name=='gate':res=v[0]is not MISSING and v[1] and len(v[2])==1
        elif name=='pick':res=v[1]if v[0]else v[2]
        elif name in ('match','search'):
            a,b=v
            if type(a)!=str or type(b)!=str:res=False
            elif b not in SAFE_REGEX:raise Unmodelled('regex outside explicit subset')
            else:res=bool((re.fullmatch if name=='match'else re.search)(b,a))
        else:raise Unmodelled(name)
        return bool(res)if ret=='N'and typ=='L'else res
    raise Unmodelled(e)
ESC={'\b':r'\b','\f':r'\f','\n':r'\n','\r':r'\r','\t':r'\t',"'":r"\'",'\\':r'\\'}
def norm(path):
    def one(k):
        if type(k)==int:return '['+str(k)+']'
        return "['"+''.join(ESC.get(c,('\\u%04x'%ord(c))if ord(c)<32 else c)for c in k)+"']"
    return '$'+''.join(map(one,path))

def check_cts(path):
    """Reference sanity check against pinned official classification only.
    New corpus does not reproduce CTS cases or derive expected labels from them."""
    source=json.load(open(path));cases=source['tests']if isinstance(source,dict)else source
    mismatch=[]
    for j,c in enumerate(cases):
        sel=c.get('selector');bad=c.get('invalid_selector',False)
        if not isinstance(sel,str):continue
        try:Parser(sel,STANDARD).parse();valid=True
        except Fail:valid=False
        if valid==bad:mismatch.append({'id':j,'name':c.get('name'),'selector':sel,'cts_invalid':bad,'reference_valid':valid})
    print('reference-vs-CTS',len(cases),len(mismatch));print(json.dumps(mismatch,ensure_ascii=False,indent=2))
if __name__=='__main__':check_cts(sys.argv[1])
