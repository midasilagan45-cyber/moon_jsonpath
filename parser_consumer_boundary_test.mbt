///|
fn parser_boundary_error(
  text : String,
  registry~ : @jsonpath.FuncRegistry = @jsonpath.FuncRegistry::default(),
) -> @jsonpath.JsonPathError? {
  try {
    ignore(@jsonpath.parse(text, registry~))
    None
  } catch {
    e => Some(e)
  }
}

///|
test "ValueType requires syntactically singular bracket selector without internal whitespace" {
  for
    (query, pos, name) in [
      ("$[?length(@[ 'a' ])==1]", 13, "length"),
      ("$[?length(@['a' ])==1]", 16, "length"),
      ("$[?length(@[ 0])==1]", 13, "length"),
      ("$[?length(@[0 ])==1]", 14, "length"),
      ("$[?match(@[ 'k' ], 'x')]", 12, "match"),
    ] {
    assert_eq(
      parser_boundary_error(query),
      Some(
        @jsonpath.JsonPathError::TypeError(
          pos,
          "function '\{name}' expects ValueType; whitespace inside singular selector",
        ),
      ),
      msg=query,
    )
  }
}

///|
test "bracket whitespace stays valid for general NodesType LogicalType and segment separation" {
  let doc = @json.parse("[{\"a\":\"x\"}]")
  let registry = @jsonpath.FuncRegistry::default()
  registry.register(
    "truth",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  for
    query in [
      "$[?length(@ ['a']) == 1]", "$[?length(@['a'] ) == 1]", "$[?count(@[ 'a' ]) == 1]",
      "$[?value(@[ 'a' ]) == 'x']", "$[?truth(@[ 'a' ])]", "$[?@[ 'a' ]]",
    ] {
    assert_eq(@jsonpath.query_paths(query, doc, registry~), ["$[0]"], msg=query)
  }
  assert_eq(
    parser_boundary_error("$[?length(@['a','a'])==1]"),
    Some(
      @jsonpath.JsonPathError::TypeError(
        10, "function 'length' expects ValueType; non-singular query must be wrapped with value()",
      ),
    ),
  )
}

///|
test "registered names do not relax RFC function-name grammar" {
  let registry = @jsonpath.FuncRegistry::default()
  for name in ["Foo", "_f", "fooBar", "中文", "a😀"] {
    registry.register(name, [], @jsonpath.FuncType::LogicalType, fn(_) {
      @jsonpath.FuncValue::Logical(true)
    })
    assert_true(registry.get(name) is Some(_), msg=name)
    assert_eq(
      parser_boundary_error("$[?" + name + "()]", registry~),
      Some(
        @jsonpath.JsonPathError::ParseError(
          3,
          "invalid function name '\{name}'",
        ),
      ),
      msg=name,
    )
  }
  let doc = Json::array([Json::null()])
  for name in ["a", "f_0", "lower_case2", "true"] {
    registry.register(name, [], @jsonpath.FuncType::LogicalType, fn(_) {
      @jsonpath.FuncValue::Logical(true)
    })
    assert_eq(@jsonpath.query_paths("$[?" + name + "()]", doc, registry~), [
      "$[0]",
    ])
  }
  assert_eq(
    parser_boundary_error("$[?no_such()]", registry~),
    Some(@jsonpath.JsonPathError::UnknownFunction(3, "no_such")),
  )
  let object = Json::object({
    "Foo": Json::object({ "_f": Json::object({ "中文": Json::null() }) }),
  })
  assert_eq(@jsonpath.query_paths("$.Foo._f.中文", object), [
    "$['Foo']['_f']['中文']",
  ])
}

///|
test "deep cached ValueType whitespace error reports the original scalar offset" {
  let reg = @jsonpath.FuncRegistry::default()
  reg.register(
    "id_value",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(args) { args[0] },
  )
  let b = StringBuilder()
  b.write_string("$[?")
  for _ in 0..<1400 {
    b.write_string("id_value(")
  }
  let pos = b.to_string().length() + 10
  b.write_string("length(@[ 'a' ])")
  for _ in 0..<1400 {
    b.write_char(')')
  }
  b.write_string("==1]")
  assert_eq(
    parser_boundary_error(b.to_string(), registry=reg),
    Some(
      @jsonpath.JsonPathError::TypeError(
        pos, "function 'length' expects ValueType; whitespace inside singular selector",
      ),
    ),
  )
}

///|
test "deep cached invalid name is not replayed before an earlier type error" {
  let reg = @jsonpath.FuncRegistry::default()
  reg.register(
    "id_logical",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  reg.register("Foo", [], @jsonpath.FuncType::LogicalType, fn(_) {
    @jsonpath.FuncValue::Logical(true)
  })
  let b = StringBuilder()
  b.write_string("$[?length(@) || ")
  for _ in 0..<1200 {
    b.write_string("id_logical(")
  }
  b.write_string("Foo()")
  for _ in 0..<1200 {
    b.write_char(')')
  }
  b.write_char(']')
  assert_eq(
    parser_boundary_error(b.to_string(), registry=reg),
    Some(
      @jsonpath.JsonPathError::TypeError(
        3, "function 'length' returns ValueType and cannot be used directly as a test expression",
      ),
    ),
  )
}

///|
test "long ValueType singular paths select exact scalar and keep allowed segment whitespace" {
  let depth = 4500
  let mut node = Json::string("😀")
  let b = StringBuilder()
  b.write_string("$[?length(@")
  for i in 0..<depth {
    node = Json::array([node])
    if i % 31 == 0 {
      b.write_char(' ')
    }
    b.write_string("[0]")
  }
  b.write_string(")==1]")
  assert_eq(@jsonpath.query_paths(b.to_string(), Json::array([node])), ["$[0]"])
}

///|
test "wide union duplicates and escaped supplementary key round trip" {
  let b = StringBuilder()
  b.write_string("$[")
  for i in 0..<7000 {
    if i > 0 {
      b.write_char(',')
    }
    b.write_char('0')
  }
  b.write_char(']')
  let doc = Json::array([Json::null()])
  let compiled = @jsonpath.parse(b.to_string())
  assert_eq(compiled.eval_paths(doc), Array::make(7000, "$[0]"))
  assert_eq(compiled.eval_values(doc), Array::make(7000, Json::null()))
  let key = "a😀".repeat(2000) + "\n'\\"
  let path = StringBuilder()
  path.write_string("$['")
  for _ in 0..<2000 {
    path.write_string("a\\uD83D\\uDE00")
  }
  path.write_string("\\n\\'\\\\']")
  let actual = @jsonpath.query(
    path.to_string(),
    Json::object(Map([(key, Json::number(9))])),
  )
  assert_eq(actual.length(), 1)
  assert_eq(actual[0].value, Json::number(9))
  assert_eq(actual[0].path.segments, [@jsonpath.PathSegment::Name(key)])
}

///|
test "lexical errors use Unicode scalar offsets and exact escape diagnostics" {
  assert_eq(
    parser_boundary_error("$['🙂']['\\uD800x']"),
    Some(
      @jsonpath.JsonPathError::LexError(
        8, "unpaired high surrogate in string literal",
      ),
    ),
  )
  assert_eq(
    parser_boundary_error("$['🙂']['\\uDC00']"),
    Some(
      @jsonpath.JsonPathError::LexError(
        8, "unpaired low surrogate in string literal",
      ),
    ),
  )
  assert_eq(
    parser_boundary_error("$#" + "😀".repeat(100000)),
    Some(@jsonpath.JsonPathError::LexError(1, "unexpected character '#'")),
  )
  let huge = "$[" + "9".repeat(30000) + "]"
  assert_true(parser_boundary_error(huge) is Some(_))
}
