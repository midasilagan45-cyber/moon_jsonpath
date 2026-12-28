///|
// A callback may truncate a public And/Or while its first leaf runs.
// There are no more siblings to evaluate. Retain that leaf's boolean,
// including any pending NOT, instead of indexing the old array length.
fn truncated_group(
  conjunction : Bool,
  invert : Bool,
  nested : Bool,
  remaining : Int32,
) -> Bool {
  let reg = FuncRegistry::default()
  let branches : Array[LogicalExpr] = [
    LogicalExpr::Test(TestExpr::FunctionCall("trim", [])),
    if conjunction {
      LogicalExpr::Not(logic_leaf())
    } else {
      logic_leaf()
    },
  ]
  let group = if conjunction {
    LogicalExpr::And(branches)
  } else {
    LogicalExpr::Or(branches)
  }
  let expr = if invert { LogicalExpr::Not(group) } else { group }
  reg.register("trim", [], FuncType::LogicalType, fn(_) {
    branches.truncate(remaining)
    FuncValue::Logical(conjunction)
  })
  let root = Json::array([Json::null()])
  if nested {
    let fq : FilterQuery = {
      relative: true,
      segments: [Segment::Child([Selector::Filter(expr)])],
    }
    !evaluate_nested_filter_query(fq, root, root, reg).is_empty()
  } else {
    eval_logical(expr, root, Json::null(), reg)
  }
}

///|
test "pending logical groups tolerate a callback removing remaining branches" {
  for remaining in [1, 0] {
    for conjunction in [true, false] {
      for invert in [false, true] {
        assert_eq(
          truncated_group(conjunction, invert, false, remaining),
          conjunction != invert,
        )
      }
    }
  }
}

///|
test "nested filter jobs tolerate callback truncation past the current index" {
  for remaining in [0, 1] {
    for conjunction in [true, false] {
      for invert in [false, true] {
        assert_eq(
          truncated_group(conjunction, invert, true, remaining),
          conjunction != invert,
        )
      }
    }
  }
}

///|
test "accepted array slot removed by a callback does not yield a node or value" {
  for mode in 0..<6 {
    let items = [Json::number(42)]
    let doc = Json::array(items)
    let reg = FuncRegistry::default()
    reg.register("trim", [], FuncType::LogicalType, fn(_) {
      items.clear()
      FuncValue::Logical(true)
    })
    let q = parse("$[?trim()]", registry=reg)
    match mode {
      0 => assert_eq(q.eval_values(doc, registry=reg), [])
      1 => assert_eq(q.eval(doc, registry=reg), [])
      2 => assert_eq(q.eval_first(doc, registry=reg), None)
      3 => assert_false(q.eval_exists(doc, registry=reg))
      4 => assert_eq(q.eval_paths(doc, registry=reg), [])
      _ => {
        let fq : FilterQuery = { relative: true, segments: q.segments, }
        assert_eq(evaluate_nested_filter_query(fq, doc, doc, reg), [])
      }
    }
    assert_true(items.is_empty())
  }
}

///|
// The current filter still runs to completion. A removed suffix no longer
// contributes any stages, including when it contained the old last filter.
fn truncated_segments(
  mode : Int32,
  keep : Int32,
  another_filter : Bool,
) -> Unit raise Error {
  let reg = FuncRegistry::default()
  let live : Array[Segment] = []
  let seen : Array[Json] = []
  reg.register("trim", [FuncType::ValueType], FuncType::LogicalType, fn(args) {
    if args[0] is FuncValue::Value(Some(v)) {
      seen.push(v)
    }
    live.truncate(keep)
    FuncValue::Logical(true)
  })
  let selector = if another_filter {
    "$[?trim(@)].x[?trim(@)]"
  } else {
    "$[?trim(@)].x"
  }
  live.append(parse(selector, registry=reg).segments)
  let q : Query = { segments: live, }
  let projected = [
    Json::array([Json::number(7)]),
    Json::array([Json::number(9)]),
  ]
  let items = projected.map(fn(x) { Json::object({ "x": x }) })
  let doc = Json::array(items)
  let values = if keep == 2 { projected } else { items }
  let paths = if keep == 2 {
    ["$[0]['x']", "$[1]['x']"]
  } else {
    ["$[0]", "$[1]"]
  }
  match mode {
    0 => assert_eq(q.eval_values(doc, registry=reg), values)
    1 => assert_eq(q.eval_first(doc, registry=reg), Some(values[0]))
    2 => assert_true(q.eval_exists(doc, registry=reg))
    3 => assert_eq(q.eval_paths(doc, registry=reg), paths)
    4 => assert_eq(q.eval(doc, registry=reg).map(fn(n) { n.value }), values)
    _ => {
      let fq : FilterQuery = { relative: true, segments: live, }
      assert_eq(
        evaluate_nested_filter_query(fq, doc, doc, reg).map(fn(n) { n.value }),
        values,
      )
    }
  }
  assert_eq(seen, items)
}

///|
test "value stages stop when a callback truncates the live query" {
  for keep in [0, 1, 2] {
    for later in [false, true] {
      truncated_segments(0, keep, later)
    }
  }
}

///|
test "first and exists do not slice past a removed suffix" {
  for keep in [0, 1, 2] {
    for later in [false, true] {
      for mode in 1..<5 {
        truncated_segments(mode, keep, later)
      }
    }
  }
}

///|
test "nested segment jobs retain exactly the surviving stages" {
  for keep in [0, 1, 2] {
    for later in [false, true] {
      truncated_segments(5, keep, later)
    }
  }
}

///|
test "later truncation preserves earlier hits and resumes the next selector" {
  for scheduled in [true, false] {
    let reg = FuncRegistry::default()
    let items = [Json::number(1), Json::number(2), Json::number(3)]
    let doc = Json::array(items)
    let seen : Array[Json] = []
    reg.register("trim", [FuncType::ValueType], FuncType::LogicalType, fn(
      args,
    ) {
      if args[0] is FuncValue::Value(Some(v)) {
        seen.push(v)
      }
      if seen.length() == 2 {
        items.truncate(1)
      }
      FuncValue::Logical(true)
    })
    let q = parse("$[?trim(@),0]", registry=reg)
    let nodes = if scheduled {
      let fq : FilterQuery = { relative: true, segments: q.segments, }
      evaluate_nested_filter_query(fq, doc, doc, reg)
    } else {
      q.eval(doc, registry=reg)
    }
    assert_eq(seen, [Json::number(1), Json::number(2)])
    assert_eq(nodes.map(fn(n) { n.path.to_string() }), ["$[0]", "$[0]"])
    assert_eq(nodes.map(fn(n) { n.value }), [Json::number(1), Json::number(1)])
  }
}
