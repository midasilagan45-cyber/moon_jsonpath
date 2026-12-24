///|
fn deep_function_text(
  name : String,
  depth : Int32,
  argument : String,
) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_string(name)
    b.write_char('(')
  }
  b.write_string(argument)
  for _ in 0..<depth {
    b.write_char(')')
  }
  b.to_string()
}

///|
fn deep_function_registry() -> @jsonpath.FuncRegistry {
  let reg = @jsonpath.FuncRegistry::default()
  reg.register(
    "identity_value",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(args) { args[0] },
  )
  reg.register(
    "identity_logical",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  reg.register(
    "identity_nodes",
    [@jsonpath.FuncType::NodesType],
    @jsonpath.FuncType::NodesType,
    fn(args) { args[0] },
  )
  reg
}

///|
test "2000 nested ValueType function calls and argument context" {
  let reg = deep_function_registry()
  let doc = @json.parse("[{\"a\":1},{\"a\":2},{}]")
  let query = "$[?" +
    deep_function_text("identity_value", 2000, "@.a") +
    " == 1]"
  assert_eq(@jsonpath.query_paths(query, doc, registry=reg), ["$[0]"])
}

///|
test "2000 nested LogicalType and NodesType function calls" {
  let reg = deep_function_registry()
  let doc = @json.parse("[{\"a\":null},{\"a\":false},{}]")
  for name in ["identity_logical", "identity_nodes"] {
    let query = "$[?" + deep_function_text(name, 2000, "@.a") + "]"
    assert_eq(@jsonpath.query_paths(query, doc, registry=reg), ["$[0]", "$[1]"])
  }
}

///|
test "deep function caller retains contextual static type diagnosis" {
  let reg = deep_function_registry()
  let depth = 2000
  let query = "$[?" +
    deep_function_text("identity_value", depth, "match(@, 'x')") +
    " == 1]"
  let err : @jsonpath.JsonPathError? = try {
    ignore(@jsonpath.parse(query, registry=reg))
    None
  } catch {
    e => Some(e)
  }
  assert_eq(
    err,
    Some(
      @jsonpath.JsonPathError::TypeError(
        3 + 15 * depth,
        "function 'identity_value' expects ValueType argument",
      ),
    ),
  )
}
