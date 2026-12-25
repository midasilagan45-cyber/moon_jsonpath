///|
priv struct Parser {
  chars : Array[Char]
  mut pos : Int32
}

///|
fn Parser::new(pattern : String) -> Parser raise RegexError {
  // Like String::to_array, reserve the UTF-16 length as an upper bound
  // on scalar count, avoiding repeated array growth on long patterns.
  let chars : Array[Char] = Array(capacity=pattern.length())
  for c in pattern {
    // I-Regexp pattern text consists of Unicode scalar values (RFC 9485
    // sections 1 and 3). A host String may contain an isolated UTF-16 unit.
    let cp = c.to_int()
    if cp >> 11 == 0x1B { // U+D800..U+DFFF
      raise RegexError::UnexpectedChar(chars.length(), c)
    }
    chars.push(c)
  }
  { chars, pos: 0, }
}

///|
fn Parser::peek(self : Parser) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn Parser::next(self : Parser) -> Char? {
  if self.pos < self.chars.length() {
    let c = self.chars[self.pos]
    self.pos += 1
    Some(c)
  } else {
    None
  }
}

///|
priv struct GroupFrame {
  // -1 identifies the top-level branch; other values are scalar offsets.
  opening : Int32
  mut single : Expr?
  mut items : Array[Expr]?
  mut branches : Array[Expr]?
}

///|
fn GroupFrame::new(opening : Int32) -> GroupFrame {
  { opening, single: None, items: None, branches: None, }
}

///|
fn GroupFrame::push(self : GroupFrame, item : Expr) -> Unit {
  // Avoid allocating arrays for the common zero/singleton sequence and
  // for plain wrapper parentheses that eventually disappear from the AST.
  match self.items {
    Some(items) => items.push(item)
    None =>
      match self.single {
        None => self.single = Some(item)
        Some(first) => {
          self.items = Some([first, item])
          self.single = None
        }
      }
  }
}

///|
fn GroupFrame::sequence(self : GroupFrame) -> Expr {
  match self.items {
    Some(items) => Expr::Seq(items)
    None => self.single.unwrap_or(Expr::Empty)
  }
}

///|
fn GroupFrame::next_branch(self : GroupFrame) -> Unit {
  let child = self.sequence()
  match self.branches {
    None => self.branches = Some([child])
    Some(branches) => branches.push(child)
  }
  // A Seq AST may reference the prior items, so replace rather than clear.
  self.items = None
  self.single = None
}

///|
fn GroupFrame::finish(self : GroupFrame) -> Expr {
  match self.branches {
    None => self.sequence()
    Some(branches) => {
      branches.push(self.sequence())
      Expr::Alt(branches)
    }
  }
}

///|
/// Parse an RFC 9485 I-Regexp pattern into an AST.
pub fn parse(pattern : String) -> Expr raise RegexError {
  let p = Parser::new(pattern)
  let parents : Array[GroupFrame] = []
  let mut frame = GroupFrame::new(-1)
  // Enter and leave groups explicitly. Each frame retains precisely the
  // original recursive sequence and alternation structure.
  while true {
    match p.peek() {
      None => {
        if frame.opening >= 0 {
          raise RegexError::UnclosedGroup(frame.opening)
        }
        break
      }
      Some('(') => {
        let opening = p.pos
        ignore(p.next())
        parents.push(frame)
        frame = GroupFrame::new(opening)
      }
      Some(')') =>
        match parents.pop() {
          None => raise RegexError::UnexpectedChar(p.pos, ')')
          Some(parent) => {
            ignore(p.next())
            let atom = frame.finish()
            frame = parent
            frame.push(p.parse_quantifier(atom))
          }
        }
      Some('|') => {
        ignore(p.next())
        frame.next_branch()
      }
      Some(_) => {
        let atom = p.parse_atom()
        frame.push(p.parse_quantifier(atom))
      }
    }
  }
  frame.finish()
}

///|
fn Parser::parse_quantifier(
  self : Parser,
  atom : Expr,
) -> Expr raise RegexError {
  match self.peek() {
    Some('?') => {
      ignore(self.next())
      Expr::Repeat(atom, 0, Some(1))
    }
    Some('*') => {
      ignore(self.next())
      Expr::Repeat(atom, 0, None)
    }
    Some('+') => {
      ignore(self.next())
      Expr::Repeat(atom, 1, None)
    }
    Some('{') => self.parse_brace_quantifier(atom)
    _ => atom
  }
}

///|
fn Parser::parse_brace_quantifier(
  self : Parser,
  atom : Expr,
) -> Expr raise RegexError {
  let start_pos = self.pos
  let _ = self.next() // consume '{'
  let min_val = self.parse_uint(start_pos)
  match self.peek() {
    Some('}') => {
      let _ = self.next()
      Expr::Repeat(atom, min_val, Some(min_val))
    }
    Some(',') => {
      let _ = self.next()
      match self.peek() {
        Some('}') => {
          let _ = self.next()
          Expr::Repeat(atom, min_val, None)
        }
        _ => {
          let max_val = self.parse_uint(start_pos)
          match self.next() {
            Some('}') => {
              if max_val < min_val {
                raise RegexError::InvalidQuantifier(
                  start_pos, "max quantifier is smaller than min",
                )
              }
              Expr::Repeat(atom, min_val, Some(max_val))
            }
            _ =>
              raise RegexError::InvalidQuantifier(
                start_pos, "expected '}' in quantifier",
              )
          }
        }
      }
    }
    _ =>
      raise RegexError::InvalidQuantifier(
        start_pos, "expected ',' or '}' in quantifier",
      )
  }
}

///|
fn Parser::parse_uint(self : Parser, err_pos : Int32) -> Int32 raise RegexError {
  let mut seen = false
  let mut acc = 0
  while true {
    match self.peek() {
      Some(c) if c >= '0' && c <= '9' => {
        ignore(self.next())
        seen = true
        acc = acc * 10 + (c.to_int() - '0'.to_int())
        if acc > 1000 {
          raise RegexError::InvalidQuantifier(
            err_pos, "implementation resource limit: individual quantifier exceeds 1000",
          )
        }
      }
      _ => break
    }
  }
  if !seen {
    raise RegexError::InvalidQuantifier(
      err_pos, "expected digits in quantifier",
    )
  }
  acc
}

///|
fn Parser::parse_atom(self : Parser) -> Expr raise RegexError {
  let start_pos = self.pos
  match self.next() {
    None => raise RegexError::UnexpectedEof(start_pos)
    Some('.') => Expr::Dot
    Some('[') => self.parse_char_class(start_pos)
    Some('\\') => self.parse_escape_expr(start_pos)
    Some('?' | '*' | '+' | '{' | '}' | ']' | '(' | ')') as ch =>
      raise RegexError::UnexpectedChar(start_pos, ch.unwrap())
    Some(c) => Expr::Literal(c)
  }
}

///|
fn Parser::parse_single_char_escape(
  self : Parser,
  err_pos : Int32,
) -> Char raise RegexError {
  match self.next() {
    None => raise RegexError::UnexpectedEof(err_pos)
    Some('n') => '\n'
    Some('r') => '\r'
    Some('t') => '\t'
    Some(
      '\\'
      | '|'
      | '.'
      | '-'
      | '^'
      | '?'
      | '*'
      | '+'
      | '{'
      | '}'
      | '('
      | ')'
      | '['
      | ']' as c,
    ) => c
    Some(c) => raise RegexError::InvalidEscape(err_pos, "\\" + c.to_string())
  }
}

///|
fn Parser::parse_category_name(
  self : Parser,
  err_pos : Int32,
) -> String raise RegexError {
  match self.next() {
    Some('{') => ()
    _ => raise RegexError::InvalidEscape(err_pos, "expected '{' after \\p/\\P")
  }
  let buf = StringBuilder()
  while true {
    match self.next() {
      None => raise RegexError::UnexpectedEof(err_pos)
      Some('}') => break
      Some(c) => buf.write_char(c)
    }
  }
  let name = buf.to_string()
  if !is_valid_category(name) {
    raise RegexError::UnknownCategory(err_pos, name)
  }
  name
}

///|
fn Parser::parse_escape_expr(
  self : Parser,
  err_pos : Int32,
) -> Expr raise RegexError {
  match self.peek() {
    Some('p') => {
      let _ = self.next()
      let cat = self.parse_category_name(err_pos)
      Expr::UnicodeCat(cat, false)
    }
    Some('P') => {
      let _ = self.next()
      let cat = self.parse_category_name(err_pos)
      Expr::UnicodeCat(cat, true)
    }
    _ => Expr::Literal(self.parse_single_char_escape(err_pos))
  }
}

///|
fn Parser::parse_char_class(
  self : Parser,
  start_pos : Int32,
) -> Expr raise RegexError {
  let negated = if self.peek() == Some('^') {
    let _ = self.next()
    true
  } else {
    false
  }
  let items : Array[ClassItem] = []
  while true {
    match self.peek() {
      None => raise RegexError::UnclosedClass(start_pos)
      Some(']') => {
        let _ = self.next()
        if items.length() == 0 {
          raise RegexError::UnexpectedChar(self.pos - 1, ']')
        }
        break
      }
      Some('\\') => {
        let esc_pos = self.pos
        let _ = self.next()
        match self.peek() {
          Some('p') => {
            let _ = self.next()
            let cat = self.parse_category_name(esc_pos)
            items.push(ClassItem::Category(cat, false))
          }
          Some('P') => {
            let _ = self.next()
            let cat = self.parse_category_name(esc_pos)
            items.push(ClassItem::Category(cat, true))
          }
          _ => {
            let ch = self.parse_single_char_escape(esc_pos)
            self.finish_class_char(ch, esc_pos, items)
          }
        }
      }
      Some('[') => raise RegexError::UnexpectedChar(self.pos, '[')
      Some('-') => {
        // RFC 9485 Figure 1: a bare dash is permitted at the class's
        // first or last position, but is not a CCchar (range endpoint).
        let at_end = self.pos + 1 < self.chars.length() &&
          self.chars[self.pos + 1] == ']'
        if !items.is_empty() && !at_end {
          raise RegexError::UnexpectedChar(self.pos, '-')
        }
        let _ = self.next()
        items.push(ClassItem::Single('-'))
      }
      Some(c) => {
        let c_pos = self.pos
        let _ = self.next()
        self.finish_class_char(c, c_pos, items)
      }
    }
  }
  Expr::CharClass(negated, items)
}

///|
fn Parser::finish_class_char(
  self : Parser,
  first : Char,
  first_pos : Int32,
  items : Array[ClassItem],
) -> Unit raise RegexError {
  if self.peek() == Some('-') {
    // Look ahead: if '-' is immediately followed by ']', it's a literal '-'
    if self.pos + 1 < self.chars.length() && self.chars[self.pos + 1] != ']' {
      let _ = self.next() // consume '-'
      let second = match self.peek() {
        None => raise RegexError::UnclosedClass(first_pos)
        Some('\\') => {
          let esc_pos = self.pos
          let _ = self.next()
          self.parse_single_char_escape(esc_pos)
        }
        Some('[') => raise RegexError::UnexpectedChar(self.pos, '[')
        Some('-') => raise RegexError::UnexpectedChar(self.pos, '-')
        Some(c) => {
          let _ = self.next()
          c
        }
      }
      if second.to_int() < first.to_int() {
        raise RegexError::InvalidRange(first_pos, first, second)
      }
      items.push(ClassItem::Range(first, second))
      return
    }
  }
  items.push(ClassItem::Single(first))
}
