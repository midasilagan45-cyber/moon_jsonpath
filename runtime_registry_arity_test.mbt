///|
fn arity_query(mismatch : String, nested : Bool) -> String {
  let b = StringBuilder()
  b.write_string("$[?")
  if nested {
    for _ in 0..<80 {
      b.write_string("identity(")
    }
  }
  b.write_string(mismatch)
  if nested {
    for _ in 0..<80 {
      b.write_char(')')
    }
  }
  b.write_char(']')
  b.to_string()
}

///|
fn mismatched_runtime_signature(nested : Bool, shorter : Bool) -> Unit raise {
  let parse_registry = @jsonpath.FuncRegistry::default()
  let runtime_registry = @jsonpath.FuncRegistry::default()
  for registry in [parse_registry, runtime_registry] {
    registry.register("identity", [LogicalType], LogicalType, fn(args) {
      args[0]
    })
  }
  parse_registry.register("gate", [ValueType], LogicalType, fn(_) {
    Logical(true)
  })
  let mut called = 0
  let dynamic_types : Array[@jsonpath.FuncType] = if shorter {
    []
  } else {
    [ValueType, ValueType]
  }
  runtime_registry.register("gate", dynamic_types, LogicalType, fn(_) {
    called += 1
    Logical(true)
  })
  let compiled = @jsonpath.parse(
    arity_query("gate(@)", nested),
    registry=parse_registry,
  )
  let doc = Json::array([Json::number(1), Json::number(2)])
  assert_eq(compiled.eval_paths(doc, registry=runtime_registry), [])
  assert_eq(called, 0)
  assert_eq(compiled.eval_values(doc, registry=runtime_registry), [])
  assert_eq(called, 0)
  assert_eq(compiled.eval_paths(doc, registry=parse_registry), ["$[0]", "$[1]"])
}

///|
test "runtime registry shorter signature rejects mismatched direct call" {
  mismatched_runtime_signature(false, true)
}

///|
test "runtime registry longer signature rejects mismatched direct call" {
  mismatched_runtime_signature(false, false)
}

///|
test "runtime registry shorter signature rejects mismatched scheduled call" {
  mismatched_runtime_signature(true, true)
}

///|
test "runtime registry longer signature rejects mismatched scheduled call" {
  mismatched_runtime_signature(true, false)
}

///|
test "runtime signature array changed during earlier argument must not trap or invoke with wrong arity" {
  for nested in [false, true] {
    let registry = @jsonpath.FuncRegistry::default()
    registry.register("identity", [LogicalType], LogicalType, fn(args) {
      args[0]
    })
    let params : Array[@jsonpath.FuncType] = [ValueType, ValueType]
    let mut inner_calls = 0
    let mut outer_calls = 0
    registry.register("shrink", [], ValueType, fn(_) {
      inner_calls += 1
      params.truncate(0)
      Value(Some(Json::number(1)))
    })
    registry.register("gate", params, LogicalType, fn(_) {
      outer_calls += 1
      Logical(true)
    })
    let compiled = @jsonpath.parse(
      arity_query("gate(shrink(), @)", nested),
      registry~,
    )
    assert_eq(compiled.eval_paths(Json::array([Json::number(1)]), registry~), [])
    assert_eq(inner_calls, 1)
    assert_eq(outer_calls, 0)
  }
}
