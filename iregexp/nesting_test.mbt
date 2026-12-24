///|
fn grouped_pattern(depth : Int32, center : String, suffix : String) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_char('(')
  }
  b.write_string(center)
  for _ in 0..<depth {
    b.write_string(suffix)
  }
  b.to_string()
}

///|
test "4000 plain groups with Unicode are a valid expression" {
  let pattern = grouped_pattern(4000, "🙂", ")")
  // Parentheses alone introduce no AST wrapper, exactly as before.
  assert_eq(@iregexp.parse(pattern), @iregexp.Expr::Literal('🙂'))
  let regex = @iregexp.compile(pattern)
  assert_true(regex.full_match("🙂"))
  assert_false(regex.full_match("x🙂"))
  assert_true(regex.search("a🙂b"))
}

///|
test "nested exact-one repetitions preserve public AST and compile stack safely" {
  let depth = 4000
  let pattern = grouped_pattern(depth, "a", "){1}")
  let mut expr = @iregexp.parse(pattern)
  // Verify all public AST wrappers directly; avoid recursive derived Eq on
  // the pathological representation itself.
  for _ in 0..<depth {
    match expr {
      @iregexp.Expr::Repeat(inner, 1, Some(1)) => expr = inner
      _ => fail("missing exact-one AST layer")
    }
  }
  assert_eq(expr, @iregexp.Expr::Literal('a'))
  let regex = @iregexp.compile(pattern)
  assert_true(regex.full_match("a"))
  assert_false(regex.full_match(""))
  assert_false(regex.full_match("aa"))
}

///|
test "nested concatenation frames preserve order and matching" {
  let depth = 4000
  let pattern = grouped_pattern(depth, "a", "b)")
  let b = StringBuilder()
  b.write_char('a')
  for _ in 0..<depth {
    b.write_char('b')
  }
  let input = b.to_string()
  let regex = @iregexp.compile(pattern)
  assert_true(regex.full_match(input))
  assert_false(regex.full_match(input + "b"))
  assert_true(regex.search("x" + input + "z"))
}

///|
test "deep alternation and optional nesting compile to the established language" {
  let alt = @iregexp.compile(grouped_pattern(4000, "a", "|b)"))
  assert_true(alt.full_match("a"))
  assert_true(alt.full_match("b"))
  assert_false(alt.full_match("ab"))
  assert_false(alt.full_match(""))
  let opt = @iregexp.compile(grouped_pattern(4000, "a", ")?"))
  assert_true(opt.full_match(""))
  assert_true(opt.full_match("a"))
  assert_false(opt.full_match("aa"))
  assert_false(opt.full_match("b"))
}

///|
fn nesting_error(pattern : String) -> @iregexp.RegexError? {
  try {
    ignore(@iregexp.parse(pattern))
    None
  } catch {
    e => Some(e)
  }
}

///|
test "deep malformed groups give innermost original Unicode scalar offset" {
  let depth = 4000
  let valid = grouped_pattern(depth, "🙂", ")")
  assert_eq(
    nesting_error(valid + ")"),
    Some(@iregexp.RegexError::UnexpectedChar(2 * depth + 1, ')')),
  )
  assert_eq(
    nesting_error("🙂(" + grouped_pattern(depth - 1, "a", ")")),
    Some(@iregexp.RegexError::UnclosedGroup(1)),
  )
  assert_eq(
    nesting_error(grouped_pattern(depth, "a", ")") + "**"),
    Some(@iregexp.RegexError::UnexpectedChar(2 * depth + 2, '*')),
  )
}

///|
test "public AST keeps nested sequence and alternation grouping shape" {
  let a = @iregexp.Expr::Literal('a')
  let b = @iregexp.Expr::Literal('b')
  let c = @iregexp.Expr::Literal('c')
  assert_eq(@iregexp.parse("((a))"), a)
  assert_eq(
    @iregexp.parse("(ab)c"),
    @iregexp.Expr::Seq([@iregexp.Expr::Seq([a, b]), c]),
  )
  assert_eq(
    @iregexp.parse("((a|)b){2,3}"),
    @iregexp.Expr::Repeat(
      @iregexp.Expr::Seq([@iregexp.Expr::Alt([a, @iregexp.Expr::Empty]), b]),
      2,
      Some(3),
    ),
  )
  assert_eq(
    @iregexp.parse("()|(|)"),
    @iregexp.Expr::Alt([
      @iregexp.Expr::Empty,
      @iregexp.Expr::Alt([@iregexp.Expr::Empty, @iregexp.Expr::Empty]),
    ]),
  )
  assert_eq(
    @iregexp.parse("\\(\\)"),
    @iregexp.Expr::Seq([
      @iregexp.Expr::Literal('('),
      @iregexp.Expr::Literal(')'),
    ]),
  )
}

///|
test "ordinary malformed patterns keep exact existing error variants and positions" {
  assert_eq(
    nesting_error(")"),
    Some(@iregexp.RegexError::UnexpectedChar(0, ')')),
  )
  assert_eq(
    nesting_error("(a))"),
    Some(@iregexp.RegexError::UnexpectedChar(3, ')')),
  )
  assert_eq(nesting_error("((a"), Some(@iregexp.RegexError::UnclosedGroup(1)))
  assert_eq(
    nesting_error("🙂(a"),
    Some(@iregexp.RegexError::UnclosedGroup(1)),
  )
  assert_eq(
    nesting_error("a**"),
    Some(@iregexp.RegexError::UnexpectedChar(2, '*')),
  )
  assert_eq(
    nesting_error("(a){2,1}"),
    Some(
      @iregexp.RegexError::InvalidQuantifier(
        3, "max quantifier is smaller than min",
      ),
    ),
  )
  assert_eq(nesting_error("([a"), Some(@iregexp.RegexError::UnclosedClass(1)))
  assert_eq(
    nesting_error("(\\q)"),
    Some(@iregexp.RegexError::InvalidEscape(1, "\\q")),
  )
}
