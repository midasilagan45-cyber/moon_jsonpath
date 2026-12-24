///|
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int32
  registry : FuncRegistry
}

///|
fn Parser::new(tokens : Array[Token], registry : FuncRegistry) -> Parser {
  { tokens, pos: 0, registry, }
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
fn Parser::check_singular_spacing(
  self : Parser,
  first : Int32,
  end : Int32,
) -> Unit raise JsonPathError {
  for i = first + 1; i < end; i = i + 1 {
    if self.tokens[i].after_blank &&
      (
        self.tokens[i - 1].kind == TokenKind::LBracket ||
        self.tokens[i].kind == TokenKind::RBracket
      ) {
      raise JsonPathError::ParseError(
        self.tokens[i].pos,
        "unexpected whitespace in singular selector",
      )
    }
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
/// Parse an RFC 9535 JSONPath query string into a statically validated `Query` AST.
pub fn parse(
  input : String,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Query raise JsonPathError {
  let tokens = tokenize(input)
  let p = Parser::new(tokens, registry)
  p.require_adjacent()
  p.expect(TokenKind::Dollar, "'$'")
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
      let _ = self.next()
      let expr = self.parse_logical_or()
      Selector::Filter(expr)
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
fn Parser::parse_logical_or(self : Parser) -> LogicalExpr raise JsonPathError {
  let items : Array[LogicalExpr] = [self.parse_logical_and()]
  while self.peek().kind == TokenKind::OrOr {
    let _ = self.next()
    items.push(self.parse_logical_and())
  }
  if items.length() == 1 {
    items[0]
  } else {
    LogicalExpr::Or(items)
  }
}

///|
fn Parser::parse_logical_and(self : Parser) -> LogicalExpr raise JsonPathError {
  let items : Array[LogicalExpr] = [self.parse_basic_expr()]
  while self.peek().kind == TokenKind::AndAnd {
    let _ = self.next()
    items.push(self.parse_basic_expr())
  }
  if items.length() == 1 {
    items[0]
  } else {
    LogicalExpr::And(items)
  }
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
  // Negation: '!' '(' logical_or ')' or '!' test_expr
  if t.kind == TokenKind::Bang {
    let _ = self.next()
    if self.peek().kind == TokenKind::LParen {
      let _ = self.next()
      let inner = self.parse_logical_or()
      self.expect(TokenKind::RParen, "')'")
      return LogicalExpr::Not(inner)
    }
    let test_expr = self.parse_test_expr()
    return LogicalExpr::Not(LogicalExpr::Test(test_expr))
  }
  // Parenthesized logical expression: '(' logical_or ')'
  if t.kind == TokenKind::LParen {
    let _ = self.next()
    let inner = self.parse_logical_or()
    self.expect(TokenKind::RParen, "')'")
    return inner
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
  match t.kind {
    TokenKind::StringLit(s) => Json::string(s)
    TokenKind::IntLit(n) => Json::number(n.to_double())
    TokenKind::NumLit(d) => Json::number(d)
    TokenKind::Ident("true") => Json::boolean(true)
    TokenKind::Ident("false") => Json::boolean(false)
    TokenKind::Ident("null") => Json::null()
    _ => raise JsonPathError::ParseError(t.pos, "expected literal value")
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
  let name_tok = self.next()
  let fname = match name_tok.kind {
    TokenKind::Ident(s) => s
    _ => raise JsonPathError::ParseError(name_tok.pos, "expected function name")
  }
  let spec = match self.registry.get(fname) {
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
        let fq = self.parse_filter_query()
        if try_to_singular(fq) is None {
          raise JsonPathError::TypeError(
            q_pos,
            "function '\{caller}' expects ValueType; non-singular query must be wrapped with value()",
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
