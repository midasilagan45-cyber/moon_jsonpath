///|
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int32
  mut registry : FuncRegistry?
  mut filter_cache : Map[Int32, Result[(LogicalExpr, Int32), JsonPathError]]?
  mut call_cache : Map[
    Int32,
    Result[((String, Array[FunctionArg], FuncType), Int32), JsonPathError],
  ]?
}

///|
fn Parser::new(tokens : Array[Token], registry : FuncRegistry?) -> Parser {
  { tokens, pos: 0, registry, filter_cache: None, call_cache: None, }
}

///|
// The default registry is needed only for a function signature lookup.
// Preserve caller-provided mutable registries; no state is shared across parses.
fn Parser::function_spec(self : Parser, name : String) -> FuncSpec? {
  let registry = match self.registry {
    Some(registry) => registry
    None => {
      let registry = FuncRegistry::default()
      self.registry = Some(registry)
      registry
    }
  }
  registry.get(name)
}

///|
fn Parser::peek(self : Parser) -> Token {
  self.tokens[self.pos]
}

///|
fn Parser::peek_at(self : Parser, offset : Int32) -> Token {
  let idx = self.pos + offset
  if idx < self.tokens.length() {
    self.tokens[idx]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::next(self : Parser) -> Token {
  let t = self.tokens[self.pos]
  if self.pos + 1 < self.tokens.length() {
    self.pos += 1
  }
  t
}

///|
/// Some ABNF boundaries have no S production. Preserve those instead of
/// treating all inter-token whitespace as interchangeable.
fn Parser::require_adjacent(self : Parser) -> Unit raise JsonPathError {
  if self.peek().after_blank {
    raise JsonPathError::ParseError(self.peek().pos, "unexpected whitespace")
  }
}

///|
/// Only called once the grammar requires a singular query. A general filter
/// query used as an existence test may have spaces inside its brackets.
fn Parser::singular_spacing_violation(
  self : Parser,
  first : Int32,
  end : Int32,
) -> Int32? {
  for i = first + 1; i < end; i = i + 1 {
    if self.tokens[i].after_blank &&
      (
        self.tokens[i - 1].kind == TokenKind::LBracket ||
        self.tokens[i].kind == TokenKind::RBracket
      ) {
      return Some(self.tokens[i].pos)
    }
  }
  None
}

///|
fn Parser::check_singular_spacing(
  self : Parser,
  first : Int32,
  end : Int32,
) -> Unit raise JsonPathError {
  if self.singular_spacing_violation(first, end) is Some(pos) {
    raise JsonPathError::ParseError(
      pos, "unexpected whitespace in singular selector",
    )
  }
}

///|
fn Parser::expect(
  self : Parser,
  expected : TokenKind,
  label : String,
) -> Unit raise JsonPathError {
  let t = self.peek()
  if t.kind == expected {
    let _ = self.next()
  } else {
    raise JsonPathError::ParseError(t.pos, "expected \{label}")
  }
}

///|
fn Parser::cached_filter(
  self : Parser,
  index : Int32,
) -> LogicalExpr raise JsonPathError {
  if self.filter_cache is Some(cache) {
    match cache.get(index) {
      Some(Ok((expr, after))) => {
        self.pos = after
        return expr
      }
      Some(Err(err)) => raise err
      None => ()
    }
  }
  self.parse_logical_or()
}

///|
// Deeply nested selectors and function calls form a forward dependency
// graph. Prepare their subexpressions right-to-left instead of recursing.
// Cache errors too, but replay them only when ordinary left-to-right
// parsing actually reaches the selector/call; preserve error priority.
fn Parser::prepare_nested_syntax(self : Parser) -> Unit {
  if self.tokens.length() < 64 {
    return
  }
  let mut bracket_depth = 0
  let mut paren_depth = 0
  let mut deep = false
  for i in 0..<self.tokens.length() {
    match self.tokens[i].kind {
      TokenKind::LBracket => bracket_depth += 1
      TokenKind::RBracket => bracket_depth -= 1
      TokenKind::LParen => paren_depth += 1
      TokenKind::RParen => paren_depth -= 1
      TokenKind::Question if bracket_depth >= 64 => {
        deep = true
        break
      }
      TokenKind::Ident(_) if paren_depth >= 64 &&
        i + 1 < self.tokens.length() &&
        self.tokens[i + 1].kind == TokenKind::LParen => {
        deep = true
        break
      }
      _ => ()
    }
  }
  if !deep {
    return
  }
  let filters : Map[Int32, Result[(LogicalExpr, Int32), JsonPathError]] = Map([])
  let calls : Map[
    Int32,
    Result[((String, Array[FunctionArg], FuncType), Int32), JsonPathError],
  ] = Map([])
  self.filter_cache = Some(filters)
  self.call_cache = Some(calls)
  let initial = self.pos
  for i = self.tokens.length() - 1; i >= initial; i = i - 1 {
    match self.tokens[i].kind {
      TokenKind::Question => {
        self.pos = i + 1
        let parsed = try {
          let expr = self.parse_logical_or()
          Ok((expr, self.pos))
        } catch {
          err => Err(err)
        }
        filters[i] = parsed
      }
      TokenKind::Ident(_) if i + 1 < self.tokens.length() &&
        self.tokens[i + 1].kind == TokenKind::LParen => {
        self.pos = i
        let parsed = try {
          let call = self.parse_function_call_uncached()
          Ok((call, self.pos))
        } catch {
          err => Err(err)
        }
        calls[i] = parsed
      }
      _ => ()
    }
  }
  self.pos = initial
}

///|
/// Parse an RFC 9535 JSONPath query string into a statically validated `Query` AST.
pub fn parse(
  input : String,
  registry? : FuncRegistry,
) -> Query raise JsonPathError {
  Parser::new(tokenize(input), registry).parse_query()
}

///|
fn Parser::parse_query(p : Parser) -> Query raise JsonPathError {
  p.require_adjacent()
  p.expect(TokenKind::Dollar, "'$'")
  p.prepare_nested_syntax()
  let segments = p.parse_segments()
  let last = p.peek()
  p.require_adjacent()
  if last.kind != TokenKind::Eof {
    raise JsonPathError::ParseError(last.pos, "unexpected trailing token")
  }
  { segments, }
}

///|
fn Parser::parse_segments(self : Parser) -> Array[Segment] raise JsonPathError {
  let segments : Array[Segment] = []
  while true {
    match self.peek().kind {
      TokenKind::Dot => {
        let _ = self.next()
        self.require_adjacent()
        let sel = self.parse_dot_selector()
        segments.push(Segment::Child([sel]))
      }
      TokenKind::LBracket => {
        let sels = self.parse_bracketed_selection()
        segments.push(Segment::Child(sels))
      }
      TokenKind::DotDot => {
        let _ = self.next()
        self.require_adjacent()
        let sels = match self.peek().kind {
          TokenKind::LBracket => self.parse_bracketed_selection()
          _ => [self.parse_dot_selector()]
        }
        segments.push(Segment::Descendant(sels))
      }
      _ => break
    }
  }
  segments
}

///|
fn Parser::parse_dot_selector(self : Parser) -> Selector raise JsonPathError {
  let t = self.next()
  match t.kind {
    TokenKind::Star => Selector::Wildcard
    TokenKind::Ident(name) => Selector::Name(name)
    _ =>
      raise JsonPathError::ParseError(
        t.pos,
        "expected member name or '*' after '.'",
      )
  }
}

///|
fn Parser::parse_bracketed_selection(
  self : Parser,
) -> Array[Selector] raise JsonPathError {
  self.expect(TokenKind::LBracket, "'['")
  let sels : Array[Selector] = [self.parse_selector()]
  while self.peek().kind == TokenKind::Comma {
    let _ = self.next()
    sels.push(self.parse_selector())
  }
  self.expect(TokenKind::RBracket, "']'")
  sels
}

///|
fn Parser::parse_selector(self : Parser) -> Selector raise JsonPathError {
  let t = self.peek()
  match t.kind {
    TokenKind::StringLit(s) => {
      let _ = self.next()
      Selector::Name(s)
    }
    TokenKind::Star => {
      let _ = self.next()
      Selector::Wildcard
    }
    TokenKind::Question => {
      let index = self.pos
      ignore(self.next())
      Selector::Filter(self.cached_filter(index))
    }
    TokenKind::Colon => self.parse_slice(None)
    TokenKind::IntLit(n) => {
      let _ = self.next()
      if self.peek().kind == TokenKind::Colon {
        self.parse_slice(Some(n))
      } else {
        Selector::Index(n)
      }
    }
    _ =>
      raise JsonPathError::ParseError(
        t.pos,
        "expected selector (string, integer, slice, '*', or '?')",
      )
  }
}

///|
fn Parser::parse_slice(
  self : Parser,
  start : Int64?,
) -> Selector raise JsonPathError {
  self.expect(TokenKind::Colon, "':'")
  let end_val : Int64? = match self.peek().kind {
    TokenKind::IntLit(n) => {
      let _ = self.next()
      Some(n)
    }
    _ => None
  }
  let step_val : Int64? = if self.peek().kind == TokenKind::Colon {
    let _ = self.next()
    match self.peek().kind {
      TokenKind::IntLit(n) => {
        let _ = self.next()
        Some(n)
      }
      _ => None
    }
  } else {
    None
  }
  Selector::Slice(start, end_val, step_val)
}

///|
priv struct LogicalParseFrame {
  negated : Bool
  mut single : LogicalExpr?
  mut conjunction : Array[LogicalExpr]?
  mut alternatives : Array[LogicalExpr]?
}

///|
fn LogicalParseFrame::new(negated : Bool) -> LogicalParseFrame {
  { negated, single: None, conjunction: None, alternatives: None, }
}

///|
fn LogicalParseFrame::push(
  self : LogicalParseFrame,
  expr : LogicalExpr,
) -> Unit {
  match self.conjunction {
    Some(items) => items.push(expr)
    None =>
      match self.single {
        None => self.single = Some(expr)
        Some(first) => {
          self.conjunction = Some([first, expr])
          self.single = None
        }
      }
  }
}

///|
fn LogicalParseFrame::finish_and(self : LogicalParseFrame) -> LogicalExpr {
  match self.conjunction {
    Some(items) => LogicalExpr::And(items)
    None => self.single.unwrap()
  }
}

///|
fn LogicalParseFrame::next_or(self : LogicalParseFrame) -> Unit {
  let branch = self.finish_and()
  match self.alternatives {
    Some(items) => items.push(branch)
    None => self.alternatives = Some([branch])
  }
  self.single = None
  self.conjunction = None
}

///|
fn LogicalParseFrame::finish(self : LogicalParseFrame) -> LogicalExpr {
  let final_branch = self.finish_and()
  let expr = match self.alternatives {
    None => final_branch
    Some(items) => {
      items.push(final_branch)
      LogicalExpr::Or(items)
    }
  }
  if self.negated {
    LogicalExpr::Not(expr)
  } else {
    expr
  }
}

///|
fn Parser::parse_logical_or(self : Parser) -> LogicalExpr raise JsonPathError {
  let parents : Array[LogicalParseFrame] = []
  let mut frame = LogicalParseFrame::new(false)
  let mut need_operand = true
  // Each frame has one conjunction in progress and completed disjunction
  // branches. Entering parentheses suspends it; closing resumes the parent.
  // Do not flatten grouped ASTs or change the grammar of unary '!'.
  while true {
    if need_operand {
      match self.peek().kind {
        TokenKind::LParen => {
          ignore(self.next())
          parents.push(frame)
          frame = LogicalParseFrame::new(false)
        }
        TokenKind::Bang if self.peek_at(1).kind == TokenKind::LParen => {
          ignore(self.next())
          ignore(self.next())
          parents.push(frame)
          frame = LogicalParseFrame::new(true)
        }
        _ => {
          frame.push(self.parse_basic_expr())
          need_operand = false
        }
      }
    } else {
      match self.peek().kind {
        TokenKind::AndAnd => {
          ignore(self.next())
          need_operand = true
        }
        TokenKind::OrOr => {
          ignore(self.next())
          frame.next_or()
          need_operand = true
        }
        TokenKind::RParen if !parents.is_empty() => {
          ignore(self.next())
          let expr = frame.finish()
          frame = parents.pop().unwrap()
          frame.push(expr)
        }
        _ => {
          if !parents.is_empty() {
            // Same diagnostic as expect(RParen) in the old grouped parser.
            raise JsonPathError::ParseError(self.peek().pos, "expected ')'")
          }
          return frame.finish()
        }
      }
    }
  }
  // The loop always returns the completed top-level expression or raises.
  frame.finish()
}

///|
fn is_cmp_op(kind : TokenKind) -> CmpOp? {
  match kind {
    TokenKind::EqEq => Some(CmpOp::Eq)
    TokenKind::BangEq => Some(CmpOp::Ne)
    TokenKind::Lt => Some(CmpOp::Lt)
    TokenKind::Le => Some(CmpOp::Le)
    TokenKind::Gt => Some(CmpOp::Gt)
    TokenKind::Ge => Some(CmpOp::Ge)
    _ => None
  }
}

///|
// ValueType arguments keep the FilterQuery AST. Check its shape without
// allocating a separate SingularQuery that would immediately be discarded.
fn has_singular_shape(fq : FilterQuery) -> Bool {
  for seg in fq.segments {
    match seg {
      Segment::Child(sels) if sels.length() == 1 =>
        match sels[0] {
          Selector::Name(_) | Selector::Index(_) => ()
          _ => return false
        }
      _ => return false
    }
  }
  true
}

///|
fn try_to_singular(fq : FilterQuery) -> SingularQuery? {
  let segs : Array[SingularSegment] = []
  for seg in fq.segments {
    match seg {
      Segment::Child(sels) if sels.length() == 1 =>
        match sels[0] {
          Selector::Name(name) => segs.push(SingularSegment::Name(name))
          Selector::Index(idx) => segs.push(SingularSegment::Index(idx))
          _ => return None
        }
      _ => return None
    }
  }
  Some({ relative: fq.relative, segments: segs, })
}

///|
fn Parser::parse_basic_expr(self : Parser) -> LogicalExpr raise JsonPathError {
  let t = self.peek()
  // Parenthesized and negated-parenthesized expressions are handled by
  // parse_logical_or's explicit group frames. Bare '!' still takes a test
  // expression only (not another bare '!' or a direct comparison).
  if t.kind == TokenKind::Bang {
    ignore(self.next())
    let test_expr = self.parse_test_expr()
    return LogicalExpr::Not(LogicalExpr::Test(test_expr))
  }
  // Query starting with '@' or '$': could be ComparisonExpr (if singular & followed by cmp_op) or TestExpr
  if t.kind == TokenKind::At || t.kind == TokenKind::Dollar {
    let q_pos = t.pos
    let first = self.pos
    let fq = self.parse_filter_query()
    match is_cmp_op(self.peek().kind) {
      Some(op) => {
        self.check_singular_spacing(first, self.pos)
        let _ = self.next()
        match try_to_singular(fq) {
          Some(sq) => {
            let rhs = self.parse_comparable()
            return LogicalExpr::Cmp(Comparable::SingularQuery(sq), op, rhs)
          }
          None =>
            raise JsonPathError::ParseError(
              q_pos, "non-singular query cannot be used in comparison",
            )
        }
      }
      None => return LogicalExpr::Test(TestExpr::FilterQuery(fq))
    }
  }
  // Function call: could be ComparisonExpr (if returns ValueType & followed by cmp_op) or TestExpr (if LogicalType/NodesType)
  if t.kind is TokenKind::Ident(_) && self.peek_at(1).kind == TokenKind::LParen {
    let f_pos = t.pos
    let (fname, fargs, ret_type) = self.parse_function_call()
    match is_cmp_op(self.peek().kind) {
      Some(op) => {
        if ret_type != FuncType::ValueType {
          raise JsonPathError::TypeError(
            f_pos,
            "function '\{fname}' does not return ValueType and cannot be compared",
          )
        }
        let _ = self.next()
        let rhs = self.parse_comparable()
        return LogicalExpr::Cmp(Comparable::FunctionCall(fname, fargs), op, rhs)
      }
      None => {
        if ret_type == FuncType::ValueType {
          raise JsonPathError::TypeError(
            f_pos,
            "function '\{fname}' returns ValueType and cannot be used directly as a test expression",
          )
        }
        return LogicalExpr::Test(TestExpr::FunctionCall(fname, fargs))
      }
    }
  }
  // Otherwise must start with a literal followed by a comparison operator
  let lhs = self.parse_literal()
  match is_cmp_op(self.peek().kind) {
    Some(op) => {
      let _ = self.next()
      let rhs = self.parse_comparable()
      LogicalExpr::Cmp(Comparable::Literal(lhs), op, rhs)
    }
    None =>
      raise JsonPathError::ParseError(
        self.peek().pos,
        "expected comparison operator after literal",
      )
  }
}

///|
fn Parser::parse_test_expr(self : Parser) -> TestExpr raise JsonPathError {
  let t = self.peek()
  if t.kind == TokenKind::At || t.kind == TokenKind::Dollar {
    TestExpr::FilterQuery(self.parse_filter_query())
  } else if t.kind is TokenKind::Ident(_) &&
    self.peek_at(1).kind == TokenKind::LParen {
    let f_pos = t.pos
    let (fname, fargs, ret_type) = self.parse_function_call()
    if ret_type == FuncType::ValueType {
      raise JsonPathError::TypeError(
        f_pos,
        "function '\{fname}' returns ValueType and cannot be used as a test expression",
      )
    }
    TestExpr::FunctionCall(fname, fargs)
  } else {
    raise JsonPathError::ParseError(
      t.pos,
      "expected filter query or function call after '!'",
    )
  }
}

///|
fn Parser::parse_comparable(self : Parser) -> Comparable raise JsonPathError {
  let t = self.peek()
  if t.kind == TokenKind::At || t.kind == TokenKind::Dollar {
    let q_pos = t.pos
    let first = self.pos
    let fq = self.parse_filter_query()
    self.check_singular_spacing(first, self.pos)
    match try_to_singular(fq) {
      Some(sq) => Comparable::SingularQuery(sq)
      None =>
        raise JsonPathError::ParseError(
          q_pos, "non-singular query cannot be used in comparison",
        )
    }
  } else if t.kind is TokenKind::Ident(_) &&
    self.peek_at(1).kind == TokenKind::LParen {
    let f_pos = t.pos
    let (fname, fargs, ret_type) = self.parse_function_call()
    if ret_type != FuncType::ValueType {
      raise JsonPathError::TypeError(
        f_pos,
        "function '\{fname}' does not return ValueType and cannot be compared",
      )
    }
    Comparable::FunctionCall(fname, fargs)
  } else {
    Comparable::Literal(self.parse_literal())
  }
}

///|
fn Parser::parse_literal(self : Parser) -> Json raise JsonPathError {
  let t = self.next()
  match t.kind.as_literal() {
    Some(v) => v
    None => raise JsonPathError::ParseError(t.pos, "expected literal value")
  }
}

///|
fn TokenKind::as_literal(self : TokenKind) -> Json? {
  match self {
    TokenKind::StringLit(s) => Some(Json::string(s))
    TokenKind::IntLit(n) => Some(Json::number(n.to_double()))
    TokenKind::NumLit(d) => Some(Json::number(d))
    TokenKind::Ident("true") => Some(Json::boolean(true))
    TokenKind::Ident("false") => Some(Json::boolean(false))
    TokenKind::Ident("null") => Some(Json::null())
    _ => None
  }
}

///|
fn Parser::parse_filter_query(self : Parser) -> FilterQuery raise JsonPathError {
  let t = self.next()
  let relative = match t.kind {
    TokenKind::At => true
    TokenKind::Dollar => false
    _ => raise JsonPathError::ParseError(t.pos, "expected '@' or '$'")
  }
  let segments = self.parse_segments()
  { relative, segments, }
}

///|
fn Parser::parse_function_call(
  self : Parser,
) -> (String, Array[FunctionArg], FuncType) raise JsonPathError {
  if self.call_cache is Some(cache) {
    match cache.get(self.pos) {
      Some(Ok((call, after))) => {
        self.pos = after
        return call
      }
      Some(Err(err)) => raise err
      None => ()
    }
  }
  self.parse_function_call_uncached()
}

///|
// RFC 9535 function-name has a narrower grammar than member-name shorthand.
// Registration/get remain unrestricted; enforce only at the RFC query
// syntax boundary, including when a nonconforming name is registered.
fn valid_function_name(name : String) -> Bool {
  let mut first = true
  for c in name {
    if first {
      if c < 'a' || c > 'z' {
        return false
      }
      first = false
    } else if !(c >= 'a' && c <= 'z') && !(c >= '0' && c <= '9') && c != '_' {
      return false
    }
  }
  !first
}

///|
fn Parser::parse_function_call_uncached(
  self : Parser,
) -> (String, Array[FunctionArg], FuncType) raise JsonPathError {
  let name_tok = self.next()
  let fname = match name_tok.kind {
    TokenKind::Ident(s) => s
    _ => raise JsonPathError::ParseError(name_tok.pos, "expected function name")
  }
  if !valid_function_name(fname) {
    raise JsonPathError::ParseError(
      name_tok.pos,
      "invalid function name '\{fname}'",
    )
  }
  let spec = match self.function_spec(fname) {
    Some(s) => s
    None => raise JsonPathError::UnknownFunction(name_tok.pos, fname)
  }
  self.require_adjacent()
  self.expect(TokenKind::LParen, "'('")
  let args : Array[FunctionArg] = []
  if self.peek().kind != TokenKind::RParen {
    while true {
      let arg_idx = args.length()
      if arg_idx >= spec.param_types.length() {
        raise JsonPathError::TypeError(
          self.peek().pos,
          "too many arguments for function '\{fname}'",
        )
      }
      let expected_ty = spec.param_types[arg_idx]
      args.push(self.parse_function_arg(expected_ty, fname))
      if self.peek().kind == TokenKind::Comma {
        let _ = self.next()
      } else {
        break
      }
    }
  }
  self.expect(TokenKind::RParen, "')'")
  if args.length() != spec.param_types.length() {
    raise JsonPathError::TypeError(
      name_tok.pos,
      "function '\{fname}' expects \{spec.param_types.length()} arguments, got \{args.length()}",
    )
  }
  (fname, args, spec.return_type)
}

///|
/// Parse and statically type-check a single function argument per RFC 9535 §2.4.2.
fn Parser::parse_function_arg(
  self : Parser,
  expected : FuncType,
  caller : String,
) -> FunctionArg raise JsonPathError {
  let t = self.peek()
  match expected {
    FuncType::LogicalType => {
      let expr = self.parse_logical_or()
      FunctionArg::LogicalExpr(expr)
    }
    FuncType::NodesType =>
      if t.kind == TokenKind::At || t.kind == TokenKind::Dollar {
        FunctionArg::FilterQuery(self.parse_filter_query())
      } else if t.kind is TokenKind::Ident(_) &&
        self.peek_at(1).kind == TokenKind::LParen {
        let f_pos = t.pos
        let (fname, fargs, ret_type) = self.parse_function_call()
        if ret_type != FuncType::NodesType {
          raise JsonPathError::TypeError(
            f_pos,
            "function '\{caller}' expects NodesType argument, but '\{fname}' does not return NodesType",
          )
        }
        FunctionArg::FunctionCall(fname, fargs)
      } else {
        raise JsonPathError::TypeError(
          t.pos,
          "function '\{caller}' expects a NodesType argument (query or NodesType function)",
        )
      }
    FuncType::ValueType =>
      if t.kind == TokenKind::At || t.kind == TokenKind::Dollar {
        let q_pos = t.pos
        let first = self.pos
        let fq = self.parse_filter_query()
        if !has_singular_shape(fq) {
          raise JsonPathError::TypeError(
            q_pos,
            "function '\{caller}' expects ValueType; non-singular query must be wrapped with value()",
          )
        }
        // A general filter-query allowing blanks inside square brackets is
        // syntactically a query, but not the RFC's singular-query and
        // therefore not a well-typed ValueType argument.
        if self.singular_spacing_violation(first, self.pos) is Some(pos) {
          raise JsonPathError::TypeError(
            pos,
            "function '\{caller}' expects ValueType; whitespace inside singular selector",
          )
        }
        FunctionArg::FilterQuery(fq)
      } else if t.kind is TokenKind::Ident(_) &&
        self.peek_at(1).kind == TokenKind::LParen {
        let f_pos = t.pos
        let (fname, fargs, ret_type) = self.parse_function_call()
        if ret_type != FuncType::ValueType {
          raise JsonPathError::TypeError(
            f_pos,
            "function '\{caller}' expects ValueType argument",
          )
        }
        FunctionArg::FunctionCall(fname, fargs)
      } else {
        FunctionArg::Literal(self.parse_literal())
      }
  }
}
