///|
test "flat string equality and existence retain ordered results and null" {
  let doc = @json.parse(
    "{\"x\":[{\"type\":\"array\",\"v\":null},{\"type\":\"array\"},{\"type\":\"other\",\"v\":9},{\"type\":[],\"v\":9},{\"type\":{},\"v\":9},{\"type\":false,\"v\":9},{\"type\":0,\"v\":9},{\"type\":null,\"v\":9},{\"v\":9},null,{\"type\":\"array\",\"v\":4},{\"type\":\"数组\",\"v\":7}]}",
  )
  let q = @jsonpath.parse("$.x[?@.type=='array' && @.v].v")
  let want = [Json::null(), Json::number(4)]
  assert_eq(q.eval_values(doc), want)
  assert_eq(q.eval(doc).map(fn(n) { n.value }), want)
  assert_eq(q.eval_paths(doc), ["$['x'][0]['v']", "$['x'][10]['v']"])
  assert_eq(q.eval_first(doc), Some(Json::null()))
  assert_true(q.eval_exists(doc))
  assert_eq(
    @jsonpath.prepare_values("$.x[?@.type=='array' && @.v].v").eval_values(doc),
    want,
  )
  assert_eq(
    @jsonpath.query_values("$['x','x'][?@.type=='array' && @.v].v", doc),
    [Json::null(), Json::number(4), Json::null(), Json::number(4)],
  )
  assert_eq(@jsonpath.query_values("$.x[?@.type=='数组' && @.v].v", doc), [
    Json::number(7),
  ])
  assert_eq(@jsonpath.query_values("$.x[?'array'==@.type && @.v].v", doc), want)
  assert_eq(
    @jsonpath.query_values("$.x[?@.type=='array' && @.v && @.type].v", doc),
    want,
  )
  assert_eq(@jsonpath.query_values("$.x[?@.v && @.type=='array'].v", doc), want)
  assert_eq(
    @jsonpath.query_values("$.x[?@.type=='array' || @.type=='数组'].v", doc),
    [Json::null(), Json::number(4), Json::number(7)],
  )
}

///|
test "flat second callback observes short-circuit and mutation of later row" {
  let first : Map[String, Json] = {
    "id": Json::number(1),
    "type": Json::string("array"),
  }
  let next : Map[String, Json] = {
    "id": Json::number(2),
    "type": Json::string("other"),
  }
  let last : Map[String, Json] = {
    "id": Json::number(3),
    "type": Json::string("other"),
  }
  let doc = Json::array([
    Json::object(first),
    Json::object(next),
    Json::object(last),
  ])
  let reg = @jsonpath.FuncRegistry::default()
  let calls : Array[Json] = []
  reg.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(value)) {
        calls.push(value)
        if value == Json::number(1) {
          next["type"] = Json::string("array")
        }
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  let path = "$[?@.type=='array' && observe(@.id)].id"
  let q = @jsonpath.parse(path, registry=reg)
  assert_eq(q.eval_values(doc, registry=reg), [Json::number(1), Json::number(2)])
  assert_eq(calls, [Json::number(1), Json::number(2)])
  calls.clear()
  next["type"] = Json::string("other")
  assert_eq(q.eval_first(doc, registry=reg), Some(Json::number(1)))
  assert_eq(calls, [Json::number(1), Json::number(2)])
  calls.clear()
  next["type"] = Json::string("other")
  assert_true(q.eval_exists(doc, registry=reg))
  assert_eq(calls, [Json::number(1), Json::number(2)])
  calls.clear()
  next["type"] = Json::string("other")
  let p = @jsonpath.prepare_values(path, registry=reg)
  assert_eq(p.eval_values(doc), [Json::number(1), Json::number(2)])
  assert_eq(calls, [Json::number(1), Json::number(2)])
  calls.clear()
  next["type"] = Json::string("other")
  q.segments[0] = @jsonpath.parse(
      "$[?@.type=='other' && observe(@.id)].id",
      registry=reg,
    ).segments[0]
  assert_eq(q.eval_values(doc, registry=reg), [Json::number(2), Json::number(3)])
  assert_eq(calls, [Json::number(2), Json::number(3)])
}

///|
test "nested flat raw result retains negation and outer continuation" {
  let doc = @json.parse(
    "[{\"type\":\"array\",\"v\":null,\"id\":1},{\"type\":\"array\",\"id\":2},{\"type\":\"other\",\"v\":8,\"id\":3},{\"type\":\"array\",\"v\":false,\"id\":4}]",
  )
  assert_eq(@jsonpath.query_values("$[?!(@.type=='array' && @.v)].id", doc), [
    Json::number(2),
    Json::number(3),
  ])
  assert_eq(
    @jsonpath.query_values("$[?(@.type=='array' && @.v) || @.id==3].id", doc),
    [Json::number(1), Json::number(3), Json::number(4)],
  )
  assert_eq(
    @jsonpath.query_values("$[?(@.type=='array' && @.v) && @.id>1].id", doc),
    [Json::number(4)],
  )
  let reg = @jsonpath.FuncRegistry::default()
  let calls : Array[Json] = []
  reg.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(v)) {
        calls.push(v)
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  let q = @jsonpath.parse(
    "$[?(@.type=='array' && observe(@.id)) && @.v].id",
    registry=reg,
  )
  assert_eq(q.eval_paths(doc, registry=reg), ["$[0]['id']", "$[3]['id']"])
  assert_eq(calls, [Json::number(1), Json::number(2), Json::number(4)])
}

///|
test "live branch mutation during last callback affects later rows only" {
  let doc = @json.parse(
    "[{\"type\":\"array\",\"id\":1},{\"type\":\"array\",\"id\":2,\"keep\":null},{\"type\":\"array\",\"id\":3}]",
  )
  let reg = @jsonpath.FuncRegistry::default()
  // Register initially so parse can validate the function name and type.
  reg.register(
    "mutate",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(_) { @jsonpath.FuncValue::Logical(true) },
  )
  let q = @jsonpath.parse(
    "$[?@.type=='array' && mutate(@.id)].id",
    registry=reg,
  )
  guard q.segments[0]
    is @jsonpath.Segment::Child(
      [@jsonpath.Selector::Filter(@jsonpath.LogicalExpr::And(branches))],
    ) else {
    abort("AST fixture")
  }
  let repl = @jsonpath.parse("$[?@.keep].id")
  guard repl.segments[0]
    is @jsonpath.Segment::Child([@jsonpath.Selector::Filter(replacement)]) else {
    abort("AST replacement")
  }
  let calls : Array[Json] = []
  reg.register(
    "mutate",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(v)) {
        calls.push(v)
      }
      branches[1] = replacement
      @jsonpath.FuncValue::Logical(true)
    },
  )
  assert_eq(q.eval_values(doc, registry=reg), [Json::number(1), Json::number(2)])
  assert_eq(calls, [Json::number(1)])
}

///|
test "runtime callback can replace registry function for subsequent rows" {
  let doc = @json.parse(
    "[{\"type\":\"array\",\"id\":1},{\"type\":\"array\",\"id\":2},{\"type\":\"other\",\"id\":3}]",
  )
  let reg = @jsonpath.FuncRegistry::default()
  let calls : Array[Json] = []
  reg.register(
    "swap",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(v)) {
        calls.push(v)
      }
      reg.register(
        "swap",
        [@jsonpath.FuncType::ValueType],
        @jsonpath.FuncType::LogicalType,
        fn(args2) {
          if args2[0] is @jsonpath.FuncValue::Value(Some(v)) {
            calls.push(v)
          }
          @jsonpath.FuncValue::Logical(false)
        },
      )
      @jsonpath.FuncValue::Logical(true)
    },
  )
  let q = @jsonpath.parse("$[?@.type=='array' && swap(@.id)].id", registry=reg)
  assert_eq(q.eval(doc, registry=reg).map(fn(n) { n.value }), [Json::number(1)])
  assert_eq(calls, [Json::number(1), Json::number(2)])
}

///|
test "payment filter tests the entire service only for ERROR spans" {
  let doc = @json.parse(
    (
      #|{"spans":[{"level":"ERROR","service":"pay-api"},{"level":"INFO","service":"pay-api"},{"level":"ERROR","service":"repay-api"},{"level":"ERROR","service":4},{"level":"ERROR","service":"pay-队列"},{"level":"ERROR","service":null},{}]}
    ),
  )
  let text = "$.spans[?@.level == \"ERROR\" && match(@.service, \"pay-.*\")]"
  let q = @jsonpath.parse(text)
  let values = [
    @json.parse(
      (
        #|{"level":"ERROR","service":"pay-api"}
      ),
    ),
    @json.parse(
      (
        #|{"level":"ERROR","service":"pay-队列"}
      ),
    ),
  ]
  assert_eq(q.eval_values(doc), values)
  assert_eq(q.eval(doc).map(fn(n) { n.value }), values)
  assert_eq(q.eval_paths(doc), ["$['spans'][0]", "$['spans'][4]"])
  assert_eq(@jsonpath.prepare_values(text).eval_values(doc), values)
  assert_eq(q.eval_first(doc), Some(values[0]))
  assert_true(q.eval_exists(doc))
}

///|
test "string guards transfer deeply nested tests to the iterative evaluator" {
  let depth = 1200
  let text = "$[?" +
    nested_filter_body(
      depth, "@.kind=='event' && @.next[?", "@.kind=='event' && observe(@.id)", "]",
    ) +
    "]"
  let rows : Array[Json] = [
    Json::object({ "kind": Json::string("skip"), "id": Json::number(1) }),
    Json::object({ "kind": Json::string("event"), "id": Json::number(2) }),
  ]
  let mut doc = Json::array(rows)
  for _ in 0..<depth {
    doc = Json::array([
      Json::object({ "kind": Json::string("event"), "next": doc }),
    ])
  }
  let reg = @jsonpath.FuncRegistry::default()
  let calls : Array[Json] = []
  reg.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(value)) {
        calls.push(value)
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  let compiled = @jsonpath.parse(text, registry=reg)
  assert_eq(compiled.eval_paths(doc, registry=reg), ["$[0]"])
  assert_eq(calls, [Json::number(2)])
}
