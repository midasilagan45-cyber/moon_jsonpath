///|
// Reference the public general parser, without calling the optimized entry point.
fn compare_field_query(path : String, doc : Json) -> Unit raise Error {
  let expected : Result[Array[Json], JsonPathError] = Ok(
    parse(path).eval_values(doc),
  ) catch {
    error => Err(error)
  }
  let actual : Result[Array[Json], JsonPathError] = Ok(query_values(path, doc)) catch {
    error => Err(error)
  }
  assert_eq(actual, expected, msg=path)
  let prepared = Ok(prepare_values(path)) catch { error => Err(error) }
  let result : Result[Array[Json], JsonPathError] = match prepared {
    Ok(program) => {
      // An override must see the same query tree as the general parser,
      // even if this document has no eligible rows or short-circuits.
      if program.plan is Fields(_, _, query) {
        assert_eq(query, parse(path), msg=path)
      }
      Ok(program.eval_values(doc))
    }
    Err(error) => Err(error)
  }
  assert_eq(result, expected, msg=path)
}

///|
fn recognizes_fields(path : String) -> Bool raise JsonPathError {
  Parser::new(tokenize(path), None).field_filter() is Some(_)
}

///|
test "compact plans require a complete field filter and preserve member projections" {
  let raw =
    #|{"仓":{"架":[{"货":"A1","值":{"名":"甲"}},{"货":"B","值":{}},{"货":"A2","值":{"名":null}},{"货":"A3","值":{}},{"货":"A1","值":{"名":"甲"}}]}}
  let doc = @json.parse(raw)
  let path = "$ .仓.架 [ ? match(@ .货 , 'A.*') && @.值 ] .值.名"
  assert_true(recognizes_fields(path))
  assert_eq(query_values(path, doc), [
    Json::string("甲"),
    Json::null(),
    Json::string("甲"),
  ])
  compare_field_query(path, doc)
  for
    fallback in [
      "$.仓.架", "$.仓.架[*]", "$..架..二[?@.值]", "$.仓.架[?@.值.名]",
      "$.仓.架[?@.货 == @.值]", "$.仓.架[?@.货 || @.值]", "$.仓.架[?@.值][0]",
      "$.仓.架[?match(@.货, @.货)]", "$.仓.架[?length(@.货) == 2]", "$.仓.架[?@.值,0]",
      "$.仓.架[?(@.货)]",
    ] {
    assert_false(recognizes_fields(fallback), msg=fallback)
    compare_field_query(fallback, doc)
  }
}

///|
test "field existence, Nothing, null, false and non-object children stay distinct" {
  let raw =
    #|[null,0,{},{"flag":null},{"flag":false}]
  let rows = @json.parse(raw)
  assert_eq(query_values("$[?@.flag]", rows), query_values("$[3,4]", rows))
  assert_eq(
    query_values("$[?@.flag!=null]", rows),
    query_values("$[0,1,2,4]", rows),
  )
  for op in ["==", "!=", "<", "<=", ">", ">="] {
    for rhs in ["null", "true", "false", "0", "-1e-3", "1.25", "'色🙂'"] {
      let path = "$[?@.flag " + op + " " + rhs + "]"
      assert_true(recognizes_fields(path), msg=path)
      compare_field_query(path, rows)
    }
  }
}

///|
test "ordered object and array filters agree on conjunctions, escapes and I-Regexp fallback" {
  let raw =
    #|{"a":{"s":"a\n","n":2},"x":{"s":null,"n":0},"b":{"s":"a🙂","n":1},"c":{"s":"a","n":2},"d":{"n":5},"t":true}
  let obj = @json.parse(raw)
  let predicates = [
    "@.s", "@.n>=1", "@.n < 2.1", "@.n == 0", "@.n != false", "@.s == 'a\\n'", "@.s != null",
    "match(@.s,'a.*')", "match(@.s,'[a].*')", "match(@.s,'a{1001}')", "match(@.s,'a|b')",
    "search(@.s,'🙂')", "search(@.s,'[')",
  ]
  for doc in [obj, Json::array(query_values("$.*", obj)), Json::null()] {
    for a in predicates {
      for b in predicates {
        let path = "$[?" + a + " && " + b + "].n"
        assert_true(recognizes_fields(path), msg=path)
        compare_field_query(path, doc)
      }
    }
  }
}

///|
test "field probes preserve diagnostics, first lexical error and scalar positions" {
  let broken = String::from_array([(0xD83D).unsafe_to_char()])
  for
    path in [
      " $[?@.x]",
      "$[?@. x]",
      "$[?@.x] . x",
      "$[?@.x == true()]",
      "$[?match (@.s,'p')]",
      "$[?match(@.s,'p') == true]",
      "$[?@.x==1 && @.y] .z ",
      "$[?@.x && ]",
      "$[?match(@.s,'p',1)]",
      "$.🙂[?@.x==1 && missing(@.a)]",
      "$.🙂[?@.x == 1] .",
      "$.🙂[?@.y == 1 && @.* == 2]",
      "$.🙂[?@.y == 1 && @.z == 2]#",
      "$[?match(@.s,'" + broken + "')]",
      "$.a[?@.x && not_registered(@)]#",
    ] {
    let failed = try {
      ignore(parse(path))
      false
    } catch {
      _ => true
    }
    assert_true(failed, msg=path)
    compare_field_query(path, Json::null())
  }
}

///|
test "single-character mutations preserve errors and results across the query" {
  let src = "$.a[?@.x=='a'&&match(@.y,'z.*')].v"
  let doc = @json.parse("{\"a\":[{\"x\":\"a\",\"y\":\"zz\",\"v\":2}]}")
  for i in 0..<src.length() {
    let left = src[:i].to_owned()
    let right = src[i + 1:].to_owned()
    for
      change in [
        "", " ", "!", "@", "$", "]", "'", ")", ",", ".", "#", "x", "🙂",
      ] {
      compare_field_query(left + change + right, doc)
    }
  }
}

///|
test "overrides and deletions in an explicit registry always take precedence" {
  let doc = @json.parse("[{\"s\":\"x\"},{\"s\":\"y\"},null]")
  for name in ["match", "search"] {
    let path = "$[?" + name + "(@.s,'x')]"
    assert_true(recognizes_fields(path))
    let reg = FuncRegistry::default()
    let mut calls = 0
    reg.register(name, [ValueType, ValueType], LogicalType, fn(_) {
      calls += 1
      Logical(true)
    })
    assert_eq(query_values(path, doc, registry=reg), query_values("$[*]", doc))
    assert_eq(calls, 3)
    reg.funcs.remove(name)
    let error : JsonPathError? = try {
      ignore(query_values(path, doc, registry=reg))
      None
    } catch {
      e => Some(e)
    }
    assert_eq(error, Some(UnknownFunction(3, name)))
    assert_eq(query_values(path, doc), query_values("$[0]", doc))
  }
}

///|
test "long eligible filters and late fallback keep the general stack-safe parser" {
  let doc = @json.parse("[{\"a\":1,\"b\":1}]")
  let short = "$[?match(@.s,'x')]" + ".a".repeat(25)
  let long = "$[?@.x]" + ".a".repeat(28)
  assert_eq(tokenize(short).length(), 63)
  assert_eq(tokenize(long).length(), 64)
  assert_true(recognizes_fields(short))
  for bypass in [long, "$.a.b"] {
    let p = Parser::new(tokenize(bypass), None)
    assert_true(p.field_filter() is None)
    assert_eq(p.pos, 0)
    compare_field_query(bypass, doc)
  }
  for tail in ["@.a", "@.a==@.b", "missing(@)"] {
    let path = "$[?" + "@.a && ".repeat(1024) + tail + "]"
    assert_false(recognizes_fields(path))
    compare_field_query(path, doc)
  }
  let chain = "$" + ".a".repeat(1024)
  assert_false(recognizes_fields(chain))
  compare_field_query(chain, doc)
}

///|
test "descendant field filters visit selected members and preserve parent order" {
  let doc = @json.parse(
    (
      #|{"t":{"a":{"x":[{"id":2,"f":true}]},"x":[{"x":[{"id":1,"f":false}],"id":0,"f":null}],"b":[{"x":{"a":{"id":3,"f":0}}}]}}
    ),
  )
  let path = "$.t..x[?@.f].id"
  assert_true(recognizes_fields(path))
  assert_eq(Json::array(query_values(path, doc)), @json.parse("[0,2,1,3]"))
  compare_field_query(path, doc)
}

///|
test "recursive shorthand accepts adjacent names and keeps the original error otherwise" {
  let raw =
    #|{"root":[{"🙂":[{"s":"xy","id":null},{"id":0}]},{"b":{"🙂":{"k":{"s":"x","id":"nested"}}}},{"🙂":7}]}
  let doc = @json.parse(raw)
  for
    path in [
      "$.root ..🙂 [ ? match(@.s, 'x.*') ] .id", "$..🙂[?@.s!=null]", "$.missing..🙂[?@.s]",
      "$..🙂[?search(@.s,'[')]", "$.root..🙂[?@.s && @.id]",
    ] {
    assert_true(recognizes_fields(path), msg=path)
    compare_field_query(path, doc)
  }
  for
    path in [
      "$.. 🙂[?@.s]", "$..[?@.s]", "$..['🙂'][?@.s]", "$..*[?@.s]", "$.root..🙂.items[?@.s]",
      "$..🙂[?@.s]..id", "$.root...🙂[?@.s]", "$..🙂[?@.s || @.id]", "$..🙂[?match (@.s, 'x.*')]",
      "$..🙂[?@.s] ", "$..🙂[?@.s] .", "$.root[?@.s]..",
    ] {
    assert_false(recognizes_fields(path), msg=path)
    compare_field_query(path, doc)
  }
}

///|
test "recursive field filters do not deduplicate aliased objects or reuse a default function override" {
  let shared = @json.parse("{\"rows\":[{\"tag\":\"A\"},{\"tag\":\"B\"},{}]}")
  let doc = Json::array([shared, shared])
  let path = "$..rows[?match(@.tag, 'A')].tag"
  let want = [Json::string("A"), Json::string("A")]
  assert_eq(query_values(path, doc), want)
  let registry = FuncRegistry::default()
  let mut calls = 0
  registry.register("match", [ValueType, ValueType], LogicalType, fn(_) {
    calls += 1
    Logical(true)
  })
  assert_eq(
    Json::array(query_values(path, doc, registry~)),
    @json.parse("[\"A\",\"B\",\"A\",\"B\"]"),
  )
  assert_eq(calls, 6)
  assert_eq(query_values(path, doc), want)
}

///|
test "recursive field filters use bounded call stack on 12000 alternating containers" {
  let leaf = @json.parse("{\"rows\":[{\"ok\":false,\"id\":1}]}")
  let path = "$..rows[?@.ok == false].id"
  let sibling = @json.parse("{\"rows\":[{\"ok\":false,\"id\":2}]}")
  // Distinct IDs expose reordering, duplication and skipped siblings.
  for depth in [0, 1, 14, 15, 16, 17, 32, 128] {
    let mut branch = leaf
    for _ in 0..<depth {
      branch = Json::array([branch])
    }
    let tree = Json::array([branch, sibling])
    assert_eq(query_values(path, tree), [Json::number(1), Json::number(2)])
    compare_field_query(path, tree)
  }
  let mut doc = leaf
  for _ in 0..<6000 {
    doc = Json::object({ "nested": Json::array([doc]) })
  }
  assert_true(recognizes_fields(path))
  assert_eq(query_values(path, doc), [Json::number(1)])
  compare_field_query(path, doc)
}
