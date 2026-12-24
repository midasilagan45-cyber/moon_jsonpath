///|
test "nested filter-query evaluator stack failure independent of parser" {
  let depth = 2000
  let mut expr = LogicalExpr::Test(
    TestExpr::FilterQuery({
      relative: true,
      segments: [Segment::Child([Selector::Name("ok")])],
    }),
  )
  let mut value = Json::object({ "ok": Json::null() })
  for _ in 0..<depth {
    expr = LogicalExpr::Test(
      TestExpr::FilterQuery({
        relative: true,
        segments: [Segment::Child([Selector::Filter(expr)])],
      }),
    )
    value = Json::array([value])
  }
  assert_true(eval_logical(expr, value, value, FuncRegistry::default()))
}
