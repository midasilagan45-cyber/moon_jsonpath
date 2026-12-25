///|
test "deep singular prefix followed by branching and later filter preserves exact demand" {
  let depth = 3400
  let mut good = Json::array([
    Json::object({ "hit": Json::null() }),
    Json::object({}),
  ])
  let mut bad = Json::array([Json::object({})])
  let path = StringBuilder()
  path.write_char('@')
  for _ in 0..<depth {
    good = Json::array([good])
    bad = Json::array([bad])
    path.write_string("[0]")
  }
  let prefix = path.to_string()
  let doc = Json::array([good, bad])
  let registry = @jsonpath.FuncRegistry::default()
  let mut calls = 0
  registry.register(
    "deep_mark",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(_) {
      calls += 1
      @jsonpath.FuncValue::Logical(true)
    },
  )
  assert_eq(
    @jsonpath.query_paths("$[?" + prefix + "[*].hit]", doc, registry~),
    ["$[0]"],
  )
  assert_eq(
    @jsonpath.query_paths("$[?" + prefix + "[0].hit]", doc, registry~),
    ["$[0]"],
  )
  assert_eq(
    @jsonpath.query_paths(
      "$[?" + prefix + "[?deep_mark(@)].hit]",
      doc,
      registry~,
    ),
    ["$[0]"],
  )
  assert_eq(calls, 3)
}
