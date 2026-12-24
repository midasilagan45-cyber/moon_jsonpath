///|
fn logic_leaf() -> LogicalExpr {
  LogicalExpr::Cmp(
    Comparable::Literal(Json::null()),
    CmpOp::Eq,
    Comparable::Literal(Json::null()),
  )
}

///|
test "evaluator directly consumes a deeply negated logical AST independent of parser" {
  let mut expr = logic_leaf()
  for _ in 0..<4000 {
    expr = LogicalExpr::Not(expr)
  }
  let root = Json::null()
  let registry = FuncRegistry::default()
  assert_true(eval_logical(expr, root, root, registry))
  expr = LogicalExpr::Not(expr)
  assert_false(eval_logical(expr, root, root, registry))
}

///|
test "evaluator directly consumes deeply nested boolean branch ASTs" {
  let yes = logic_leaf()
  let no = LogicalExpr::Not(yes)
  let mut all = yes
  let mut any = no
  for _ in 0..<4000 {
    all = LogicalExpr::And([all, yes])
    any = LogicalExpr::Or([any, no])
  }
  let root = Json::null()
  let registry = FuncRegistry::default()
  assert_true(eval_logical(all, root, root, registry))
  assert_false(eval_logical(any, root, root, registry))
}

///|
fn query_logic(name : String) -> LogicalExpr {
  LogicalExpr::Test(
    TestExpr::FilterQuery({
      relative: true,
      segments: [Segment::Child([Selector::Name(name)])],
    }),
  )
}

///|
test "public AST preserves nested groups instead of flattening or changing precedence" {
  let a = query_logic("a")
  let b = query_logic("b")
  let c = query_logic("c")
  let d = query_logic("d")
  let expected = LogicalExpr::Or([
    LogicalExpr::And([
      LogicalExpr::Or([a, b]),
      LogicalExpr::Not(LogicalExpr::And([c, d])),
    ]),
    LogicalExpr::And([b, LogicalExpr::And([c, d])]),
  ])
  let q = parse("$[?(@.a || @.b) && !(@.c && @.d) || @.b && (@.c && @.d)]")
  assert_eq(q.segments, [Segment::Child([Selector::Filter(expected)])])
}
