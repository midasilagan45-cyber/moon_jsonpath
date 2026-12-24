///|
fn check_first(path : String, doc : Json, expected : Json?) -> Unit raise Error {
  assert_eq(@jsonpath.query_first(path, doc), expected, msg=path)
  assert_eq(@jsonpath.exists(path, doc), expected is Some(_), msg=path)
}

///|
fn check_values(
  path : String,
  doc : Json,
  expected : Array[Json],
) -> Unit raise Error {
  let parsed = @jsonpath.parse(path)
  assert_eq(parsed.eval_values(doc), expected, msg=path)
  assert_eq(@jsonpath.query_values(path, doc), expected, msg=path)
  assert_eq(parsed.eval(doc).map(fn(node) { node.value }), expected, msg=path)
  check_first(path, doc, expected.get(0))
}

///|
test "null is a present root or selected value, not a missing result" {
  check_values("$", Json::null(), [Json::null()])
  let doc = @json.parse("{\"null\":null,\"false\":false,\"zero\":0}")
  check_values("$.null", doc, [Json::null()])
  check_values("$.false", doc, [Json::boolean(false)])
  check_values("$.missing", doc, [])
  check_values("$.null.anything", doc, [])
  check_values("$[*]", @json.parse("[]"), [])
  check_values("$[*]", Json::number(3), [])
}

///|
test "negative slices and wide exact range indexes reproduce selector order" {
  let doc = @json.parse("[0,1,2,3,4]")
  check_values(
    "$[::-1]",
    doc,
    [4, 3, 2, 1, 0].map(fn(n) { Json::number(n.to_double()) }),
  )
  check_values("$[-2:0:-2]", doc, [Json::number(3), Json::number(1)])
  check_values("$[::-9007199254740991]", doc, [Json::number(4)])
  check_values("$[0:9007199254740991:9007199254740991]", doc, [Json::number(0)])
  check_values("$[::0]", doc, [])
  check_values("$[4294967296]", doc, [])
  check_values("$[-9007199254740991]", doc, [])
  check_values("$[3:0]", doc, [])
  check_values("$[::-1]", @json.parse("[]"), [])
}

///|
test "multiple child unions, duplicates, late branch success and reverse slices" {
  let doc = @json.parse("[[10,11],[20,21],[30]]")
  check_values(
    "$[1,0,1][::-1]",
    doc,
    [21, 20, 11, 10, 21, 20].map(fn(n) { Json::number(n.to_double()) }),
  )
  check_values(
    "$[2,1][1,0]",
    doc,
    [30, 21, 20].map(fn(n) { Json::number(n.to_double()) }),
  )
  check_values("$[2,0][1]", doc, [Json::number(11)])
  check_values("$[0,1,2][9]", doc, [])
}

///|
test "descendant union visits each node before children and retains duplicate emissions" {
  let doc = @json.parse("{\"hit\":null,\"branch\":{\"hit\":1}}")
  check_values("$..['branch','hit']", doc, [
    @json.parse("{\"hit\":1}"),
    Json::null(),
    Json::number(1),
  ])
  let arrays = @json.parse("[[1,2],[3]]")
  check_values("$..[0,-1]", arrays, [
    @json.parse("[1,2]"),
    @json.parse("[3]"),
    Json::number(1),
    Json::number(2),
    Json::number(3),
    Json::number(3),
  ])
  assert_eq(@jsonpath.query_paths("$..[0,-1]", arrays), [
    "$[0]", "$[1]", "$[0][0]", "$[0][1]", "$[1][0]", "$[1][0]",
  ])
}

///|
test "composition of two descendant segments preserves all stage order and duplicates" {
  let doc = @json.parse(
    "{\"group\":[{\"v\":1},{\"v\":2,\"extra\":{\"v\":3}}],\"tail\":{\"group\":[{\"v\":4}]}}",
  )
  let q = "$..['group','group'][*]..['v','v']"
  let expected = [1, 1, 2, 2, 3, 3, 1, 1, 2, 2, 3, 3, 4, 4, 4, 4].map(fn(n) {
    Json::number(n.to_double())
  })
  check_values(q, doc, expected)
}

///|
test "object wildcard keeps existing insertion order and escaped member names" {
  let doc = @json.parse("{\"z\":1,\"a\":null,\"🙂\":3,\"a'b\":4}")
  check_values("$[*]", doc, [
    Json::number(1),
    Json::null(),
    Json::number(3),
    Json::number(4),
  ])
  check_values("$['missing','a\\'b','🙂']", doc, [
    Json::number(4),
    Json::number(3),
  ])
  check_values("$..🙂", doc, [Json::number(3)])
}

///|
test "wide early, late and absent results preserve identical scalar option semantics" {
  let depth = 10000
  let rows = Array::makei(depth, fn(i) {
    if i == 0 {
      Json::object({ "early": Json::null() })
    } else if i == depth - 1 {
      Json::object({ "late": Json::number(i.to_double()) })
    } else {
      Json::object({ "other": Json::number(i.to_double()) })
    }
  })
  let doc = Json::array(rows)
  check_first("$[*].early", doc, Some(Json::null()))
  check_first("$[*].late", doc, Some(Json::number((depth - 1).to_double())))
  check_first("$[*].absent", doc, None)
  check_values("$[9999,0].late", doc, [Json::number((depth - 1).to_double())])
}

///|
test "deep descendant and long deterministic child chain" {
  let depth = 2500
  let mut doc = Json::object({ "wanted": Json::number(42) })
  let path = StringBuilder()
  path.write_char('$')
  for _ in 0..<depth {
    doc = Json::array([doc])
    path.write_string("[0]")
  }
  path.write_string(".wanted")
  check_first(path.to_string(), doc, Some(Json::number(42)))
  check_first("$..wanted", doc, Some(Json::number(42)))
  check_first("$..absent", doc, None)
  check_values("$..wanted", doc, [Json::number(42)])
}

///|
fn tracing_registry(calls : Array[String]) -> @jsonpath.FuncRegistry {
  let registry = @jsonpath.FuncRegistry::default()
  registry.register(
    "record",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => calls.push(s)
        _ => calls.push("<missing>")
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  registry
}

///|
test "all filter paths preserve old cross-segment side effect order and count" {
  let doc = @json.parse(
    "[{\"id\":\"r0\",\"kids\":[{\"id\":\"k0\"},{\"id\":\"k1\"}]},{\"id\":\"r1\",\"kids\":[{\"id\":\"k2\"}]}]",
  )
  let path = "$[?record(@.id)].kids[?record(@.id)].id"
  let expected = [Json::string("k0"), Json::string("k1"), Json::string("k2")]
  let ordered = ["r0", "r1", "k0", "k1", "k2"]
  for op in ["first", "exists", "values", "compiled_values", "full"] {
    let calls : Array[String] = []
    let registry = tracing_registry(calls)
    match op {
      "first" =>
        assert_eq(
          @jsonpath.query_first(path, doc, registry~),
          Some(Json::string("k0")),
        )
      "exists" => assert_true(@jsonpath.exists(path, doc, registry~))
      "values" =>
        assert_eq(@jsonpath.query_values(path, doc, registry~), expected)
      "compiled_values" =>
        assert_eq(
          @jsonpath.parse(path, registry~).eval_values(doc, registry~),
          expected,
        )
      _ =>
        assert_eq(
          @jsonpath.query(path, doc, registry~).map(fn(n) { n.value }),
          expected,
        )
    }
    assert_eq(calls, ordered, msg=op)
  }
}

///|
test "filter callbacks still run after an early null match and use actual evaluation registry" {
  let doc = @json.parse("[null,1,2,3]")
  for op in ["first", "exists", "values", "compiled_values"] {
    let mut calls = 0
    let registry = @jsonpath.FuncRegistry::default()
    registry.register(
      "keep",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(_) {
        calls += 1
        @jsonpath.FuncValue::Logical(calls == 1 || calls == 3)
      },
    )
    let path = "$[?keep(@)]"
    match op {
      "first" =>
        assert_eq(
          @jsonpath.query_first(path, doc, registry~),
          Some(Json::null()),
        )
      "exists" => assert_true(@jsonpath.exists(path, doc, registry~))
      "values" =>
        assert_eq(@jsonpath.query_values(path, doc, registry~), [
          Json::null(),
          Json::number(2),
        ])
      _ => {
        let static_registry = @jsonpath.FuncRegistry::default()
        static_registry.register(
          "keep",
          [@jsonpath.FuncType::ValueType],
          @jsonpath.FuncType::LogicalType,
          fn(_) { @jsonpath.FuncValue::Logical(false) },
        )
        let parsed = @jsonpath.parse(path, registry=static_registry)
        assert_eq(parsed.eval_values(doc, registry~), [
          Json::null(),
          Json::number(2),
        ])
      }
    }
    assert_eq(calls, 4, msg=op)
  }
}

///|
test "builtins can be overridden, so a filter using their names must not skip callbacks" {
  let doc = @json.parse("[null,1,2]")
  let mut count = 0
  let registry = @jsonpath.FuncRegistry::default()
  registry.register(
    "length",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(_) {
      count += 1
      @jsonpath.FuncValue::Value(Some(Json::number(1)))
    },
  )
  let q = "$[?length(@) == 1]"
  assert_eq(@jsonpath.query_first(q, doc, registry~), Some(Json::null()))
  assert_eq(count, 3)
  count = 0
  assert_true(@jsonpath.exists(q, doc, registry~))
  assert_eq(count, 3)
}

///|
test "all convenience APIs fully parse invalid syntax and retain exact errors even for empty input" {
  let doc = Json::array([])
  for
    path in [
      "$[0][?unknown_fn(@)]", "$[0,]", "$[0]..", "$[?length(@)]", "$[?@.* == 1]",
      "$[0] ",
    ] {
    let expected : @jsonpath.JsonPathError? = try {
      ignore(@jsonpath.parse(path))
      None
    } catch {
      e => Some(e)
    }
    assert_true(expected is Some(_))
    let first : @jsonpath.JsonPathError? = try {
      ignore(@jsonpath.query_first(path, doc))
      None
    } catch {
      e => Some(e)
    }
    let exists : @jsonpath.JsonPathError? = try {
      ignore(@jsonpath.exists(path, doc))
      None
    } catch {
      e => Some(e)
    }
    let values : @jsonpath.JsonPathError? = try {
      ignore(@jsonpath.query_values(path, doc))
      None
    } catch {
      e => Some(e)
    }
    assert_eq(first, expected, msg=path)
    assert_eq(exists, expected, msg=path)
    assert_eq(values, expected, msg=path)
  }
}
