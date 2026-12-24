///|
test "1800 pending child stages backtrack to a later input branch" {
  let depth = 1800
  let mut dead = Json::object({ "other": Json::number(1) })
  let mut good = Json::object({ "wanted": Json::number(7) })
  let p = StringBuilder()
  p.write_string("$[*]")
  for _ in 0..<depth {
    dead = Json::array([dead])
    good = Json::array([good])
    p.write_string("[*]")
  }
  p.write_string(".wanted")
  let root = Json::array([dead, good])
  let path = p.to_string()
  assert_eq(@jsonpath.query_first(path, root), Some(Json::number(7)))
  assert_true(@jsonpath.exists(path, root))
  assert_eq(@jsonpath.query_values(path, root), [Json::number(7)])
}

///|
test "descendant resumes after a deep unsuccessful subtree" {
  let mut dead = Json::object({ "other": Json::number(0) })
  for _ in 0..<4000 {
    dead = Json::array([dead])
  }
  let root = Json::array([
    dead,
    Json::object({ "wanted": Json::null() }),
    Json::object({ "wanted": Json::number(2) }),
  ])
  assert_eq(@jsonpath.query_first("$..wanted", root), Some(Json::null()))
  assert_true(@jsonpath.exists("$..wanted", root))
  assert_eq(@jsonpath.query_values("$..wanted", root), [
    Json::null(),
    Json::number(2),
  ])
}

///|
test "a later registered callback may mutate the earlier returned node" {
  let early = Json::object({ "score": Json::number(0) })
  let doc = Json::array([early, Json::object({ "score": Json::number(1) })])
  let registry = @jsonpath.FuncRegistry::default()
  let mut called = 0
  registry.register(
    "touch",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(_) {
      called += 1
      if called == 2 {
        if early is Json::Object(fields) {
          fields["score"] = Json::number(99)
        }
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  // The non-pure query must finish remaining callbacks before returning the
  // first result. Stopping just after the first filter hit would return 0.
  let hit = @jsonpath.query_first("$[?touch(@)]", doc, registry~)
  assert_eq(called, 2)
  assert_eq(hit, Some(Json::object({ "score": Json::number(99) })))
}
