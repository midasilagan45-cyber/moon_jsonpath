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
