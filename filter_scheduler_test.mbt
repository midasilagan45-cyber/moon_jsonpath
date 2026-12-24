///|
test "nested scheduler preserves descendant preorder, mixed selector duplicates and path snapshots" {
  let registry = @jsonpath.FuncRegistry::default()
  let observed : Array[String] = []
  registry.register(
    "capture",
    [@jsonpath.FuncType::NodesType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Nodes(nodes) => {
          for node in nodes {
            observed.push(node.path.to_string())
          }
          @jsonpath.FuncValue::Logical(true)
        }
        _ => @jsonpath.FuncValue::Logical(false)
      }
    },
  )
  let raw =
    #|[{"tag":"root","children":[{"ok":true,"tag":"A","nested":{"tag":"deep","ok":null}},{"tag":"B"}],"tail":{"ok":false,"tag":"T"}}]
  let doc = @json.parse(raw)
  assert_eq(
    @jsonpath.query_paths("$[?capture(@..['tag',?@.ok,'tag'])]", doc, registry~),
    ["$[0]"],
  )
  assert_eq(observed, [
    "$['tag']", "$['tail']", "$['tag']", "$['children'][0]", "$['children'][0]['tag']",
    "$['children'][0]['nested']", "$['children'][0]['tag']", "$['children'][0]['nested']['tag']",
    "$['children'][0]['nested']['tag']", "$['children'][1]['tag']", "$['children'][1]['tag']",
    "$['tail']['tag']", "$['tail']['tag']",
  ])
}

///|
test "nested scheduler keeps function argument types and exact short-circuit call order" {
  let registry = @jsonpath.FuncRegistry::default()
  let calls : Array[String] = []
  registry.register(
    "mark",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => {
          calls.push(s)
          @jsonpath.FuncValue::Logical(s.has_prefix("yes"))
        }
        _ => @jsonpath.FuncValue::Logical(false)
      }
    },
  )
  registry.register(
    "identity",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  registry.register(
    "emit_value",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => calls.push(s)
        _ => ()
      }
      args[0]
    },
  )
  let doc = @json.parse("[{\"kids\":[{}]}]")
  let query = "$[?@.kids[?identity(mark('yes') || mark('skip')) && (emit_value('left') == emit_value('right') || mark('yes2'))]]"
  assert_eq(@jsonpath.query_paths(query, doc, registry~), ["$[0]"])
  assert_eq(calls, ["yes", "left", "right", "yes2"])
}

///|
test "NodesType function composition in nested filter and Nothing comparisons" {
  let registry = @jsonpath.FuncRegistry::default()
  registry.register(
    "identity_nodes",
    [@jsonpath.FuncType::NodesType],
    @jsonpath.FuncType::NodesType,
    fn(args) { args[0] },
  )
  let doc = @json.parse(
    "[{\"groups\":[{\"items\":[{\"price\":3,\"ok\":true},{\"price\":5}]}]},{\"groups\":[{\"items\":[]}]}]",
  )
  let q = "$[?@.groups[?value(identity_nodes(@.items[?@.ok].price)) == 3]]"
  assert_eq(@jsonpath.query_paths(q, doc, registry~), ["$[0]"])
  assert_eq(@jsonpath.query_paths("$[?@.groups[?@.missing == null]]", doc), [])
  assert_eq(
    @jsonpath.query_paths("$[?@.groups[?@.missing == @.absent]]", doc),
    ["$[0]", "$[1]"],
  )
}

///|
test "deep cached errors are replayed at actual selector, not before earlier type error" {
  let b = StringBuilder()
  b.write_string("$[?length(@) || ")
  for _ in 0..<2000 {
    b.write_string("@[?")
  }
  b.write_string("unknown_fn(@)")
  for _ in 0..<2000 {
    b.write_char(']')
  }
  b.write_char(']')
  let err : @jsonpath.JsonPathError? = try {
    ignore(@jsonpath.parse(b.to_string()))
    None
  } catch {
    e => Some(e)
  }
  assert_eq(
    err,
    Some(
      @jsonpath.JsonPathError::TypeError(
        3, "function 'length' returns ValueType and cannot be used directly as a test expression",
      ),
    ),
  )
}
