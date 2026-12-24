///|
fn forced_registry() -> @jsonpath.FuncRegistry {
  let reg = @jsonpath.FuncRegistry::default()
  reg.register(
    "continuation_identity",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  reg
}

///|
fn forced_query(full : String) -> String {
  let b = StringBuilder()
  b.write_string("$[?")
  for _ in 0..<80 {
    b.write_string("continuation_identity(")
  }
  b.write_string(full[3:full.length() - 1].to_owned())
  for _ in 0..<80 {
    b.write_char(')')
  }
  b.write_char(']')
  b.to_string()
}

///|
test "forced continuation: nested scheduler preserves descendant preorder, mixed selector duplicates and path snapshots" {
  let registry = forced_registry()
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
    @jsonpath.query_paths(
      forced_query("$[?capture(@..['tag',?@.ok,'tag'])]"),
      doc,
      registry~,
    ),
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
test "forced continuation: nested scheduler keeps function argument types and exact short-circuit call order" {
  let registry = forced_registry()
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
  assert_eq(@jsonpath.query_paths(forced_query(query), doc, registry~), ["$[0]"])
  assert_eq(calls, ["yes", "left", "right", "yes2"])
}

///|
test "forced continuation: NodesType function composition in nested filter and Nothing comparisons" {
  let registry = forced_registry()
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
  assert_eq(@jsonpath.query_paths(forced_query(q), doc, registry~), ["$[0]"])
  assert_eq(
    @jsonpath.query_paths(
      forced_query("$[?@.groups[?@.missing == null]]"),
      doc,
      registry~,
    ),
    [],
  )
  assert_eq(
    @jsonpath.query_paths(
      forced_query("$[?@.groups[?@.missing == @.absent]]"),
      doc,
      registry~,
    ),
    ["$[0]", "$[1]"],
  )
}
