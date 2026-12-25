#!/usr/bin/env python3
"""Frozen near-neighbour corpus, independent raw grammar oracle. All labels
are generated from grammar_reference before any MoonBit execution.
"""
from grammar_reference import *

def doc():
    rows=[]
    for i,v in enumerate([[None,2,3],[1],[0,5],[],[3,4,5]]):
        rows.append({'id':i,'vals':v,'matrix':[v,[i,0]],'tag':['A','AA','🙂','x','AA'][i],
                     'label':['A\'"\\/🙂\n','x','中🙂','é','e\u0301'][i],
                     'true':i%2==0,'false':None,'null':'x','é':i,'e\u0301':-i,
                     'a\u0085':i,'\u0080':i,'\u007f':i,'\ufeff':i,'🙂':i,
                     'q\'"\\/\x00':i,'line\n':i,'nested':{'vals':[i,0]}})
        if i!=1:rows[-1]['flag']=None if i==2 else (i%2==0)
    return {'rows':rows,'cap':2,'a\u0085':99,'\u0080':'c1','\u007f':'del','\ufeff':'bom','true':'keyword','false':0,'null':None,'🙂':7}
DOC=doc()
# These are freshly composed mixtures: quote-delimeter collisions, selector
# separators nested inside typed calls, root/current context and keywords.
TEMPLATES=[
 "$ .rows[?gate(null(@.id),false(!true(@.vals[ 0 ])),true(@.vals[ 0 ])),-1]['id','id']",
 "$['rows'][?gate(value(@.vals[0]),@.id==0||@.id==2,pick(@.flag,@.vals[0],@.vals[-1]))].id",
 "$..rows[?false(!true(@.vals[ : : -1 , 0 ]))&&@.id>=-0E+08].id",
 "$[ 'rows' ][?idlogic(!(@.id<1)&&(!@.missing||yes()))].vals[ -1,0,::-2 ]",
 "$ .rows[?null(@.true)==true && null(@['false'])==null].id",
 "$['rows'][?length(@['label'])>=1 && (zero_v()==-0.00E+3 || x_0()==1)].id",
 "$['rows'][?count(idnodes(@.matrix[ 0 , -1 ][ : : -1 ]))>=2].vals[ 0 , -1 ]",
 "$ .rows[?value(pick(yes(),@.vals[0],@.vals[-1]))==null || value(@.vals[0,0])==@.absent].id",
 "$..rows[?@['é']!=@['e\\u0301'] && true(@['a\\u0085'])].id",
 "$['rows'][?@['q\\\'\"\\\\\\/\\u0000']>=0 && length(@['label'])>0]['line\\n']",
 "$['rows'][?@['\\uD83D\\uDE42']==@.🙂 && @.a\u0085>=0]['\\u007f','\\u0080','\\uFEFF']",
 "$ .rows[?null(@.id)>=1.0e-00&&@.id<=9.007199254740991e15].id",
 "$['rows'][?@.vals[0]==-0 || @.vals[-1]==+1]", # replaced below: plus on literal is intentionally invalid
 "$ .rows[?gate(@.id, true(@.vals[0]) && !false(yes()), pick(false(!@), @.vals[0], @.vals[-1]))].id",
 "$['rows'][?length(value(@.vals[0]))==@.missing || count(@..vals[0])>1].id",
 "$['rows'][?@.id<$.cap && @.vals[ -1 ]].id", # replace invalid spaces in comparable only; here test is general, valid
 "$['rows'][?match(@.tag,'[A-Z]+') && search(@.tag,'A+')].id",
 "$['rows'][?search(@.label,'🙂') || match(@.tag,'x')].id",
 "$['rows'][?length(@['label'])>=1 && count(@.vals[-9007199254740991 : 9007199254740991 : 9007199254740991])>=0].id",
 "$['rows'][?true(@.nested..vals[0,0]) && !false(true(@.vals[*]))].id",
 "$['rows'][?gate(null(false),yes(),true(@.id))].id",
 "$['rows'][?gate(null(null),false(false(!@)),idnodes(@.id))].id",
 "$['rows'][?@.id==$.cap || @.id==zero_v()][ 'id', 'label' ]",
 "$['rows'][?idlogic((@.id==1||@.id==2)&&!(value(true(@.vals[0]))==null))].id",
 "$['rows'][?gate(@.id, @.id<3 && (@.vals[0] || !@.absent), true(@.id))].vals[ : 2 : 0 , 0 ]",
 "$['rows'][?count(@.vals[ : : -1 ])==length(@.vals) && length(@ ['tag'])>=1]['true','false','null']",
 "$['rows'][?@['line\\n']==@.id && @ ['🙂'] == @.id].id",
 "$[ 'a\\u0085', 'true', 'false', 'null', '\\uD83D\\uDE42', '\\u007F', '\\uFEFF' ]",
 "$ .\u0080",
 "$ .\ufeff",
]
TEMPLATES[12]="$['rows'][?@.vals[0]==-0 || @.vals[-1]==1e+0].id"
# Manually reasoned exact boundaries. These are in mixed contexts, not the
# small individual CTS cases. The labels also independently guard our parser.
MANUAL=[
 (True,"$ .rows[? length(@ ['label']) == 1 || count(@.vals[ 0 ]) == 1].id",'segment versus singular bracket space'),
 (False,"$ .rows[? length(@ [ 'label']) == 1 || count(@.vals[ 0 ]) == 1].id",'internal singular bracket blank'),
 (False,"$ .rows[? length(@ ['label' ]) == 1 || count(@.vals[ 0 ]) == 1].id",'internal singular bracket blank'),
 (True,"$ .rows[? value(@ [ 'label' ]) == 'x' || count(@.vals[ 0 ]) == 1].id",'general node query bracket space'),
 (False,"$ .rows[? value (@ [ 'label' ]) == 'x' || count(@.vals[ 0 ]) == 1].id",'function adjacency'),
 (True,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), true(@.id))].id",'keyword functions'),
 (False,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), True(@.id))].id",'function-name case'),
 (False,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), true (@.id))].id",'function-name adjacency'),
 (False,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), true(@.id),)].id",'extra comma in function'),
 (True,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), true(@.id)), -1]['id']",'comma after complete filter'),
 (False,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), true(@.id)), -1,]['id']",'extra comma in selector'),
 (True,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), true(@.id)), -1]['q\\u0027\"\\\\/\\u0000']",'escaped opposite quote via unicode'),
 (False,"$ .rows[? gate(null(@.id), false(!true(@.vals[0])), true(@.id)), -1]['q\\u0027\\\"\\\\/\\u0000']",'invalid opposite-delimiter escape'),
 (True,"$ .rows[? @.id >= -0.0e+00 && @.id < 2 ][ -1,0, : : -1 ]",'numeric comparison versus integer selector'),
 (False,"$ .rows[? @.id >= -0.0e+00 && @.id < 2 ][ -0,0, : : -1 ]",'negative zero not selector'),
 (False,"$ .rows[? @.id >= -0.0e+00 && @.id < 2 ][ -1,0e0, : : -1 ]",'exponent not integer selector'),
 (False,"$ .rows[? @.id >= -0.0e+00 && @.id < 2 ][ -1,0, : : -0 ]",'negative zero not step'),
 (True,"$ .rows[? @.id >= -0.0e+00 && @.id < 2 ][ -1,0, : : 0 ]",'zero step legal, empty slice'),
 (False,"$ .rows[? @.id >= -0.0e+00 && @.id < 2 ][ -1,0, : : 9007199254740992 ]",'selection outside interoperable integer range'),
 (True,"$ .rows[? @.id >= -0.0e+00 && @.id < 2 ][ -1,0, : : 9007199254740991 ]",'maximum interoperable step'),
 (True,"$ .rows[? @.id>=1 && @.id<3 ].a\u0085",'U+0085 valid name scalar'),
 (False,"$ .rows[? @.id>=1 && @.id<3 ] . a\u0085",'forbidden ASCII blank after dot'),
 (True,"$ .rows[? @.id>=1 && @.id<3 ].\ufeff",'U+FEFF is scalar name, not whitespace'),
 (False,"$ .rows[? @.id>=1 && @.id<3 ]\ufeff.a\u0085",'U+FEFF not inter-segment whitespace'),
 (True,"$ .rows[? @.id>=1 && @.id<3 ]['\\u007f']",'DEL permitted quoted'),
 (False,"$ .rows[? @.id>=1 && @.id<3 ].\u007f",'DEL forbidden name shorthand'),
 (True,"$ .rows[? @.id>=1 && @.id<3 ]..['vals']",'adjacent descendant bracket'),
 (False,"$ .rows[? @.id>=1 && @.id<3 ].. ['vals']",'blank after descendant dots'),
 (False,"$ .rows[? @.id>=1 && @.id<3 ]. .['vals']",'split descendant dot'),
 (False,"$ .rows[? @.id> =1 && @.id<3 ].id",'split comparison operator'),
 (False,"$ .rows[? @.id>=1 & & @.id<3 ].id",'split logical operator'),
 (True,"$ .rows[? ! ( @.id<1 || @.id>=3 ) ].id",'allowed not/group whitespace'),
 (False,"$ .rows[? !!(@.id<1 || @.id>=3) ].id",'bare double not prohibited'),
 (True,"$ .rows[? !(!(@.id<1 || @.id>=3)) ].id",'nested not with groups'),
 (False,"$ .rows[? ((@.id))==1 ].id",'parenthesized comparable not allowed'),
 (False,"$ .rows[? @.id==1==1 ].id",'chained comparison not allowed'),
 (True,"$ .rows[? gate(value(true(@.vals[0])),true(@.id),true(@.id)) ].id",'explicit nodes to value and implicit nodes to logical'),
 (False,"$ .rows[? gate(true(@.vals[0]),true(@.id),true(@.id)) ].id",'nodes cannot implicitly convert to value'),
 (False,"$ .rows[? gate(value(true(@.vals[0])),null(@.id),true(@.id)) ].id",'value cannot implicitly convert to logical'),
 (False,"$ .rows[? gate(value(true(@.vals[0])),true(@.id),null(@.id)) ].id",'value cannot convert to nodes'),
 (False,"$ .rows[? gate(value(true(@.vals[0])),true(@.id),false(true(@.id))) ].id",'logical cannot convert to nodes'),
 (True,"$ .rows[? gate(value(true(@.vals[0])),true(@.id)==true,true(@.id)) ].id",'will replace: nodes comparison invalid'),
 (False,"$ .rows[? gate(value(true(@.vals[0])),true(@.id)==true,true(@.id)) ].id",'nodes result not comparable'),
 (True,"$ .rows[? gate(value(true(@.vals[0])),value(true(@.id))==1,true(@.id)) ].id",'explicit nodes-to-value comparable'),
 (False,"$ .rows[? gate(value(true(@.vals[0])),(true),true(@.id)) ].id",'literal not logical test'),
 (True,"$ .rows[? gate(value(true(@.vals[0])),(true==true),true(@.id)) ].id",'literal comparison is logical'),
 (False,"$ .rows[? gate(value(true(@.vals[0])),true(@.id),(@.id)) ].id",'parenthesized query not NodesType argument'),
 (False,"$ .rows[? gate((value(true(@.vals[0]))),true(@.id),@.id) ].id",'parenthesized function not ValueType argument'),
 (True,"$ .rows[? gate(value(true(@.vals[0])),(true(@.id)),@.id) ].id",'parenthesized nodes result logical test'),
]
MANUAL.pop(next(i for i,x in enumerate(MANUAL)if x[2]=='will replace: nodes comparison invalid'))
# Additional direct type matrix: use three argument contexts, all evaluated
# against the same realistic document with explicit independent types.
ARG=[('null(@.id)','V'),('true(@.id)','N'),('false(!@.id)','L'),('@.id','VNL'),('@.vals[*]','NL'),('@.vals[ 0 ]','NL'),('@.vals[-1]','VNL'),('0','V'),('true','V'),('null','V'),('yes()','L'),('value(true(@.vals[0]))','V'),('count(@.vals[*])','V'),('length(@.vals)','V'),('(@.id>=1)','L'),('!true(@.id)','L'),('value(@.id)==@.id','L'),('(true(@.id))','L'),('idnodes(true(@.id))','NL'),('pick(yes(),@.vals[0],@.vals[-1])','NL'),('idvalue(null(@.id))','V'),('idlogic(false(!@.id))','L')]
# Nodes-returning functions are legal in L context by existence conversion.
ARG[1]=(ARG[1][0],'NL')

def encoded_case(case):return json.dumps(case,ensure_ascii=True,separators=(',',':'))
def classify(q):
    try:ast=Parser(q).parse()
    except Fail:return False,None,None
    try:n=nodes(ast,DOC,DOC);return True,[v for v,p in n],[norm(p)for v,p in n]
    except Unmodelled:return True,None,None

def random_edit(q,r):
    # Single insertion/deletion/replacement, or one boundary mutation, not blind labels.
    edits=[' ', '\t','\r','\n','\u0085','\u00a0','\ufeff','\u007f','\x0b','.',',',':','?','!','[',']','(',')','0','-', '+','e','E','a','\\','"',"'",'&','|','=', '@','$','≤','🙂']
    j=r.randrange(len(q));kind=r.randrange(4)
    if kind==0:return q[:j]+r.choice(edits)+q[j:],('insert',j)
    if kind==1:return q[:j]+q[j+1:],('delete',j)
    if kind==2:return q[:j]+r.choice(edits)+q[j+1:],('replace',j)
    k=r.randrange(1,min(4,len(q)-j)+1);return q[:j]+q[j:j+k]+q[j:],('repeat-span',j,k)

def wrap(q,depth):
    # Insert around the sole outer predicate, with bracket/quote-aware parse of
    # its source by finding first '[?' and final delimiter before known suffix.
    # Use explicit fixed scaffold below rather than rewriting ambiguous templates.
    return "$ .rows[?"+'idlogic('*depth+q+')'*depth+"]['id','id']"

FIXTURE='''///|
fn near_registry() -> @jsonpath.FuncRegistry {
  let r = @jsonpath.FuncRegistry::default()
  for name in ["true", "idnodes"] { r.register(name,[NodesType],NodesType,fn(a){a[0]}) }
  for name in ["null", "idvalue"] { r.register(name,[ValueType],ValueType,fn(a){a[0]}) }
  r.register("idlogic",[LogicalType],LogicalType,fn(a){a[0]})
  r.register("false",[LogicalType],LogicalType,fn(a){match a[0] { Logical(b) => Logical(!b); _ => abort("typed logical") }})
  r.register("yes",[],LogicalType,fn(_){Logical(true)})
  for name in ["zero_v", "x_0"] { r.register(name,[],ValueType,fn(_){Value(Some(Json::number(0)))}) }
  r.register("gate",[ValueType,LogicalType,NodesType],LogicalType,fn(a){
    match (a[0],a[1],a[2]) { (Value(v),Logical(b),Nodes(n)) => Logical(v is Some(_) && b && n.length()==1); _ => abort("typed gate") }
  })
  r.register("pick",[LogicalType,NodesType,NodesType],NodesType,fn(a){
    match (a[0],a[1],a[2]) { (Logical(b),Nodes(l),Nodes(r)) => if b {Nodes(l)}else{Nodes(r)}; _ => abort("typed pick") }
  })
  r
}
///|
fn near_array(j : Json) -> Array[Json] {match j{Json::Array(a)=>a;_=>abort("oracle array")}}
///|
fn near_string(j : Json) -> String {match j{Json::String(s)=>s;_=>abort("oracle string")}}
///|
fn near_check(raw : String, doc : Json) -> Unit raise Error {
  let data = @json.parse(raw)
  let obj = match data {Json::Object(o)=>o;_=>abort("oracle object")}
  let q = near_string(obj["query"])
  let r = near_registry()
  let is_valid = obj["valid"] == Json::boolean(true)
  let parsed = try { Some(@jsonpath.parse(q,registry=r)) } catch { _ => None }
  if !is_valid {
    assert_true(parsed is None,msg=q)
    // The convenience API must not accept an invalid expression just because the document is empty.
    let ok = try {ignore(@jsonpath.query_values(q,Json::array([]),registry=r));true} catch { _ => false }
    assert_false(ok,msg=q)
    return
  }
  assert_true(parsed is Some(_),msg=q)
  let p = parsed.unwrap()
  let expected_values = near_array(obj["values"])
  let expected_paths = near_array(obj["paths"]).map(near_string)
  let selected = p.eval(doc,registry=r)
  assert_eq(selected.map(fn(n){n.value}),expected_values,msg=q)
  assert_eq(selected.map(fn(n){n.path.to_string()}),expected_paths,msg=q)
  assert_eq(p.eval_paths(doc,registry=r),expected_paths,msg=q)
  assert_eq(p.eval_values(doc,registry=r),expected_values,msg=q)
  assert_eq(p.eval_first(doc,registry=r),expected_values.get(0),msg=q)
  assert_eq(p.eval_exists(doc,registry=r),!expected_values.is_empty(),msg=q)
  for i in 0..<expected_paths.length(){
    let round = @jsonpath.parse(expected_paths[i])
    assert_eq(round.eval_paths(doc),[expected_paths[i]],msg=q)
    assert_eq(round.eval_values(doc),[expected_values[i]],msg=q)
  }
}
'''
def main(cts):
    official={c['selector']for c in json.load(open(cts))['tests']if 'selector'in c};seen=set();cases=[];skipped=collections.Counter()
    def add(q,group,edit=None,expected=None):
        if q in official or q in seen:skipped['duplicate including CTS']+=1;return False
        valid,values,paths=classify(q)
        if expected is not None:assert valid==expected,(q,valid,expected,group)
        if valid and values is None:skipped['valid but regex outside selected evaluator subset']+=1;return False
        # Bound corpus output to moderate samples; not a resource benchmark.
        if valid and len(paths)>150:skipped['excessive output']+=1;return False
        seen.add(q);cases.append({'id':f'{len(cases):04d}','group':group,'edit':edit,'query':q,'valid':valid,'values':values,'paths':paths});return True
    for i,q in enumerate(TEMPLATES):add(q,'base-template',i,True)
    for valid,q,reason in MANUAL:add(q,'manually-derived-boundary',reason,valid)
    for a,types in ARG:
        for t,context in [('V',(a,'yes()','@.id')),('L',('@.id',a,'@.id')),('N',('@.id','yes()',a))]:
            q="$ .rows[? gate("+','.join(context)+") ].id"
            add(q,'typed-argument-context',f'{t}:{types}',t in types)
    # Deep cache-boundary cases independently fixed before execution, including
    # syntax/typing errors inside the deeply nested argument and a valid near-neighbour.
    deep_expr=[(True,'gate(null(@.id),false(!true(@.vals[0])),true(@.id))'),
               (False,'gate(null(@.id),false(!true(@.vals[0])),true (@.id))'),
               (True,'gate(value(true(@.vals[0])),(true(@.id)),@.id)'),
               (False,'gate(true(@.vals[0]),(true(@.id)),@.id)'),
               (True,"idlogic(@.id>=-0e+00 && @.id<=2 && @.vals[ 0 ])"),
               (False,"idlogic(@.id>=-0e+00 && @.id<=2 && @.vals[-0])"),
               (True,"value(@.vals[ 0 ]) == null || @.id==1"),
               (False,"length(@ [ 'label']) == 1 || @.id==1")]
    for depth in (31,63,64,65,80):
        for valid,e in deep_expr:add(wrap(e,depth),'deep-cache-boundary',depth,valid)
    # Random edits independently partitioned; no result from the implementation
    # can influence labels or corpus inclusion. Enforce both classes and diversity.
    for label,seed in [('development',953520261225),('holdout',948520261225)]:
        r=random.Random(seed);counts={True:0,False:0};attempts=0
        while counts[True]<90 or counts[False]<110:
            attempts+=1;assert attempts<20000
            base=r.randrange(len(TEMPLATES));q,e=random_edit(TEMPLATES[base],r)
            if q in seen or q in official:continue
            v,values,_=classify(q)
            if counts[v] >= (90 if v else 110):continue
            if add(q,label,(base,*e)):counts[v]+=1
        print(label,counts,'attempts',attempts)
    raw=lambda x:json.dumps(x,ensure_ascii=True,separators=(',',':'))
    # One test per case, common document reconstructed from its exact JSON representation.
    lines=[FIXTURE,'///|','fn near_doc() -> Json raise Error {','  @json.parse('+json.dumps(raw(DOC))+')','}']
    for c in cases:
        lines += ['///|',f'test "near grammar {c["id"]} {c["group"]}" {{','  near_check('+json.dumps(raw(c))+',near_doc())','}']
    (P/'near_cases.jsonl').write_text('\n'.join(map(encoded_case,cases))+'\n')
    (P/'near_doc.json').write_text(raw(DOC)+'\n')
    (P/'near_grammar_test.mbt').write_text('\n'.join(lines)+'\n')
    stats={'total':len(cases),'valid':sum(c['valid']for c in cases),'invalid':sum(not c['valid']for c in cases),'valid_nonempty':sum(c['valid']and bool(c['paths'])for c in cases),'occurrences':sum(len(c['paths'])for c in cases if c['valid']),'group_counts':dict(collections.Counter(c['group']for c in cases)),'skipped':dict(skipped),'cts_duplicates':sum(c['query']in official for c in cases)}
    (P/'near_stats.json').write_text(json.dumps(stats,indent=2)+'\n');print(json.dumps(stats,indent=2))
if __name__=='__main__':main(sys.argv[1])
