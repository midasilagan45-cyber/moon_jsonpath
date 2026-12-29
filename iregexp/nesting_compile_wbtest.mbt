///|
test "compiler can consume an already built deep AST without parser recursion" {
  // Build the tree programmatically: a parser failure cannot hide a compiler
  // failure. The expected state count is the old Thompson allocation policy.
  let depth = 4000
  let mut expr = Expr::Literal('a')
  for _ in 0..<depth {
    expr = Expr::Seq([expr, Expr::Literal('b')])
  }
  check_state_budget(expr)
  let builder = Builder::new()
  let (start, _) = builder.compile_expr(expr)
  assert_eq(builder.states.length(), 2 * (depth + 1))
  let compiled : Automaton = { states: builder.states, start, }
  let input = StringBuilder()
  input.write_char('a')
  for _ in 0..<depth {
    input.write_char('b')
  }
  assert_true(compiled.full_match(input.to_string()))
}

///|
test "deep already built exact repetition uses the same two NFA states" {
  let mut expr = Expr::Literal('a')
  for _ in 0..<4000 {
    expr = Expr::Repeat(expr, 1, Some(1))
  }
  check_state_budget(expr)
  let builder = Builder::new()
  let (start, _) = builder.compile_expr(expr)
  assert_eq(builder.states.length(), 2)
  let re : Automaton = { states: builder.states, start, }
  assert_true(re.full_match("a"))
  assert_false(re.full_match("aa"))
}
