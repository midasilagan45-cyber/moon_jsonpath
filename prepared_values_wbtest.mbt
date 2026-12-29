///|
test "retained registry mutations remain visible to prepared filter" {
  let registry = FuncRegistry::default()
  let params : Array[FuncType] = [ValueType]
  let mut calls = 0
  registry.register("gate", params, LogicalType, fn(_) {
    calls += 1
    Logical(true)
  })
  let p = prepare_values("$[?gate(@)]", registry~)
  let doc = @json.parse("[1,2]")
  assert_eq(p.eval_values(doc), [Json::number(1), Json::number(2)])
  assert_eq(calls, 2)
  params.truncate(0)
  assert_eq(p.eval_values(doc), [])
  assert_eq(calls, 2)
  registry.funcs.remove("gate")
  assert_eq(p.eval_values(doc), [])
  assert_eq(calls, 2)
}

///|
test "prepared fallback instances own independent default registries" {
  let a = prepare_values("$[?match(@,'a.*')]")
  let b = prepare_values("$[?match(@,'a.*')]")
  guard a.plan is Fallback(_, first) else { abort("fixture") }
  guard b.plan is Fallback(_, second) else { abort("fixture") }
  assert_false(physical_equal(first.funcs, second.funcs))
  first.funcs.clear()
  let doc = @json.parse("[\"abc\",\"x\"]")
  assert_eq(a.eval_values(doc), [])
  assert_eq(b.eval_values(doc), [Json::string("abc")])
}

///|
test "prepared field filters use a private cache and leave the default plan intact on overrides" {
  let path = "$.groups..rows[?@.enabled==true && match(@.tag,'[xy]')].id"
  let raw =
    #|{"groups":[{"rows":[{"id":1,"enabled":true,"tag":"x"},{"id":2,"enabled":false,"tag":"x"},{"id":3,"enabled":true,"tag":"z"}]},{"branch":{"rows":[{"id":4,"enabled":true}]}}]}
  let doc = @json.parse(raw)
  let a = prepare_values(path)
  let b = prepare_values(path)
  guard a.plan is Fields(_, cache, _) else { fail("expected a compact plan") }
  guard b.plan is Fields(_, other, _) else { fail("expected a compact plan") }
  assert_false(physical_equal(cache, other))
  let registry = FuncRegistry::default()
  let mut calls = 0
  registry.register("match", [ValueType, ValueType], LogicalType, fn(_) {
    calls += 1
    Logical(true)
  })
  let common = [Json::number(1)]
  let overridden = [Json::number(1), Json::number(3), Json::number(4)]
  assert_eq(a.eval_values(doc, registry~), overridden)
  assert_eq(calls, 3)
  assert_true(cache.entries is None && cache.recent is None)
  // Only one eligible string per call. Admission therefore spans documents.
  let x = @json.parse(
    (
      #|{"groups":{"rows":[{"id":7,"enabled":true,"tag":"x"}]}}
    ),
  )
  let y = @json.parse(
    (
      #|{"groups":{"rows":[{"id":8,"enabled":true,"tag":"y"}]}}
    ),
  )
  assert_eq(a.eval_values(x), [Json::number(7)])
  assert_true(cache.entries is None && cache.find_recent("[xy]") is Some(_))
  assert_eq(a.eval_values(y), [Json::number(8)])
  assert_true(cache.find_recent("[xy]") is None)
  guard cache.entries is Some(entries) &&
    entries.get("[xy]") is Some(entry) &&
    entry.compiled is Some(admitted) else {
    fail("a repeated pattern should be admitted across evaluations")
  }
  for _ in 0..<3 {
    let values = a.eval_values(doc)
    assert_eq(values, common)
    values.clear()
  }
  guard cache.entries is Some(index) &&
    index.get("[xy]") is Some(saved) &&
    saved.compiled is Some(retained) else {
    fail("the compiled pattern was evicted")
  }
  assert_true(physical_equal(admitted, retained))
  assert_cache_limits(cache)
  assert_true(other.entries is None && other.recent is None)
  registry.funcs.remove("match")
  assert_eq(a.eval_values(doc, registry~), [])
  assert_eq(a.eval_values(doc), common)
  assert_eq(b.eval_values(doc), common)
  assert_eq(calls, 3)
}

///|
test "preparation with a supplied registry observes its mutations and accepts runtime overrides" {
  let path = "$[?search(@.s,'ok')].s"
  let doc = @json.parse("[{\"s\":\"ok\"},{\"s\":\"no\"},null]")
  let registry = FuncRegistry::default()
  let explicit = prepare_values(path, registry~)
  let standard = prepare_values(path)
  assert_true(explicit.plan is Fallback(_, _))
  assert_true(standard.plan is Fields(_, _, _))
  let params : Array[FuncType] = [ValueType, ValueType]
  let mut called = 0
  registry.register("search", params, LogicalType, fn(_) {
    called += 1
    Logical(true)
  })
  let want = [Json::string("ok"), Json::string("no")]
  assert_eq(explicit.eval_values(doc), want)
  assert_eq(standard.eval_values(doc, registry~), want)
  assert_eq(called, 6)
  params.truncate(0)
  assert_eq(explicit.eval_values(doc), [])
  assert_eq(standard.eval_values(doc, registry~), [])
  let on = FuncRegistry::default()
  assert_eq(explicit.eval_values(doc, registry=on), [Json::string("ok")])
  assert_eq(standard.eval_values(doc), [Json::string("ok")])
  assert_eq(called, 6)
}

///|
test "runtime callback can reenter a prepared default field filter and replace a selected slot" {
  let query = prepare_values("$[?match(@.name,'A')]")
  let a = Json::object({ "name": Json::string("A") })
  let b = Json::object({ "name": Json::string("B") })
  let items = [a, b]
  let doc = Json::array(items)
  let runtime = FuncRegistry::default()
  let mut seen = 0
  runtime.register("match", [ValueType, ValueType], LogicalType, fn(_) {
    if seen == 0 {
      guard query.eval_values(doc) == [a] else { abort("reentrant evaluation") }
      items[0] = b
    }
    seen += 1
    Logical(true)
  })
  assert_eq(query.eval_values(doc, registry=runtime), [b, b])
  assert_eq(seen, 2)
  assert_eq(query.eval_values(doc), [])
  items.push(a)
  assert_eq(query.eval_values(doc), [a])
}

///|
test "prepared field filters only consume complete and bounded plans" {
  let short = "$[?match(@.s,'x')]" + ".a".repeat(25)
  let long = "$[?@.x]" + ".a".repeat(28)
  assert_eq(tokenize(short).length(), 63)
  assert_eq(tokenize(long).length(), 64)
  assert_true(prepare_values(short).plan is Fields(_, _, _))
  let tail = "$[?@.x && @.y]..a"
  for path in ["$[?@.x]", "$..name[?@.f==null]", "$[?match(@.s,'[')]"] {
    assert_true(prepare_values(path).plan is Fields(_, _, _))
  }
  for path in [long, tail, "$[?@.x || @.y]", "$..a..b[?@.x]"] {
    assert_true(prepare_values(path).plan is Fallback(_, _))
  }
  for path in [short, long, tail, "$[?@.x] ", "$.. x[?@.x]", "$[?missing(@.s)]"] {
    compare_field_query(path, Json::null())
  }
}

///|
test "field plans retain the canonical query across syntactic variants" {
  let paths = [
    "$[?@.ok]", "$..rows[?@.n < -0]", "$.a..x[?@.b && @.c != null].d.e", "$.a[?@.ok && @.n == 1.25e2 && match(@.s, 'x')].t",
    "$ .甲 ..乙 [ ? search( @ .名 , '🙂' ) && @.位 >= 0 ] .价", "$[?match(@.a, 'a') && search(@.b, 'b') && match(@.c,'c')]",
  ]
  for path in paths {
    let prepared = prepare_values(path)
    guard prepared.plan is Fields(_, _, query) else { fail(path) }
    assert_eq(query, parse(path), msg=path)
    let registry = FuncRegistry::default()
    let explicit = prepare_values(path, registry~)
    guard explicit.plan is Fallback(general, retained) else { fail(path) }
    assert_true(physical_equal(retained.funcs, registry.funcs))
    assert_eq(general, query, msg=path)
  }
}

///|
test "field projection preserves the exact spelling of selected numbers on registry overrides" {
  let input =
    #|[{"ok":true,"v":1.00e+0},{"ok":false,"v":-0},{"v":3},{"ok":null,"v":9007199254740993}]
  let doc = @json.parse(input, preserve_number_repr=true)
  let path = "$[?@.ok].v"
  let prepared = prepare_values(path)
  guard prepared.plan is Fields(_, _, _) else { fail("expected a field plan") }
  let registry = FuncRegistry::default()
  // A field exists even when its value is false or null. Json equality
  // alone cannot detect changes to the original decimal spelling.
  let expected = "[1.00e+0,-0,9007199254740993]"
  for
    values in [
      query_values(path, doc),
      prepared.eval_values(doc),
      prepared.eval_values(doc, registry~),
      prepare_values(path, registry~).eval_values(doc),
      prepared.eval_values(doc),
    ] {
    assert_eq(Json::array(values).stringify(), expected)
  }
}
