///|
test "stock count cardinality for root, missing, null, scalar, array and object" {
  let doc = @json.parse(
    "[{\"a\":[1,2,3]}, {\"a\":null}, {}, {\"a\":7}, {\"a\":[]}, {\"a\":{\"x\":1,\"y\":2}}, {\"a\":[null]}]",
  )
  assert_eq(@jsonpath.query_paths("$[?count(@.a[*])==0]", doc), [
    "$[1]", "$[2]", "$[3]", "$[4]",
  ])
  assert_eq(@jsonpath.query_paths("$[?count(@.a[*])>=2]", doc), ["$[0]", "$[5]"])
  assert_eq(@jsonpath.query_paths("$[?count(@.a)==1]", doc), [
    "$[0]", "$[1]", "$[3]", "$[4]", "$[5]", "$[6]",
  ])
  assert_eq(@jsonpath.query_paths("$[?count(@.a[-1])==1]", doc), [
    "$[0]", "$[6]",
  ])
  assert_eq(@jsonpath.query_paths("$[?count($[*])==7 && count(@)==1]", doc), [
    "$[0]", "$[1]", "$[2]", "$[3]", "$[4]", "$[5]", "$[6]",
  ])
  assert_eq(@jsonpath.query_paths("$[?count(@.a[0,0])==2]", doc), [
    "$[0]", "$[6]",
  ])
  assert_eq(@jsonpath.query_paths("$[?count(@.a[::0])==0]", doc), [
    "$[0]", "$[1]", "$[2]", "$[3]", "$[4]", "$[5]", "$[6]",
  ])
}

///|
test "stock count applied to copied alias, but custom same name gets actual node locations" {
  let doc = @json.parse("[{\"a\":[7,8]},{\"a\":[9]}]")
  let registry = @jsonpath.FuncRegistry::default()
  let stock = registry.get("count").unwrap()
  registry.funcs["alias_count"] = stock
  assert_eq(
    @jsonpath.query_paths("$[?alias_count(@.a[*])==2]", doc, registry~),
    ["$[0]"],
  )
  let q = @jsonpath.parse("$[?count(@.a[*])==9]", registry~)
  let mut calls = 0
  let seen : Array[String] = []
  registry.register(
    "count",
    [@jsonpath.FuncType::NodesType],
    @jsonpath.FuncType::ValueType,
    fn(args) {
      calls += 1
      if args[0] is @jsonpath.FuncValue::Nodes(nodes) {
        for n in nodes {
          seen.push(n.path.to_string())
        }
      }
      @jsonpath.FuncValue::Value(Some(Json::number(9)))
    },
  )
  assert_eq(q.eval_paths(doc, registry~), ["$[0]", "$[1]"])
  assert_eq(calls, 2)
  assert_eq(seen, ["$['a'][0]", "$['a'][1]", "$['a'][0]"])
  assert_eq(
    @jsonpath.query_paths("$[?alias_count(@.a[*])==2]", doc, registry~),
    ["$[0]"],
  )
  registry.funcs["count"] = stock
  assert_eq(q.eval_paths(doc, registry~), [])
  let changed = @jsonpath.parse("$[?count(@.a[*])==2]", registry~)
  stock.param_types[0] = @jsonpath.FuncType::LogicalType
  assert_eq(changed.eval_paths(doc, registry~), [])
}

///|
test "stock count never removes argument filter callbacks or their ordering" {
  let doc = @json.parse("[{\"a\":[1,2,3]},{\"a\":[4,5]}]")
  let registry = @jsonpath.FuncRegistry::default()
  let seen : Array[Json] = []
  registry.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(v)) {
        seen.push(v)
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  assert_eq(
    @jsonpath.query_paths("$[?count(@.a[?observe(@)])>=2]", doc, registry~),
    ["$[0]", "$[1]"],
  )
  assert_eq(seen, [
    Json::number(1),
    Json::number(2),
    Json::number(3),
    Json::number(4),
    Json::number(5),
  ])
}

///|
test "stock marker retains callback-driven runtime replacement and short circuit" {
  let doc = @json.parse("[{\"a\":[1,2]},{\"a\":[3,4]}]")
  let reg = @jsonpath.FuncRegistry::default()
  let trace : Array[String] = []
  let mut calls = 0
  reg.register(
    "gate",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(_) {
      calls += 1
      trace.push("gate" + calls.to_string())
      if calls == 2 {
        reg.register(
          "count",
          [@jsonpath.FuncType::NodesType],
          @jsonpath.FuncType::ValueType,
          fn(args) {
            trace.push("override")
            if args[0] is @jsonpath.FuncValue::Nodes(nodes) {
              if nodes.length() != 2 {
                abort("wrong Nodes argument")
              }
            }
            @jsonpath.FuncValue::Value(Some(Json::number(99)))
          },
        )
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  assert_eq(
    @jsonpath.query_paths("$[?gate(@) && count(@.a[*])==2]", doc, registry=reg),
    ["$[0]"],
  )
  assert_eq(trace, ["gate1", "gate2", "override"])
}

///|
test "deep scheduler count parity and pure chain length" {
  let doc = @json.parse("[{\"a\":[1,2]},{}]")
  let reg = @jsonpath.FuncRegistry::default()
  reg.register(
    "id_logic",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  let deep = "$[?" +
    "id_logic(".repeat(80) +
    "count(@.a[*])==2" +
    ")".repeat(80) +
    "]"
  assert_eq(@jsonpath.query_paths(deep, doc, registry=reg), ["$[0]"])
  let mut tree = Json::null()
  for _ in 0..<64 {
    tree = Json::object({ "a": tree })
  }
  let q = "$[?count(@" + ".a".repeat(64) + ")==1]"
  assert_eq(@jsonpath.query_values(q, Json::array([tree, Json::null()])), [tree])
}

///|
test "numeric stock count comparisons match actual unmarked Nodes callback both operand orders" {
  let doc = @json.parse(
    "[{\"a\":[1,2,3]},{\"a\":[null]},{\"a\":null},{},{\"a\":[]},{\"a\":{\"x\":1,\"y\":2}}]",
  )
  let reg = @jsonpath.FuncRegistry::default()
  let stock = reg.get("count").unwrap()
  reg.register(
    "ordinary_count",
    stock.param_types,
    stock.return_type,
    stock.invoke,
  )
  for op in ["==", "!=", "<", "<=", ">", ">="] {
    for
      literal in [
        "0", "-0", "-1", "1", "2.5", "3", "9007199254740991", "null", "'2'",
      ] {
      let left = "$[?count(@.a[*])" + op + literal + "]"
      let right = "$[?" + literal + op + "count(@.a[*])]"
      let oldleft = "$[?ordinary_count(@.a[*])" + op + literal + "]"
      let oldright = "$[?" + literal + op + "ordinary_count(@.a[*])]"
      assert_eq(
        @jsonpath.query_paths(left, doc, registry=reg),
        @jsonpath.query_paths(oldleft, doc, registry=reg),
        msg=left,
      )
      assert_eq(
        @jsonpath.query_paths(right, doc, registry=reg),
        @jsonpath.query_paths(oldright, doc, registry=reg),
        msg=right,
      )
    }
  }
}

///|
test "dead count prefix does not evaluate later callbacks, including scheduler" {
  let doc = @json.parse("[{}, {\"a\":[1,2]}, {\"a\":null}]")
  let reg = @jsonpath.FuncRegistry::default()
  let stock = reg.get("count").unwrap()
  reg.register(
    "ordinary_count",
    stock.param_types,
    stock.return_type,
    stock.invoke,
  )
  let trace : Array[Json] = []
  reg.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(value)) {
        trace.push(value)
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  reg.register(
    "id_logic",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  for func in ["count", "ordinary_count"] {
    for depth in [0, 80] {
      for expr in ["@.a[?observe(@)]", "@.missing..[?observe(@)]"] {
        trace.clear()
        let q = "$[?" +
          "id_logic(".repeat(depth) +
          func +
          "(" +
          expr +
          ")==0" +
          ")".repeat(depth) +
          "]"
        let expected = if expr.has_prefix("@.a") {
          ["$[0]", "$[2]"]
        } else {
          ["$[0]", "$[1]", "$[2]"]
        }
        let expected_trace = if expr.has_prefix("@.a") {
          [Json::number(1), Json::number(2)]
        } else {
          []
        }
        assert_eq(@jsonpath.query_paths(q, doc, registry=reg), expected, msg=q)
        assert_eq(trace, expected_trace, msg=q)
      }
    }
  }
}
