///|
// Compact typed AST for one-shot value queries on object fields. Only the
// default registry is eligible. Explicit registries, including modified
// versions of the standard functions, always use the public Query AST.
priv struct FieldFilter {
  input : SingularQuery
  tests : Array[FieldTest]
  output : SingularQuery
}

///|
priv enum FieldTest {
  Present(Selector)
  Compare(Selector, CmpOp, Json)
  Pattern(Selector, String, Bool)
}

///|
// A dot shorthand never permits whitespace between the dot and the name.
// The lexer already handles Unicode scalars, quoting, numeric bounds and
// lexical error priority. No character-level parsing happens here.
fn Parser::field_chain(p : Parser) -> SingularQuery? {
  let segments : Array[SingularSegment] = []
  while p.peek().kind is TokenKind::Dot {
    ignore(p.next())
    let token = p.next()
    guard !token.after_blank && token.kind is TokenKind::Ident(name) else {
      return None
    }
    segments.push(Name(name))
  }
  Some({ relative: true, segments, })
}

///|
fn Parser::current_field(p : Parser) -> Selector? {
  guard p.next().kind is TokenKind::At && p.next().kind is TokenKind::Dot else {
    return None
  }
  let token = p.next()
  guard !token.after_blank && token.kind is TokenKind::Ident(name) else {
    return None
  }
  Some(Name(name))
}

///|
fn Parser::field_test(p : Parser) -> FieldTest? {
  if p.peek().kind is TokenKind::Ident(fn_name) {
    let full = match fn_name {
      "match" => true
      "search" => false
      _ => return None
    }
    ignore(p.next())
    // The two standard logical functions require exactly two ValueType
    // arguments. A one-field singular query and a string supply those types.
    let open = p.next()
    guard !open.after_blank &&
      open.kind is TokenKind::LParen &&
      p.current_field() is Some(sel) &&
      p.next().kind is TokenKind::Comma &&
      p.next().kind is TokenKind::StringLit(pattern) &&
      p.next().kind is TokenKind::RParen else {
      return None
    }
    return Some(Pattern(sel, pattern, full))
  }
  guard p.current_field() is Some(sel) else { return None }
  if is_cmp_op(p.peek().kind) is Some(op) {
    ignore(p.next())
    guard p.next().kind.as_literal() is Some(literal) else { return None }
    return Some(Compare(sel, op, literal))
  }
  Some(Present(sel))
}

///|
// Failure only means "use the general parser". Require the complete input
// including EOF before touching the document or compiling a pattern.
fn Parser::field_filter(p : Parser) -> FieldFilter? {
  // Never speculate on long syntax, including chains that fail near EOF.
  if p.tokens.length() >= 64 ||
    !p.tokens.any(fn(t) { t.kind is TokenKind::Question }) {
    return None
  }
  let root = p.next()
  guard !root.after_blank &&
    root.kind is TokenKind::Dollar &&
    p.field_chain() is Some(input) &&
    p.next().kind is TokenKind::LBracket &&
    p.next().kind is TokenKind::Question else {
    return None
  }
  let tests : Array[FieldTest] = []
  while true {
    guard p.field_test() is Some(test_) else { return None }
    tests.push(test_)
    match p.next().kind {
      TokenKind::AndAnd => continue
      TokenKind::RBracket => break
      _ => return None
    }
  }
  guard p.field_chain() is Some(output) &&
    !p.peek().after_blank &&
    p.peek().kind is TokenKind::Eof else {
    return None
  }
  Some({ input, tests, output, })
}

///|
fn FieldFilter::collect(
  self : FieldFilter,
  row : Json,
  cache : RegexCache,
  out : Array[Json],
) -> Unit {
  for predicate in self.tests {
    match predicate {
      Present(sel) => if select_single_value(sel, row) is None { return }
      Compare(sel, op, rhs) =>
        if !eval_cmp(select_single_value(sel, row), op, Some(rhs)) {
          return
        }
      Pattern(sel, pattern, full) => {
        guard select_single_value(sel, row) is Some(Json::String(text)) else {
          return
        }
        if !cache.test_pattern(text, pattern, full) {
          return
        }
      }
    }
  }
  if eval_singular(self.output, row, row) is Some(value) {
    out.push(value)
  }
}

///|
fn FieldFilter::values(self : FieldFilter, root : Json) -> Array[Json] {
  let out : Array[Json] = []
  let cache = RegexCache::new()
  if eval_singular(self.input, root, root) is Some(source) &&
    value_children(source) is Some(children) {
    while children.next() is Some(row) {
      self.collect(row, cache, out)
    }
  }
  out
}
