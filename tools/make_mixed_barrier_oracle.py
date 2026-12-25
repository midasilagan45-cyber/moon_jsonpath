#!/usr/bin/env python3
"""Independent RFC 9535 multi-stage ordered-list/function-log oracle.
No MoonBit AST, evaluator, or previous solver output determines expectations.
"""
from pathlib import Path
import json,random
def q(x):return json.dumps(x,ensure_ascii=False,separators=(',',':'))
def name(s):return "'"+s.replace("\\","\\\\").replace("'","\\'")+"'"
def np(path):return '$'+''.join(f'[{p}]'if isinstance(p,int)else '['+name(p)+']'for p in path)
def children(x,path):
 if isinstance(x,list):return [(v,path+(i,))for i,v in enumerate(x)]
 if isinstance(x,dict):return [(v,path+(k,))for k,v in x.items()]
 return []
def descend(x,path):
 yield x,path
 for v,p in children(x,path):yield from descend(v,p)
def singular(v,key):
 return v if key is None else v.get(key) if isinstance(v,dict) else None
def predicate(p,v,root,log):
 tag,*a=p
 if tag=='mark':
  label,key=a;n=singular(v,key)
  valid=isinstance(n,int) and not isinstance(n,bool)
  log.append(label+':'+str(n)if valid else label+':missing')
  return valid and (n%3!=1 if label=='A'else n%2==0)
 if tag=='capture':
  relative,seq=a
  nodes=run(seq,v if relative else root,root,log)
  log.append('C:'+'|'.join(np(path)for _,path in nodes))
  return len(nodes)>0 and len(nodes)%4!=3
 if tag=='exists':
  relative,seq=a;return bool(run(seq,v if relative else root,root,log))
 if tag=='not':return not predicate(a[0],v,root,log)
 if tag=='and':return all(predicate(x,v,root,log)for x in a[0])
 if tag=='or':return any(predicate(x,v,root,log)for x in a[0])
 if tag=='ident':return predicate(a[0],v,root,log)
 raise ValueError(p)
def select(sel,v,path,root,log):
 tag,*a=sel
 if tag=='name':
  k=a[0]
  return [(v[k],path+(k,))]if isinstance(v,dict)and k in v else []
 if tag=='index':
  k=a[0]
  if isinstance(v,list):
   if k<0:k+=len(v)
   if 0<=k<len(v):return [(v[k],path+(k,))]
  return []
 if tag=='wild':return children(v,path)
 if tag=='slice':
  if not isinstance(v,list)or a[2]==0:return []
  return [(v[i],path+(i,))for i in range(*slice(*a).indices(len(v)))]
 if tag=='filter':return [(x,p)for x,p in children(v,path)if predicate(a[0],x,root,log)]
 raise ValueError(sel)
def run(seq,base,root,log):
 curr=[(base,())]
 for deep,sels in seq:
  nxt=[]
  for val,path in curr:
   for v,p in descend(val,path) if deep else [(val,path)]:
    for s in sels:nxt+=select(s,v,p,root,log)
  curr=nxt
 return curr
def query(seq,relative=False):return ('@'if relative else '$')+''.join(('..'if deep else '')+'['+','.join(seltext(s)for s in sels)+']'for deep,sels in seq)
def seltext(s):
 tag,*a=s
 if tag=='name':return name(a[0])
 if tag=='index':return str(a[0])
 if tag=='wild':return '*'
 if tag=='slice':return ':'.join(''if x is None else str(x)for x in a)
 if tag=='filter':return '?'+predtext(a[0])
 raise ValueError(s)
def predtext(p):
 tag,*a=p
 if tag=='mark':return ('marka'if a[0]=='A'else 'markb')+'(@'+('['+name(a[1])+']'if a[1]is not None else '')+')'
 if tag=='capture':return 'capture('+query(a[1],a[0])+')'
 if tag=='exists':return query(a[1],a[0])
 if tag=='not':return '!('+predtext(a[0])+')'
 if tag=='and':return '('+'&&'.join(map(predtext,a[0]))+')'
 if tag=='or':return '('+'||'.join(map(predtext,a[0]))+')'
 if tag=='ident':return 'identity('*80+predtext(a[0])+')'*80
 raise ValueError(p)
N=lambda s:('name',s)
I=lambda i:('index',i)
W=('wild',)
S=lambda a=None,b=None,c=None:('slice',a,b,c)
F=lambda p:('filter',p)
A=('mark','A','id');B=('mark','B','id');AP=('mark','A',None);BP=('mark','B',None)
child=lambda *s:(False,s)
deep=lambda *s:(True,s)
def doc(rng):
 def payload():return [rng.randrange(18)if rng.random()<.85 else None for _ in range(rng.randrange(1,5))]
 def row():
  o={'id':rng.randrange(18),'payload':payload(),'nest':{'id':rng.randrange(18),'payload':payload()}}
  if rng.random()<.15:o.pop('id')
  return o
 def group():
  rows=[row()for _ in range(rng.randint(1,4))]
  chain={'rows':[row()for _ in range(rng.randint(1,3))]}
  for _ in range(8):chain={'step':chain}
  g={'id':rng.randrange(18),'rows':rows,'chain':chain,'a\'b':[row()]}
  if rng.random()<.12:g.pop('id')
  return g
 return {'groups':[group()for _ in range(rng.randint(2,4))],'other':{'groups':[group()]},'empty':[],'null':None}
def templates():
 nested_cap=('capture',True,(child(N('rows')),child(F(B),F(A)),child(N('payload')),child(S(None,None,-1)),child(I(0),I(-1))))
 pure_cap=('capture',True,(deep(N('id'),N('id')),))
 absolute_cap=('capture',False,(child(N('groups')),child(F(B)),child(N('id'))))
 long=[child(N('chain'))]+[child(N('step'))]*8+[child(N('rows'))]
 return [
 [child(N('groups'),N('groups')),child(F(A),F(B)),child(N('rows')),child(W,F(B)),child(N('payload')),child(S(None,None,-1)),child(F(AP),I(0),I(-1))],
 [deep(N('rows'),N('rows')),child(F(A),I(-1)),child(N('payload')),child(F(BP),S(None,None,-1)),child(I(0))],
 [deep(F(A),N('rows')),child(W,F(B)),child(N('payload')),child(F(AP),I(-1))],
 [child(N('groups')),child(F(('and',(pure_cap,A)))),child(N('rows')),child(F(B),F(A)),child(N('payload')),child(S(None,None,-1))],
 [child(N('groups')),child(F(('ident',nested_cap))),child(N('rows')),child(F(B)),child(N('payload')),child(I(0),I(-1))],
 [child(N('groups')),child(F(A))]+long+[child(F(B),F(A)),child(N('payload')),child(F(BP),I(0))],
 [child(N('groups'),N('other')),deep(F(('or',(absolute_cap,A))),N('rows')),child(F(B),W),child(N('payload')),child(S(None,None,-1))],
 [child(N('groups')),child(F(('or',(('exists',True,(child(N('rows')),child(F(B)),child(N('payload')),child(I(0)))),A)))),child(N("a'b")),child(F(B),W),child(N('payload')),child(I(0),I(0))],
 [child(N('groups')),child(F(('ident',('capture',True,tuple(long+[child(F(B)),child(N('payload')),child(S(None,None,-1))]))))),child(N('rows')),child(F(A)),child(N('payload')),child(I(0),I(-1))],
 ]
FIXTURE='''///|
fn barrier_oracle_registry(log : Array[String]) -> @jsonpath.FuncRegistry {
  let registry = @jsonpath.FuncRegistry::default()
  registry.register("marka", [@jsonpath.FuncType::ValueType], @jsonpath.FuncType::LogicalType, fn(args) {
    match args[0] {
      @jsonpath.FuncValue::Value(Some(Json::Number(n, ..))) => {
        let i = n.to_int()
        log.push("A:" + i.to_string())
        @jsonpath.FuncValue::Logical(i % 3 != 1)
      }
      _ => {
        log.push("A:missing")
        @jsonpath.FuncValue::Logical(false)
      }
    }
  })
  registry.register("markb", [@jsonpath.FuncType::ValueType], @jsonpath.FuncType::LogicalType, fn(args) {
    match args[0] {
      @jsonpath.FuncValue::Value(Some(Json::Number(n, ..))) => {
        let i = n.to_int()
        log.push("B:" + i.to_string())
        @jsonpath.FuncValue::Logical(i % 2 == 0)
      }
      _ => {
        log.push("B:missing")
        @jsonpath.FuncValue::Logical(false)
      }
    }
  })
  registry.register("capture", [@jsonpath.FuncType::NodesType], @jsonpath.FuncType::LogicalType, fn(args) {
    match args[0] {
      @jsonpath.FuncValue::Nodes(nodes) => {
        log.push("C:" + nodes.map(fn(n) { n.path.to_string() }).join("|"))
        @jsonpath.FuncValue::Logical(nodes.length() > 0 && nodes.length() % 4 != 3)
      }
      _ => @jsonpath.FuncValue::Logical(false)
    }
  })
  registry.register("identity", [@jsonpath.FuncType::LogicalType], @jsonpath.FuncType::LogicalType, fn(args) { args[0] })
  registry
}

///|
fn barrier_oracle_values(text : String) -> Array[Json] raise Error {
  match @json.parse(text) {
    Json::Array(values) => values
    _ => abort("invalid oracle values")
  }
}
'''
def generate():
 lines=[FIXTURE];sizes=[]
 for label,seed,count in [('representative',202612251305,72),('unseen',202612251306,48)]:
  rng=random.Random(seed)
  for j in range(count):
   root=doc(rng);seq=templates()[j%len(templates())]
   # Vary the suffix, duplicates and missing paths without changing callback model.
   if j%7==0:seq=seq+[child(I(0),N('missing'))]
   if j%11==0:seq=seq+[deep(I(-1),I(0))]
   log=[];out=run(seq,root,root,log);qs=query(seq)
   vals=[v for v,_ in out];paths=[np(p)for _,p in out]
   sizes.append((len(out),len(log)))
   lines+=['///|',f'test "mixed barrier independent {label} {j:03d}" {{',
      f'  let doc = @json.parse({q(q(root))})', f'  let expression = {q(qs)}',
      f'  let expected = barrier_oracle_values({q(q(vals))})',
      f'  let paths = {q(paths)}',
      f'  let calls = {q(log)}',
      '  let log : Array[String] = []','  let registry = barrier_oracle_registry(log)',
      '  let compiled = @jsonpath.parse(expression, registry~)',
      '  assert_eq(compiled.eval_paths(doc, registry~), paths)','  assert_eq(log, calls)','  log.clear()',
      '  assert_eq(compiled.eval_values(doc, registry~), expected)','  assert_eq(log, calls)','  log.clear()',
      '  assert_eq(@jsonpath.query_values(expression, doc, registry~), expected)','  assert_eq(log, calls)','  log.clear()',
      '  assert_eq(@jsonpath.query_first(expression, doc, registry~), expected.get(0))','  assert_eq(log, calls)','  log.clear()',
      '  assert_eq(@jsonpath.exists(expression, doc, registry~), !expected.is_empty())','  assert_eq(log, calls)',
      '}','']
 # MoonBit arrays require spaces optional; Python q([...]) emits valid array syntax.
 Path('generated_mixed_barrier_oracle_test.mbt').write_text('\n'.join(lines))
 print('groups=',len(sizes),'assertions=',len(sizes)*10,'results=',sum(x for x,_ in sizes),'callback_events=',sum(y for _,y in sizes),'seeds=202612251305/202612251306')
if __name__=='__main__':generate()
