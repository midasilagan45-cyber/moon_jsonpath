#!/usr/bin/env python3
"""Independent RFC 9535 scalar names, escapes, canonical paths and error positions."""
import json,random
from pathlib import Path
E=Path(__file__).resolve().parents[1]
rng=random.Random(9535122502)
q=lambda v:json.dumps(v,ensure_ascii=False,separators=(',',':')).replace(chr(0x2028),'\\u2028').replace(chr(0x2029),'\\u2029').replace(chr(0x85),'\\u0085')
esc={'\b':r'\b','\f':r'\f','\n':r'\n','\r':r'\r','\t':r'\t',"'":r"\'","\\":r'\\'}
def canonical(key):
    return "$['"+''.join(esc.get(ch,r'\u%04x'%ord(ch) if ord(ch)<32 else ch) for ch in key)+"']"
def encoded(key,quote,force_ascii,style):
    parts=[]
    for c in key:
        cp=ord(c)
        if c==quote or c=="\\":
            parts.append("\\"+c)
        elif cp<32 or (force_ascii and cp>=128) or (style and rng.random()<.2):
            if cp>0xffff:
                x=cp-65536;parts.append(r"\u%04X\u%04x"%(0xd800+(x>>10),0xdc00+(x&1023)))
            else:parts.append(r"\u%04x"%cp)
        elif c=="/" and style:
            parts.append(r"\/")
        else:parts.append(c)
    return "$["+quote+''.join(parts)+quote+"]"
good=[]
pool=['a','z','A','0','1','_',' ','.',"'",'"','\\','/']+list(map(chr,[0,1,8,9,10,12,13,31,0x7f,0x80,0x85,0x301,0x2028,0x2029,0xd7ff,0xe000,0xffff,0x10000,0x103ff,0x10400,0x1f642,0x10ffff]))
for n in [0,1,2,7,8,15,16,31,32,63,64,65,127,128,129,255,256,257]:
    for base,tail in [('a','z'),('中','한'),('🙂','𐀀'),('a🙂','\x1f'),('a','\\'),('中',"'"),('🙂','"')]:
        key=base*n+tail; quote="'" if rng.randrange(2)==0 else '"'
        query=encoded(key,quote,(n%2==0),n%3==0)
        good.append((query,key))
for _ in range(100):
    key=''.join(rng.choices(pool,k=rng.randrange(0,60)))
    good.append((encoded(key,rng.choice(["'",'"']),rng.choice([False,True]),True),key))
# Dotted identifier grammar, not host-language identifier rules (including
# allowed non-ASCII Unicode scalars and ASCII-digit tail).
for k in ['_','a1','Z0','中文12','🙂0','\u0080A','\ud7ff','\ue000','\U0010ffff','👩\u200d💻','\u2028','é','e\u0301','名字123','A'*120,'中'*120,'🙂'*120,'A'*127+'🙂'+'z'*126]:
    good.append(('$.'+k,k))
bad=[]
for n in [0,1,15,16,31,32,63,64,65,127,128,129,512,1024]:
    for base in ('a','🙂','中','a🙂'):
        key=base*n
        # Expected offsets are positions in the query's Unicode scalar text,
        # not UTF-16 lengths or UTF-8 byte counts. All syntax before actual
        # control/escape is independently constructed.
        stem="$['"+key
        bad.append((stem+"\\q']",len(stem),"invalid escape sequence '\\q'"))
        bad.append((stem+"\x1f']",len(stem),"unescaped control character in string literal"))
        bad.append((stem+"\\u12G4']",len(stem)+4,"invalid hex digit in \\u escape"))
        bad.append((stem+"\\uDC00']",len(stem),"unpaired low surrogate in string literal"))
        bad.append((stem+"\\uD800x']",len(stem),"unpaired high surrogate in string literal"))
        bad.append((stem+"\\uD800\\u0041']",len(stem),"invalid low surrogate in string literal"))
        bad.append((stem,2,"unterminated string literal"))
        bad.append((stem+"']#",len(stem)+2,"unexpected character '#'"))
        bad.append(("$."+('A'+key)+"#",len('$.A'+key),"unexpected character '#'"))
        bad.append((stem+"\\u12",len(stem),"unterminated \\u escape"))
        bad.append((stem+"\\",len(stem),"unterminated escape"))
lines=['///|','fn span_oracle_good(query : String, key : String, path : String) -> Unit raise Error {',
       '  let doc : Json = Json::object(Map([(key,Json::number(7))]))','  let compiled = @jsonpath.parse(query)',
       '  assert_eq(compiled.eval_values(doc),[Json::number(7)])','  assert_eq(compiled.eval_paths(doc),[path])',
       '  assert_eq(@jsonpath.query_values(path,doc),[Json::number(7)])','}','',
       '///|','fn span_oracle_bad(query : String, pos : Int, message : String) -> Unit raise Error {',
       '  let verdict = try { ignore(@jsonpath.parse(query)); None } catch { e => Some(e) }',
       '  assert_eq(verdict,Some(@jsonpath.JsonPathError::LexError(pos,message)))','}','']
for i,(query,key) in enumerate(good):
 lines+=['///|',f'test "lexer span independent positive {i:03d}" {{',
         '  span_oracle_good('+','.join(map(q,[query,key,canonical(key)]))+')','}','']
for i,(query,pos,msg) in enumerate(bad):
 lines+=['///|',f'test "lexer span independent negative {i:03d}" {{',
         '  span_oracle_bad('+q(query)+','+str(pos)+','+q(msg)+')','}','']
source='\n'.join(lines)
destination=E/'generated_lexer_span_holdout_test.mbt'
destination.write_text(source,encoding='utf-8')
print(len(good),'positive and',len(bad),'negative independent scalar cases')
