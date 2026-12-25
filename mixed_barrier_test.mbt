///|
test "mixed value APIs preserve actual selected slots after host callback mutation" {
  for mode in ["paths", "values", "compiled", "first", "exists"] {
    let values : Array[Json] = [Json::number(1), Json::number(2)]
    let doc = Json::array(values)
    let registry = @jsonpath.FuncRegistry::default()
    let observed : Array[Json] = []
    registry.register("replace", [ValueType], LogicalType, fn(args) {
      if args[0] is Value(Some(value)) {
        observed.push(value)
      }
      if observed.length() == 1 {
        values[0] = Json::number(100)
      }
      Logical(true)
    })
    let query = "$[?replace(@)]"
    match mode {
      "paths" => {
        let nodes = @jsonpath.query(query, doc, registry~)
        assert_eq(nodes.map(fn(node) { node.path.to_string() }), [
          "$[0]", "$[1]",
        ])
        assert_eq(nodes.map(fn(node) { node.value }), [
          Json::number(100),
          Json::number(2),
        ])
      }
      "values" =>
        assert_eq(@jsonpath.query_values(query, doc, registry~), [
          Json::number(100),
          Json::number(2),
        ])
      "compiled" =>
        assert_eq(
          @jsonpath.parse(query, registry~).eval_values(doc, registry~),
          [Json::number(100), Json::number(2)],
        )
      "first" =>
        assert_eq(
          @jsonpath.query_first(query, doc, registry~),
          Some(Json::number(100)),
        )
      _ => assert_true(@jsonpath.exists(query, doc, registry~))
    }
    assert_eq(observed, [Json::number(1), Json::number(2)])
  }
}

///|
test "callbacks later in a filter barrier can mutate an earlier match before its pure suffix" {
  for mode in ["paths", "values", "compiled", "first", "exists"] {
    let first : Map[String, Json] = {
      "id": Json::number(1),
      "v": Json::number(1),
    }
    let doc = Json::array([
      Json::object(first),
      Json::object({ "id": Json::number(2), "v": Json::number(2) }),
    ])
    let registry = @jsonpath.FuncRegistry::default()
    let observed : Array[Json] = []
    registry.register("mutate", [ValueType], LogicalType, fn(args) {
      if args[0] is Value(Some(value)) {
        observed.push(value)
        if value == Json::number(2) {
          first["v"] = Json::number(99)
        }
      }
      Logical(true)
    })
    let query = "$[?mutate(@.id),0].v"
    let expected = [Json::number(99), Json::number(2), Json::number(99)]
    match mode {
      "paths" => {
        let nodes = @jsonpath.query(query, doc, registry~)
        assert_eq(nodes.map(fn(node) { node.path.to_string() }), [
          "$[0]['v']", "$[1]['v']", "$[0]['v']",
        ])
        assert_eq(nodes.map(fn(node) { node.value }), expected)
      }
      "values" =>
        assert_eq(@jsonpath.query_values(query, doc, registry~), expected)
      "compiled" =>
        assert_eq(
          @jsonpath.parse(query, registry~).eval_values(doc, registry~),
          expected,
        )
      "first" =>
        assert_eq(
          @jsonpath.query_first(query, doc, registry~),
          Some(Json::number(99)),
        )
      _ => assert_true(@jsonpath.exists(query, doc, registry~))
    }
    assert_eq(observed, [Json::number(1), Json::number(2)])
  }
}

///|
test "mixed path spans retain independent path arrays for both outer and callback duplicate occurrences" {
  let registry = @jsonpath.FuncRegistry::default()
  let captured : Array[@jsonpath.Node] = []
  registry.register("keep", [], LogicalType, fn(_) { Logical(true) })
  registry.register("capture", [NodesType], LogicalType, fn(args) {
    if args[0] is Nodes(nodes) {
      captured.append(nodes)
      nodes[0].path.segments.push(@jsonpath.PathSegment::Name("changed"))
    }
    Logical(true)
  })
  let raw =
    #|[{"items":[{"a":{"v":1}}]}]
  let doc = @json.parse(raw)
  let q = "$[?capture(@.items[?keep(),0]['a','a'].v),0].items[?keep(),0]['a','a'].v"
  let nodes = @jsonpath.query(q, doc, registry~)
  assert_eq(nodes.length(), 8)
  assert_eq(captured.length(), 4)
  assert_eq(captured[0].path.to_string(), "$['items'][0]['a']['v']['changed']")
  for i in 1..<captured.length() {
    assert_eq(captured[i].path.to_string(), "$['items'][0]['a']['v']")
  }
  nodes[0].path.segments.push(@jsonpath.PathSegment::Name("outer"))
  assert_eq(nodes[0].path.to_string(), "$[0]['items'][0]['a']['v']['outer']")
  for i in 1..<nodes.length() {
    assert_eq(nodes[i].path.to_string(), "$[0]['items'][0]['a']['v']")
  }
}
