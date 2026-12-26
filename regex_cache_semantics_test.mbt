///|
test "reused literal pattern still matches the text of every node" {
  let registry = @jsonpath.FuncRegistry::default()
  let data = @json.parse(
    "[{\"s\":\"AB1234\"},{\"s\":\"xAB1234y\"},{\"s\":\"AB1234\"},{\"s\":\"AB123\"},{\"s\":\"ZZ9876\"}]",
  )
  let full = @jsonpath.parse("$[?match(@.s, '[A-Z]{2}[0-9]{4}')]", registry~)
  let search = @jsonpath.parse("$[?search(@.s, '[A-Z]{2}[0-9]{4}')]", registry~)
  for _ in 0..<3 {
    assert_eq(full.eval_paths(data, registry~), ["$[0]", "$[2]", "$[4]"])
    assert_eq(search.eval_paths(data, registry~), [
      "$[0]", "$[1]", "$[2]", "$[4]",
    ])
  }
}

///|
test "dynamic patterns, invalid and resource refusal, zero repetitions and Unicode" {
  let registry = @jsonpath.FuncRegistry::default()
  let cases = [
    ("abc", "a.c", true, true),
    ("xabcx", "a.c", false, true),
    ("का", "\\p{Lo}\\p{M}", true, true),
    ("x🙂y", "🙂", false, true),
    ("🙂", ".", true, true),
    ("\r", ".", false, false),
    ("x", "[a-b-c]", false, false),
    ("a", "a{1001}", false, false),
    ("a", "(a{1000}){1000}", false, false),
    // A valid language can match the short alternative, but the whole pattern
    // is refused by the implementation budget. Built-ins intentionally keep
    // their non-throwing false contract, even when a branch alone would match.
    ("ok", "ok|a{1000}", true, true),
    ("ok", "ok|a{1001}", false, false),
    ("ok", "ok|(a{500}){500}", false, false),
    ("a", "((a{1000}){1000}){0}", false, true),
    ("", "((a{1000}){1000}){0}", true, true),
    ("", "", true, true),
    ("hello", "", false, true),
    ("abc", "[a-z-]+", true, true),
  ]
  let rows : Array[Json] = []
  let full_expected : Array[String] = []
  let search_expected : Array[String] = []
  for entry in cases {
    let (text, pat, full, search) = entry
    for _ in 0..<3 {
      let index = rows.length()
      rows.push(
        Json::object({ "s": Json::string(text), "p": Json::string(pat) }),
      )
      if full {
        full_expected.push("$[\{index}]")
      }
      if search {
        search_expected.push("$[\{index}]")
      }
    }
  }
  let data = Json::array(rows)
  assert_eq(
    @jsonpath.query_paths("$[?match(@.s,@.p)]", data, registry~),
    full_expected,
  )
  assert_eq(
    @jsonpath.query_paths("$[?search(@.s,@.p)]", data, registry~),
    search_expected,
  )
  // Reverse call order: one compiled pattern must not cache an answer or
  // confuse full-match with substring search.
  assert_eq(
    @jsonpath.query_paths("$[?match(@.s,@.p)]", data, registry~),
    full_expected,
  )
}

///|
test "non-string, null and Nothing arguments never become regex text or pattern" {
  let registry = @jsonpath.FuncRegistry::default()
  let doc = @json.parse(
    "[{\"s\":\"\",\"p\":\"\"},{\"s\":\"a\",\"p\":\"\"},{\"s\":null,\"p\":\"\"},{\"s\":1,\"p\":\"\"},{\"p\":\"\"},{\"s\":\"a\",\"p\":null},{\"s\":\"a\",\"p\":1},{\"s\":\"a\"}]",
  )
  for _ in 0..<3 {
    assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p)]", doc, registry~), [
      "$[0]",
    ])
    assert_eq(@jsonpath.query_paths("$[?search(@.s,@.p)]", doc, registry~), [
      "$[0]", "$[1]",
    ])
  }
}

///|
test "warming builtin cache never replaces overridden functions or short circuit order" {
  let registry = @jsonpath.FuncRegistry::default()
  let doc = @json.parse(
    "[{\"s\":\"a\",\"p\":\"a\"},{\"s\":\"b\",\"p\":\"a\"},{\"s\":\"xa\",\"p\":\"a\"}]",
  )
  let saved_match = registry.get("match").unwrap()
  let query = "$[?match(@.s,@.p) || search(@.s,@.p)]"
  for _ in 0..<3 {
    assert_eq(@jsonpath.query_paths(query, doc, registry~), ["$[0]", "$[2]"])
  }
  let calls : Array[String] = []
  registry.register(
    "match",
    [@jsonpath.FuncType::ValueType, @jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => {
          calls.push("m:" + s)
          @jsonpath.FuncValue::Logical(s == "b")
        }
        _ => @jsonpath.FuncValue::Logical(false)
      }
    },
  )
  registry.register(
    "search",
    [@jsonpath.FuncType::ValueType, @jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => {
          calls.push("s:" + s)
          @jsonpath.FuncValue::Logical(s == "xa")
        }
        _ => @jsonpath.FuncValue::Logical(false)
      }
    },
  )
  assert_eq(@jsonpath.query_paths(query, doc, registry~), ["$[1]", "$[2]"])
  assert_eq(calls, ["m:a", "s:a", "m:b", "m:xa", "s:xa"])
  calls.clear()
  registry.register(
    "match",
    saved_match.param_types,
    saved_match.return_type,
    saved_match.invoke,
  )
  assert_eq(@jsonpath.query_paths(query, doc, registry~), ["$[0]", "$[2]"])
  assert_eq(calls, ["s:b", "s:xa"])
  calls.clear()
  let fresh = @jsonpath.FuncRegistry::default()
  assert_eq(@jsonpath.query_paths(query, doc, registry=fresh), ["$[0]", "$[2]"])
  assert_eq(calls, [])
}

///|
test "compiled query uses evaluation registry, not the parsing or previous registry" {
  let static_registry = @jsonpath.FuncRegistry::default()
  let doc = @json.parse("[\"a\",\"b\",\"a\"]")
  let compiled = @jsonpath.parse("$[?match(@, 'a')]", registry=static_registry)
  for _ in 0..<3 {
    assert_eq(compiled.eval_paths(doc, registry=static_registry), [
      "$[0]", "$[2]",
    ])
  }
  let evaluation = @jsonpath.FuncRegistry::default()
  let mut calls = 0
  evaluation.register(
    "match",
    [@jsonpath.FuncType::ValueType, @jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(_) {
      calls += 1
      @jsonpath.FuncValue::Logical(calls == 2)
    },
  )
  assert_eq(compiled.eval_paths(doc, registry=evaluation), ["$[1]"])
  assert_eq(calls, 3)
  assert_eq(compiled.eval_paths(doc, registry=static_registry), ["$[0]", "$[2]"])
}

///|
test "dynamic pattern producing callbacks execute for every reached node" {
  let registry = @jsonpath.FuncRegistry::default()
  let labels : Array[String] = []
  let patterns = ["a", "a", "b", "b", "x"]
  registry.register(
    "pattern_for",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(args) {
      let p = patterns[labels.length()]
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => labels.push(s)
        _ => labels.push("<missing>")
      }
      @jsonpath.FuncValue::Value(Some(Json::string(p)))
    },
  )
  let doc = @json.parse("[\"a\",\"b\",\"a\",\"b\",\"x\"]")
  assert_eq(
    @jsonpath.query_paths("$[?match(@, pattern_for(@))]", doc, registry~),
    ["$[0]", "$[3]", "$[4]"],
  )
  assert_eq(labels, ["a", "b", "a", "b", "x"])
}

///|
test "re-registering builtin inside a function argument preserves actual invocation lookup timing" {
  let registry = @jsonpath.FuncRegistry::default()
  let calls : Array[String] = []
  let mut patterns = 0
  registry.register(
    "pattern_for",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(_) {
      patterns += 1
      calls.push("pattern:\{patterns}")
      if patterns == 2 {
        registry.register(
          "match",
          [@jsonpath.FuncType::ValueType, @jsonpath.FuncType::ValueType],
          @jsonpath.FuncType::LogicalType,
          fn(_) {
            calls.push("custom")
            @jsonpath.FuncValue::Logical(false)
          },
        )
      }
      @jsonpath.FuncValue::Value(Some(Json::string("a")))
    },
  )
  let doc = @json.parse("[\"a\",\"a\",\"a\"]")
  assert_eq(
    @jsonpath.query_paths("$[?match(@, pattern_for(@))]", doc, registry~),
    ["$[0]", "$[1]"],
  )
  assert_eq(calls, ["pattern:1", "pattern:2", "pattern:3", "custom"])
}

///|
test "short-circuit skips dynamic pattern callback but filter still examines later nodes" {
  let registry = @jsonpath.FuncRegistry::default()
  let calls : Array[String] = []
  registry.register(
    "pattern_for",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => calls.push(s)
        _ => calls.push("<missing>")
      }
      @jsonpath.FuncValue::Value(Some(Json::string("a")))
    },
  )
  let doc = @json.parse(
    "[{\"keep\":null,\"s\":\"skip\"},{\"s\":\"a\"},{\"s\":\"b\"}]",
  )
  // Even first/exists must retain the callback behavior of complete filters.
  let q = "$[?@.keep || match(@.s, pattern_for(@.s))]"
  assert_eq(
    @jsonpath.query_first(q, doc, registry~),
    Some(@json.parse("{\"keep\":null,\"s\":\"skip\"}")),
  )
  assert_eq(calls, ["a", "b"])
  calls.clear()
  assert_true(@jsonpath.exists(q, doc, registry~))
  assert_eq(calls, ["a", "b"])
}

///|
test "builtin direct function invocation and invalid query diagnostics remain unchanged" {
  let registry = @jsonpath.FuncRegistry::default()
  let full = registry.get("match").unwrap()
  let search = registry.get("search").unwrap()
  let args = [
    @jsonpath.FuncValue::Value(Some(Json::string("xax"))),
    @jsonpath.FuncValue::Value(Some(Json::string("a"))),
  ]
  for _ in 0..<3 {
    assert_eq((full.invoke)(args), @jsonpath.FuncValue::Logical(false))
    assert_eq((search.invoke)(args), @jsonpath.FuncValue::Logical(true))
    assert_eq(
      (full.invoke)([@jsonpath.FuncValue::Value(None), args[1]]),
      @jsonpath.FuncValue::Logical(false),
    )
  }
  let data = Json::array([])
  for
    q in [
      "$[?match(@)]", "$[?match(@,@.*)]", "$[?match (@,'a')]", "$[?search(@,'a') == true]",
    ] {
    let expected : @jsonpath.JsonPathError? = try {
      ignore(@jsonpath.parse(q, registry~))
      None
    } catch {
      e => Some(e)
    }
    assert_true(expected is Some(_))
    let got : @jsonpath.JsonPathError? = try {
      ignore(@jsonpath.query_paths(q, data, registry~))
      None
    } catch {
      e => Some(e)
    }
    assert_eq(got, expected, msg=q)
  }
}
