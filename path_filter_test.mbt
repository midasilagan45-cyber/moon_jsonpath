///|
fn path_capture_query(wrapped : Bool) -> String {
  let b = StringBuilder()
  b.write_string("$.groups[?")
  if wrapped {
    for _ in 0..<80 {
      b.write_string("path_identity(")
    }
  }
  b.write_string("capture(@..['hit','hit'][::-1],$.global[*].id)")
  if wrapped {
    for _ in 0..<80 {
      b.write_char(')')
    }
  }
  b.write_char(']')
  b.to_string()
}

///|
test "pure multi-segment subqueries preserve Node arguments in direct and scheduled filters" {
  let doc = @json.parse(
    "{\"groups\":[{\"hit\":[1,2],\"nested\":{\"hit\":[null]}},{\"hit\":[3]}],\"global\":[{\"id\":10},{\"id\":11}]}",
  )
  let expected = [
    "$['hit'][1]", "$['hit'][0]", "$['hit'][1]", "$['hit'][0]", "$['nested']['hit'][0]",
    "$['nested']['hit'][0]", "$['global'][0]['id']", "$['global'][1]['id']", "$['hit'][0]",
    "$['hit'][0]", "$['global'][0]['id']", "$['global'][1]['id']",
  ]
  for wrapped in [false, true] {
    let paths : Array[String] = []
    let retained : Array[@jsonpath.Node] = []
    let registry = @jsonpath.FuncRegistry::default()
    registry.register(
      "path_identity",
      [@jsonpath.FuncType::LogicalType],
      @jsonpath.FuncType::LogicalType,
      fn(args) { args[0] },
    )
    registry.register(
      "capture",
      [@jsonpath.FuncType::NodesType, @jsonpath.FuncType::NodesType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        for arg in args {
          if arg is @jsonpath.FuncValue::Nodes(nodes) {
            for node in nodes {
              paths.push(node.path.to_string())
              retained.push(node)
            }
            if !nodes.is_empty() {
              nodes[0].path.segments.push(
                @jsonpath.PathSegment::Name("changed"),
              )
            }
          }
        }
        @jsonpath.FuncValue::Logical(true)
      },
    )
    assert_eq(
      @jsonpath.query_paths(path_capture_query(wrapped), doc, registry~),
      ["$['groups'][0]", "$['groups'][1]"],
    )
    assert_eq(paths, expected)
    assert_eq(retained[0].path.to_string(), "$['hit'][1]['changed']")
    assert_eq(retained[2].path.to_string(), "$['hit'][1]")
    assert_eq(retained[6].path.to_string(), "$['global'][0]['id']['changed']")
    assert_eq(retained[10].path.to_string(), "$['global'][0]['id']['changed']")
    assert_eq(retained[7].path.to_string(), "$['global'][1]['id']")
    assert_eq(retained[11].path.to_string(), "$['global'][1]['id']")
  }
}

///|
test "filter callback can mutate a document between pure multi-stage subqueries" {
  let early = Json::object({
    "payload": Json::object({ "hit": Json::number(1) }),
  })
  let root = Json::array([
    early,
    Json::object({ "payload": Json::object({ "hit": Json::number(2) }) }),
  ])
  let registry = @jsonpath.FuncRegistry::default()
  let trace : Array[Json] = []
  let mut calls = 0
  registry.register(
    "modify",
    [@jsonpath.FuncType::NodesType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      calls += 1
      if args[0] is @jsonpath.FuncValue::Nodes(nodes) {
        for node in nodes {
          trace.push(node.value)
        }
      }
      if calls == 1 && early is Json::Object(fields) {
        fields["payload"] = Json::object({ "hit": Json::number(99) })
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  assert_eq(
    @jsonpath.query_paths(
      "$[?modify($[*].payload.hit)].payload.hit",
      root,
      registry~,
    ),
    ["$[0]['payload']['hit']", "$[1]['payload']['hit']"],
  )
  assert_eq(trace, [
    Json::number(1),
    Json::number(2),
    Json::number(99),
    Json::number(2),
  ])
}
