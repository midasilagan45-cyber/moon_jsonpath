///|
test "one pure filter streams a subject, ordered prefix and missing/duplicated suffixes" {
  let query = @jsonpath.parse("$.groups[::-1][?@.enabled==true]['v','v']")
  let document = @json.parse(
    "{\"groups\":[[{\"enabled\":true,\"v\":10}],[{\"enabled\":true},{\"enabled\":false,\"v\":99},{\"enabled\":true,\"v\":null},{\"enabled\":true,\"v\":8}]]}",
  )
  assert_eq(query.eval_first(document), Some(Json::null()))
  assert_true(query.eval_exists(document))
  assert_eq(query.eval_values(document), [
    Json::null(),
    Json::null(),
    Json::number(8),
    Json::number(8),
    Json::number(10),
    Json::number(10),
  ])
  assert_eq(query.eval_paths(document), [
    "$['groups'][1][2]['v']", "$['groups'][1][2]['v']", "$['groups'][1][3]['v']",
    "$['groups'][1][3]['v']", "$['groups'][0][0]['v']", "$['groups'][0][0]['v']",
  ])
}

///|
test "compiled query is re-inspected if a public AST selector changes between evaluations" {
  let registry = @jsonpath.FuncRegistry::default()
  let captures : Array[Json] = []
  // In particular, the name of a standard function does not imply purity.
  registry.register(
    "match",
    [@jsonpath.FuncType::ValueType, @jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(value)) {
        captures.push(value)
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  let q = @jsonpath.parse("$[?@.id>=1].id", registry~)
  let doc = @json.parse("[{\"id\":1},{\"id\":2},{\"id\":3}]")
  assert_eq(q.eval_first(doc, registry~), Some(Json::number(1)))
  assert_true(captures.is_empty())
  let with_callback = @jsonpath.parse("$[?match(@.id,'unused')].id", registry~)
  q.segments[0] = with_callback.segments[0]
  assert_eq(q.eval_first(doc, registry~), Some(Json::number(1)))
  assert_eq(captures, [Json::number(1), Json::number(2), Json::number(3)])
  captures.clear()
  assert_true(q.eval_exists(doc, registry~))
  assert_eq(captures, [Json::number(1), Json::number(2), Json::number(3)])
}

///|
test "later callback effects remain visible to pure suffix and nested predicates" {
  for
    path in [
      "$[?touch(@.id)].id", "$[?@.probe[?touch(@)]].id", "$[?@.id==1 || touch(@.id)].id",
    ] {
    let first : Map[String, Json] = {
      "id": Json::number(1),
      "probe": Json::array([Json::number(1)]),
    }
    let second : Map[String, Json] = {
      "id": Json::number(2),
      "probe": Json::array([Json::number(2)]),
    }
    let doc = Json::array([Json::object(first), Json::object(second)])
    let registry = @jsonpath.FuncRegistry::default()
    let calls : Array[Json] = []
    registry.register(
      "touch",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        if args[0] is @jsonpath.FuncValue::Value(Some(value)) {
          calls.push(value)
          if value == Json::number(2) {
            first["id"] = Json::number(99)
          }
        }
        @jsonpath.FuncValue::Logical(true)
      },
    )
    let compiled = @jsonpath.parse(path, registry~)
    assert_eq(compiled.eval_first(doc, registry~), Some(Json::number(99)))
    assert_eq(calls.last(), Some(Json::number(2)))
  }
}

///|
test "one-member specialization follows all existing comparison types and both operand orientations" {
  let doc = @json.parse(
    "[{},null,false,{\"x\":null},{\"x\":false},{\"x\":true},{\"x\":5},{\"x\":7},{\"x\":\"\\ue000\"},{\"x\":\"🙂\"},{\"x\":[]}]",
  )
  for literal in ["null", "false", "true", "7", "6.5", "'\\ue000'", "'🙂'"] {
    for op in ["==", "!=", "<", "<=", ">", ">="] {
      for reversed in [false, true] {
        let predicate = if reversed {
          literal + op + "@.x"
        } else {
          "@.x" + op + literal
        }
        let q = @jsonpath.parse("$[?" + predicate + "]")
        let full = q.eval_values(doc)
        assert_eq(q.eval_first(doc), full.get(0))
        assert_eq(q.eval_exists(doc), !full.is_empty())
      }
    }
  }
}
