#!/usr/bin/env python3
"""New language-combination corpus: directed scalar/complement/nullable
patterns, exhaustive finite texts, constructive witnesses, and independent
raw grammar near-neighbour mutation partitions. Frozen before engine runs.
"""
from regex_language_reference import *
from collections import Counter
# Each directed case chooses a small alphabet for true exhaustive bounded texts.
DIRECTED=[
 (r'(^|$){1,2}[\p{Lu}\P{L}]($|^){0,1}', ['^','$','A','🙂']),
 ('(^$|){0,3}(🙂|\\p{Lo}){1,2}(\\^|$)',['^','$','🙂','中']),
 (r'(\P{L}|\p{L}){2,2}', ['A','\r','🙂','\x00']),
 (r'[^\P{L}\P{N}]{0,2}', ['A','1','🙂','\r']),
 (r'[^\P{L}\P{N}]+$', ['$','A','1','🙂']),
 (r'[^\P{L}\p{Lu}]{1,2}', ['A','a','𐐨','𝟎']),
 (r'[\P{L}\P{N}]{1,2}.?', ['\r','\n','\u0085','🙂']),
 (r'[^a-z\p{M}\P{N}]{1,2}^', ['^','a','1','𝟎']),
 (r'([\p{Lu}\p{Ll}\p{Lt}\p{Lm}\p{Lo}\p{Nd}\P{M}\P{N}]){1,2}$', ['A','\u0301','🙂','$']),
 (r'([^\P{C}]|\p{So}){1,2}', ['\x00','\u0378','🙂','A']),
 ('([\x00-\x1f]|\\p{Zl}|\\p{Zp}){0,2}$', ['\x00','\n','\u2028','$']),
 ('([\uD7FF-\uE000]|[\U00010000-\U00010005]){1,2}^', ['\uD7FF','\uE000','\U00010000','^']),
 ('[\uFFFF-\U00010000]{1,2}[$^]', ['\uffff','\U00010000','\ufffe','$']),
 ('[^\U0010FFFE-\U0010FFFF]{1,2}(\U0010FFFF|)', ['\U0010FFFF','\U0010FFFE','\U0010FFFD','x']),
 (r'(\p{Cn}|\p{Co}){1,2}[$^]', ['\u0378','\U000F0000','\U0010FFFF','$']),
 (r'([-\p{N}]|[\p{M}-]){2,3}', ['-','𝟎','\u0301','a']),
 (r'([\-\^$]|\p{Pc}){0,2}(\p{Z}|.)', ['^','$','_','\u2029']),
 (r'([^^]|[^\^]){1,2}$', ['^','$','🙂','\n']),
 (r'[^-^]{0,2}^', ['^','-','a','🙂']),
 (r'([--]|[-]|[\-]){1,2}$', ['-','$','^','🙂']),
 (r'([\p{So}\p{Sk}\p{Sm}\p{Sc}\p{Cc}\p{Cf}\p{Cn}\p{Co}]|[\p{Mn}\p{Mc}\p{Me}]){1,2}', ['🙂','\u0301','\u200d','A']),
 (r'((\p{L}|){0,2}\p{M}?){1,3}$', ['a','𐐀','\u0301','$']),
 (r'((a|){0,0}|\p{Nd}{0}){2,}', ['a','1','🙂','$']),
 (r'((a?){2,3}|(\p{L}?){0,1}){0,3}', ['a','A','𐐀','🙂']),
 ('((🙂|𐐀){0,2}|){2,4}[-$]', ['🙂','𐐀','-','$']),
 (r'([\p{Nd}a-z\p{Ll}\p{Lu}\p{M}\p{S}\p{P}\p{Z}\p{C}]|.){1,2}^', ['\r','A','🙂','^']),
 (r'(\p{L}{0,2}\P{L}{0,1}){0001,0003}$', ['a','𐐀','🙂','$']),
 (r'(\n|.){2,3}$', ['\n','\r','\u0085','$']),
 (r'(\r\n|[\r\n]){1,2}^', ['\r','\n','\u2028','^']),
 (r'($|^|[^\P{Z}]){2,4}', ['$','^','\u2028','a']),
 (r'(^|\^)([$]|$)(\p{Lo}|())*', ['^','$','中','🙂']),
 (r'([^\P{So}]){1,2}(\p{Cf}|){0,2}', ['🙂','\u200d','A','\x00']),
 (r'([\P{C}\p{Cc}\p{Cf}\p{Co}\p{Cn}\p{Nd}\p{L}\p{M}]){2,3}', ['\x00','\u0378','\u200d','🙂']),
 # Raw/Indexed/Bits boundaries: 7/8/9+ items, repeated overlapping ranges,
 # astral code-unit boundaries, class cache reuse, same set variants.
 ('([🙂-🙃🙂🙃🙂🙃🙂🙃]){1,2}$', ['🙂','🙃','🙄','$']),
 ('([🙂-🙃🙂🙃🙂🙃🙂🙃🙂]){1,2}$', ['🙂','🙃','🙄','$']),
 ('([🙂-🙃🙂🙃🙂🙃🙂🙃🙂🙃]){1,2}$', ['🙂','🙃','🙄','$']),
 ('([^🙂-🙃🙂🙃🙂🙃🙂🙃🙂🙃]){1,2}$', ['🙂','🙃','🙄','$']),
 ('([A-CB-ED-FEFGHIA-H]){1,2}^', ['A','I','J','^']),
 ('([^A-CB-ED-FEFGHIA-H]){1,2}^', ['A','I','J','^']),
 ('([A-Z𝟎-𝟗𐐀-𐐧🙂-🙃\u0378\u0085\u2028\uD7FF-\uE000\U0010FFFF]){0,3}^', ['𐐀','𝟎','🙂','^']),
 ('([^A-Z𝟎-𝟗𐐀-𐐧🙂-🙃\u0378\u0085\u2028\uD7FF-\uE000\U0010FFFF]){0,3}^', ['𐐀','𝟎','🙂','^']),
]
# Fresh invalid near-neighbours with explicit grammar rule reasoning. Prefixes
# intentionally combine valid constructs around malformed content.
INVALID=[
 (r'(^|$)\$(\p{Lo}|🙂)','escaped dollar not in scalar escapes'),
 (r'(^|$)[\$](\p{Lo}|🙂)','escaped dollar not in class escapes'),
 (r'(^|$)\d(\p{Lo}|🙂)','unsupported multi-character escape'),
 (r'(^|$)\s(\p{Lo}|🙂)','unsupported multi-character escape'),
 (r'(^|$)\b(\p{Lo}|🙂)','unsupported boundary escape'),
 (r'(^|$)\u0041(\p{Lo}|🙂)','unsupported regexp Unicode escape'),
 (r'(^|$)\x41(\p{Lo}|🙂)','unsupported hexadecimal escape'),
 (r'(^|$)\p{Cs}(\p{Lo}|🙂)','unsupported surrogate subcategory'),
 (r'(^|$)\p{lu}(\p{Lo}|🙂)','case-sensitive gc name'),
 (r'(^|$)\P{IsBasicLatin}(\p{Lo}|🙂)','Unicode blocks not allowed'),
 (r'(^|$)\P{Lx}(\p{Lo}|🙂)','unknown category'),
 (r'(^|$)\pL(\p{Lo}|🙂)','category braces required'),
 (r'(^|$)\p{L(\p{Lo}|🙂)','malformed category'),
 (r'(^|$)[^](\p{Lo}|🙂)','explicit forbidden class'),
 (r'(^|$)[](\p{Lo}|🙂)','empty class forbidden'),
 (r'(^|$)[a--z](\p{Lo}|🙂)','bare dash cannot be range endpoint'),
 (r'(^|$)[a-\p{L}](\p{Lo}|🙂)','category cannot be range endpoint'),
 (r'(^|$)[\P{L}-a](\p{Lo}|🙂)','category cannot be range start'),
 (r'(^|$)[a-b-c](\p{Lo}|🙂)','dash in middle of class forbidden'),
 (r'(^|$)[z-a](\p{Lo}|🙂)','descending scalar range'),
 ('(^|$)[\U00010000-\uffff](\\p{Lo}|🙂)','descending astral range'),
 (r'(^|$)[a[b]](\p{Lo}|🙂)','unescaped bracket inside class'),
 (r'(^|$)[a-z-[b]](\p{Lo}|🙂)','class subtraction unsupported'),
 (r'(^|$)(?:\p{Lo}|🙂)','noncapturing group extension unsupported'),
 (r'(^|$)(?=\p{Lo}|🙂)','lookahead unsupported'),
 (r'(^|$)\1(\p{Lo}|🙂)','backreference unsupported'),
 (r'(^|$)(\p{Lo}|🙂)*?', 'lazy modifier unsupported'),
 (r'(^|$)(\p{Lo}|🙂){1,2}+', 'stacked quantifier forbidden'),
 (r'(^|$)(\p{Lo}|🙂){2,1}', 'decreasing quantifier'),
 (r'(^|$)(\p{Lo}|🙂){,2}', 'lower quantifier required'),
 (r'(^|$)(\p{Lo}|🙂){1,,2}', 'extra range comma'),
 (r'(^|$)(\p{Lo}|🙂){1, 2}', 'spaces inside quantifier forbidden'),
 (r'(^|$)(\p{Lo}|🙂){-1}', 'unsigned quantifier required'),
 (r'(^|$)(\p{Lo}|🙂){１}', 'quantifier ASCII digits only'),
 (r'(^|$)(\p{Lo}|🙂){1,', 'missing range brace'),
 (r'(^|$)(\p{Lo}|🙂', 'unclosed group'),
 (r'(^|$)[\p{Lo}🙂', 'unclosed class'),
 (r'(^|$)(\p{Lo}|🙂))', 'unmatched close group'),
 ('(^|$)(\\p{Lo}|🙂)\\', 'trailing escape'),
]
CURATED=['','^','$','-','\\','[',']','^$','$^','^🙂$','x^🙂$y','\r','\n','\r\n','\t','\x00','\x1f','\u007f','\u0085','\u2028','\u2029','\uD7FF','\uE000','\ufffe','\uffff','\U00010000','\U00010005','\U0010FFFE','\U0010FFFF','\U000F0000','\u0378','🙂','🙃','🙄','a','A','B','I','J','é','e\u0301','\u0301','\u200d','中','क','ा','𐐀','𐐨','𝟎','1','_','\r^$\n','a🙂\r中$','🙂🙂🙂^','a$','^a','a\n^','\r\n🙂']
ALPHABET=list(dict.fromkeys(c for s in CURATED for c in s))
# Add one actual representative per Unicode category and random supplementary
# boundary from the independent pinned data (not a host category lookup).
def sample_alphabet(ucd):
    labels=set();extra=[]
    for lo,hi,cat in ucd.intervals:
        if cat!='Cs' and cat not in labels:extra.append(chr(lo));labels.add(cat)
    return list(dict.fromkeys(ALPHABET+extra))

def mutate(p,r):
    choices=['a','0','2','{','}',',','?','*','+','|','(',')','[',']','-', '^','$','\\','p','P','L','N','🙂','𐐀','\u0085','\r','\n',' ','１','\x00','\\p{L}','\\P{C}','\\P{N}']
    j=r.randrange(len(p));typ=r.randrange(5)
    if typ==0:return p[:j]+r.choice(choices)+p[j:],('insert',j)
    if typ==1:return p[:j]+p[j+1:],('delete',j)
    if typ==2:return p[:j]+r.choice(choices)+p[j+1:],('replace',j)
    if typ==3:
        n=r.randrange(1,min(len(p)-j,4)+1);return p[:j]+p[j:j+n]+p[j:],('duplicate',j,n)
    n=r.randrange(1,min(len(p)-j,4)+1);return p[:j]+p[j+n:],('delete-span',j,n)

def make_checks(oracle,tree,alphabet,rng,exhaustive=None):
    if exhaustive is not None:
        words=list(dict.fromkeys([''.join(x)for k in range(4)for x in itertools.product(exhaustive,repeat=k)]+CURATED))
    else:words=['','^$','\r\n',rng.choice(CURATED),rng.choice(CURATED)]
    for _ in range(6 if exhaustive is not None else 5):
        w=sample(tree,alphabet,rng,oracle.ucd)
        if w is None or len(w)>30:continue
        words.extend([w, '🙂'+w+'\r', '^'+w+'$', w+'\n'])
        if w:
            j=rng.randrange(len(w));words.append(w[:j]+rng.choice(alphabet)+w[j+1:]);words.append(w[:j]+w[j+1:])
    for _ in range(6):words.append(''.join(rng.choice(alphabet)for _ in range(rng.randint(0,6))))
    return [{'text':w,'full':f,'search':s}for w in dict.fromkeys(words)for f,s in [oracle.outcomes(w)]]

FIXTURE='''///|
fn lang_obj(j : Json) -> Map[String,Json] { match j {Json::Object(o)=>o;_=>abort("oracle object")} }
///|
fn lang_arr(j : Json) -> Array[Json] { match j {Json::Array(a)=>a;_=>abort("oracle array")} }
///|
fn lang_string(j : Json) -> String { match j {Json::String(s)=>s;_=>abort("oracle string")} }
///|
fn lang_bool(j : Json) -> Bool { match j {Json::True=>true;Json::False=>false;_=>abort("oracle boolean")} }
///|
fn lang_error_pos(e : @iregexp.RegexError) -> Int {
  match e {
    UnexpectedEof(p)|UnexpectedChar(p,_)|InvalidEscape(p,_)|InvalidRange(p,_,_)|InvalidQuantifier(p,_)|UnknownCategory(p,_)|UnclosedGroup(p)|UnclosedClass(p)=>p
  }
}
///|
fn lang_check(raw : String) -> Unit raise Error {
  let obj = lang_obj(@json.parse(raw))
  let pattern = lang_string(obj["pattern"])
  let valid = lang_bool(obj["valid"])
  let parse_err = try {ignore(@iregexp.parse(pattern));None} catch { e => Some(e) }
  if !valid {
    assert_true(parse_err is Some(_),msg=pattern)
    let e=parse_err.unwrap()
    assert_true(lang_error_pos(e)>=0 && lang_error_pos(e)<=pattern.char_length(),msg=pattern)
    let compile_err=try {ignore(@iregexp.compile(pattern));None}catch{e=>Some(e)}
    let full_err=try {ignore(@iregexp.full_match(pattern,""));None}catch{e=>Some(e)}
    let search_err=try {ignore(@iregexp.search(pattern,"🙂"));None}catch{e=>Some(e)}
    assert_eq(compile_err,parse_err,msg=pattern)
    assert_eq(full_err,parse_err,msg=pattern)
    assert_eq(search_err,parse_err,msg=pattern)
    return
  }
  assert_eq(parse_err,None,msg=pattern)
  let compiled=@iregexp.compile(pattern)
  let checks=lang_arr(obj["checks"])
  for i in 0..<checks.length(){
    let c=lang_obj(checks[i]);let text=lang_string(c["text"])
    let full=lang_bool(c["full"]);let search=lang_bool(c["search"])
    assert_eq(compiled.full_match(text),full,msg="pattern="+pattern+" text="+text)
    assert_eq(compiled.search(text),search,msg="pattern="+pattern+" text="+text)
    if i==0 || i==checks.length()-1 {
      assert_eq(@iregexp.full_match(pattern,text),full,msg=pattern)
      assert_eq(@iregexp.search(pattern,text),search,msg=pattern)
    }
  }
}
'''
PIPELINE='''///|
fn lang_pipeline(raw : String, full_ids : String, search_ids : String) -> Unit raise Error {
  let doc=@json.parse(raw)
  let reg=@jsonpath.FuncRegistry::default()
  let match_query=@jsonpath.parse("$[?match(@.text,@.pat)].id",registry=reg)
  let search_query=@jsonpath.parse("$[?search(@.text,@.pat)].id",registry=reg)
  assert_eq(match_query.eval_values(doc,registry=reg),lang_arr(@json.parse(full_ids)))
  assert_eq(search_query.eval_values(doc,registry=reg),lang_arr(@json.parse(search_ids)))
  // Reusing compiled queries/registry must not make the scalar match result depend on previous patterns.
  assert_eq(search_query.eval_values(doc,registry=reg),lang_arr(@json.parse(search_ids)))
  assert_eq(match_query.eval_values(doc,registry=reg),lang_arr(@json.parse(full_ids)))
}
'''
def main(ucd_path):
    u=UCD(ucd_path);alphabet=sample_alphabet(u);seen=set();cases=[];skips=Counter();sanity=[]
    def add(p,group,reason=None,expected=None,exhaustive=None,rng=None):
        if p in seen:skips['duplicate pattern']+=1;return False
        try:
            tree=Parser(p).parse();valid=True
        except Invalid:
            tree=None;valid=False
        except OracleBound:
            skips['outside reference bound; no grammar verdict']+=1;return False
        if expected is not None:assert valid==expected,(p,valid,expected,reason)
        if valid:
            try:oracle=DerivativeOracle(tree,u)
            except OracleBound:
                skips['outside bounded language evaluation; legal not labelled invalid']+=1;return False
            checks=make_checks(oracle,tree,alphabet,rng or random.Random(len(cases)+9485),exhaustive)
            if exhaustive is not None:
                finite=finite_language(tree,exhaustive,3,u);count=0
                for k in range(4):
                    for seq in itertools.product(exhaustive,repeat=k):
                        w=''.join(seq);expected=(w in finite,any(w[i:j]in finite for i in range(len(w)+1)for j in range(i,len(w)+1)))
                        assert oracle.outcomes(w)==expected,(p,w,oracle.outcomes(w),expected);count+=1
                sanity.append({'pattern':p,'exhaustive_reference_checks':count})
            oracle.close()
        else:checks=[]
        cases.append({'id':f'{len(cases):04}','group':group,'reason':reason,'pattern':p,'valid':valid,'checks':checks});seen.add(p);return True
    for p,a in DIRECTED:add(p,'directed-exhaustive',expected=True,exhaustive=a)
    for p,why in INVALID:add(p,'explicit-invalid-neighbour',why,False)
    for group,seed in [('development',20261225948501),('holdout',20261225948523)]:
        r=random.Random(seed);counts={True:0,False:0};attempt=0
        while counts[True]<64 or counts[False]<64:
            attempt+=1;assert attempt<12000
            base=r.randrange(len(DIRECTED));pattern,edit=mutate(DIRECTED[base][0],r)
            if pattern in seen:continue
            try:tree=Parser(pattern).parse();valid=True
            except Invalid:valid=False
            except OracleBound:skips['outside reference bound; no grammar verdict']+=1;continue
            if counts[valid]>=64:continue
            if add(pattern,group,(base,*edit),rng=r):counts[valid]+=1
        print(group,counts,'attempts',attempt)
    # Make a real dynamic match/search JSONPath workload from selected positive
    # and negative inputs, with repeat patterns and non-string arguments.
    rows=[];fullids=[];searchids=[];r=random.Random(948520261225)
    for c in cases:
        if c['group'] not in ('directed-exhaustive','explicit-invalid-neighbour'):continue
        if c['valid']:
            good=[x for x in c['checks']if x['full']]
            only=[x for x in c['checks']if x['search']and not x['full']]
            bad=[x for x in c['checks']if not x['search']]
            selected=[r.choice(xs)for xs in (good,only,bad)if xs]
            if len(selected)<3:selected.extend(c['checks'][:3-len(selected)])
        else:selected=[{'text':'^🙂\r\n$','full':False,'search':False}]
        for x in selected:
            i=len(rows);rows.append({'id':i,'pat':c['pattern'],'text':x['text']})
            if x['full']:fullids.append(i)
            if x['search']:searchids.append(i)
    for nonstring in (None,1,False,[],{}):
        rows.append({'id':len(rows),'pat':nonstring,'text':'ABC'})
        rows.append({'id':len(rows),'pat':'^$','text':nonstring})
    # shuffle documents but preserve expected ordering independently
    r.shuffle(rows);ids=[x['id']for x in rows];fs=set(fullids);ss=set(searchids)
    fullids=[x for x in ids if x in fs];searchids=[x for x in ids if x in ss]
    raw=lambda x:json.dumps(x,ensure_ascii=True,separators=(',',':'))
    lines=[FIXTURE,PIPELINE]
    for c in cases:
        lines += ['///|',f'test "language derivative {c["id"]} {c["group"]}" {{','  lang_check('+json.dumps(raw(c))+')','}']
    lines += ['///|','test "independent dynamic unicode/complement JSONPath match search consumer" {','  lang_pipeline('+','.join(json.dumps(raw(x))for x in [rows,fullids,searchids])+')','}']
    (P/'language_cases.jsonl').write_text('\n'.join(map(raw,cases))+'\n')
    (P/'language_tests.mbt').write_text('\n'.join(lines)+'\n')
    (P/'reference_finite_sanity.json').write_text(json.dumps(sanity,ensure_ascii=True,indent=2)+'\n')
    (P/'pipeline.json').write_text(raw({'rows':rows,'full_ids':fullids,'search_ids':searchids})+'\n')
    stats={'patterns':len(cases),'legal_patterns':sum(c['valid']for c in cases),'illegal_patterns':sum(not c['valid']for c in cases),'text_cases':sum(len(c['checks'])for c in cases),'full_true':sum(x['full']for c in cases for x in c['checks']),'search_true':sum(x['search']for c in cases for x in c['checks']),'search_only':sum(x['search']and not x['full']for c in cases for x in c['checks']),'search_false':sum(not x['search']for c in cases for x in c['checks']),'finite_reference_sanity_strings':sum(x['exhaustive_reference_checks']for x in sanity),'groups':dict(Counter(c['group']for c in cases)),'skips':dict(skips),'pipeline_rows':len(rows),'pipeline_full_hits':len(fullids),'pipeline_search_hits':len(searchids)}
    (P/'language_stats.json').write_text(json.dumps(stats,indent=2)+'\n');print(json.dumps(stats,indent=2))
if __name__=='__main__':main(__import__('sys').argv[1])
