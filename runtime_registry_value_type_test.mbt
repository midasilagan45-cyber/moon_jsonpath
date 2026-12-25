///|
fn nested_registry_test(query : String, nested : Bool) -> String {
  if !nested {
    return "$[?" + query + "]"
  }
  let b = StringBuilder()
  b.write_string("$[?")
  for _ in 0..<80 {
    b.write_string("idlogic(")
  }
  b.write_string(query)
  for _ in 0..<80 {
    b.write_char(')')
  }
  b.write_char(']')
  b.to_string()
}

///|
test "runtime literal Value cannot be sent to callback declaring LogicalType" {
  for nested in [false, true] {
    let parse_reg = @jsonpath.FuncRegistry::default()
    let eval_reg = @jsonpath.FuncRegistry::default()
    for r in [parse_reg, eval_reg] {
      r.register("idlogic", [LogicalType], LogicalType, fn(a) { a[0] })
    }
    parse_reg.register("gate", [ValueType], LogicalType, fn(_) { Logical(true) })
    let mut wrong = 0
    eval_reg.register("gate", [LogicalType], LogicalType, fn(a) {
      match a[0] {
        Logical(_) => ()
        _ => wrong += 1
      }
      Logical(true)
    })
    let doc = Json::array([Json::number(1), Json::number(2)])
    let compiled = @jsonpath.parse(
      nested_registry_test("gate(1)", nested),
      registry=parse_reg,
    )
    assert_eq(compiled.eval_paths(doc, registry=eval_reg), [])
    assert_eq(wrong, 0)
  }
}

///|
test "runtime return value must have declared type before consumer uses it" {
  let reg = @jsonpath.FuncRegistry::default()
  reg.register("contract", [], LogicalType, fn(_) { Nodes([]) })
  let doc = Json::array([Json::number(1)])
  assert_eq(@jsonpath.query_paths("$[?contract()]", doc, registry=reg), [])
  reg.register("contract", [], LogicalType, fn(_) {
    let nodes = @jsonpath.query("$", Json::number(1)) catch { _ => [] }
    Nodes(nodes)
  })
  // A LogicalType function returning a nonempty Nodes must not be treated as a true logical.
  assert_eq(@jsonpath.query_paths("$[?contract()]", doc, registry=reg), [])
}

///|
test "mutation of a same-arity signature during evaluation must not pass mismatched values" {
  for nested in [false, true] {
    let registry = @jsonpath.FuncRegistry::default()
    registry.register("idlogic", [LogicalType], LogicalType, fn(a) { a[0] })
    let params : Array[@jsonpath.FuncType] = [ValueType, ValueType]
    let mut inner = 0
    let mut outer = 0
    registry.register("mutate", [], ValueType, fn(_) {
      inner += 1
      params[0] = NodesType
      Value(Some(Json::number(2)))
    })
    registry.register("gate", params, LogicalType, fn(_) {
      outer += 1
      Logical(true)
    })
    let q = @jsonpath.parse(
      nested_registry_test("gate(1,mutate())", nested),
      registry~,
    )
    assert_eq(q.eval_paths(Json::array([Json::number(1)]), registry~), [])
    assert_eq(inner, 1)
    assert_eq(outer, 0)
  }
}
