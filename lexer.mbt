///|
#derive(Eq)
priv enum TokenKind {
  Dollar // $
  At // @
  Dot // .
  DotDot // ..
  Star // *
  LBracket // [
  RBracket // ]
  LParen // (
  RParen // )
  Comma // ,
  Colon // :
  Question // ?
  Bang // !
  AndAnd // &&
  OrOr // ||
  EqEq // ==
  BangEq // !=
  Lt // <
  Le // <=
  Gt // >
  Ge // >=
  Ident(String)
  StringLit(String)
  IntLit(Int64)
  NumLit(Double)
  Eof
}

///|
priv struct Token {
  kind : TokenKind
  after_blank : Bool
  pos : Int32
}

///|
priv struct Lexer {
  remaining : Iter[Char]
  mut current : Char?
  mut pos : Int32
}

///|
fn Lexer::new(input : String) -> Lexer {
  // Only one scalar of lookahead is needed. Avoid copying the whole input
  // into Array[Char], especially a long string or a trailing invalid query.
  let remaining = input.iter()
  { remaining, current: remaining.next(), pos: 0, }
}

///|
fn Lexer::peek(self : Lexer) -> Char? {
  self.current
}

///|
fn Lexer::next(self : Lexer) -> Char? {
  match self.current {
    Some(c) => {
      self.current = self.remaining.next()
      self.pos += 1
      Some(c)
    }
    None => None
  }
}

///|
/// RFC 9535 §2.1 blank space: SP (0x20), HTAB (0x09), LF (0x0A), CR (0x0D).
fn is_blank(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

///|
/// RFC 9535 §2.5.1.1 name-first: ALPHA / "_" / %x80-D7FF / %xE000-10FFFF
fn is_name_first(c : Char) -> Bool {
  let cp = c.to_int()
  (cp >= 0x41 && cp <= 0x5A) ||
  (cp >= 0x61 && cp <= 0x7A) ||
  cp == 0x5F ||
  (cp >= 0x80 && cp <= 0xD7FF) ||
  (cp >= 0xE000 && cp <= 0x10FFFF)
}

///|
/// RFC 9535 §2.5.1.1 name-char: name-first / DIGIT
fn is_name_char(c : Char) -> Bool {
  is_name_first(c) || (c >= '0' && c <= '9')
}

///|
fn hex_digit(c : Char) -> Int32? {
  match c {
    '0'..<='9' => Some(c.to_int() - '0'.to_int())
    'a'..<='f' => Some(c.to_int() - 'a'.to_int() + 10)
    'A'..<='F' => Some(c.to_int() - 'A'.to_int() + 10)
    _ => None
  }
}

///|
fn Lexer::read_hex4(self : Lexer, err_pos : Int32) -> Int32 raise JsonPathError {
  let mut val = 0
  for _i = 0; _i < 4; _i = _i + 1 {
    match self.next() {
      None => raise JsonPathError::LexError(err_pos, "unterminated \\u escape")
      Some(c) =>
        match hex_digit(c) {
          Some(d) => val = (val << 4) | d
          None =>
            raise JsonPathError::LexError(
              self.pos - 1,
              "invalid hex digit in \\u escape",
            )
        }
    }
  }
  val
}

///|
fn Lexer::read_string(self : Lexer, quote : Char) -> String raise JsonPathError {
  let start_pos = self.pos - 1
  let buf = StringBuilder()
  while true {
    match self.next() {
      None =>
        raise JsonPathError::LexError(start_pos, "unterminated string literal")
      Some(c) if c == quote => break
      Some('\\') => {
        let esc_pos = self.pos - 1
        match self.next() {
          None => raise JsonPathError::LexError(esc_pos, "unterminated escape")
          Some('b') => buf.write_char('\b')
          Some('f') => buf.write_char('\f')
          Some('n') => buf.write_char('\n')
          Some('r') => buf.write_char('\r')
          Some('t') => buf.write_char('\t')
          Some('/') => buf.write_char('/')
          Some('\\') => buf.write_char('\\')
          Some('\'') if quote == '\'' => buf.write_char('\'')
          Some('"') if quote == '"' => buf.write_char('"')
          Some('u') => {
            let u1 = self.read_hex4(esc_pos)
            if u1 >= 0xD800 && u1 <= 0xDBFF {
              // High surrogate — must be followed by \uXXXX low surrogate
              if self.next() != Some('\\') || self.next() != Some('u') {
                raise JsonPathError::LexError(
                  esc_pos, "unpaired high surrogate in string literal",
                )
              }
              let u2 = self.read_hex4(esc_pos)
              if u2 < 0xDC00 || u2 > 0xDFFF {
                raise JsonPathError::LexError(
                  esc_pos, "invalid low surrogate in string literal",
                )
              }
              let cp = 0x10000 + ((u1 - 0xD800) << 10) + (u2 - 0xDC00)
              match cp.to_char() {
                Some(ch) => buf.write_char(ch)
                None =>
                  raise JsonPathError::LexError(
                    esc_pos, "invalid unicode code point",
                  )
              }
            } else if u1 >= 0xDC00 && u1 <= 0xDFFF {
              raise JsonPathError::LexError(
                esc_pos, "unpaired low surrogate in string literal",
              )
            } else {
              match u1.to_char() {
                Some(ch) => buf.write_char(ch)
                None =>
                  raise JsonPathError::LexError(
                    esc_pos, "invalid unicode code point",
                  )
              }
            }
          }
          Some(other) =>
            raise JsonPathError::LexError(
              esc_pos,
              "invalid escape sequence '\\\{other}'",
            )
        }
      }
      Some(c) if c.to_int() < 0x20 =>
        raise JsonPathError::LexError(
          self.pos - 1,
          "unescaped control character in string literal",
        )
      Some(c) => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn Lexer::read_number(
  self : Lexer,
  start_pos : Int32,
) -> TokenKind raise JsonPathError {
  let buf = StringBuilder()
  let mut is_float = false
  let mut negative = false
  if self.peek() == Some('-') {
    negative = true
    buf.write_char('-')
    let _ = self.next()
  }
  match self.peek() {
    Some('0') => {
      buf.write_char('0')
      let _ = self.next()
      // RFC 9535 forbids leading zeros like 01 or -01, and -0 is disallowed as int index
      match self.peek() {
        Some(c) if c >= '0' && c <= '9' =>
          raise JsonPathError::LexError(
            start_pos, "leading zero in number literal",
          )
        _ => ()
      }
    }
    Some(c) if c >= '1' && c <= '9' =>
      while true {
        match self.peek() {
          Some(d) if d >= '0' && d <= '9' => {
            buf.write_char(d)
            let _ = self.next()
          }
          _ => break
        }
      }
    _ => raise JsonPathError::LexError(start_pos, "expected digit in number")
  }
  // Optional fraction
  if self.peek() == Some('.') {
    is_float = true
    buf.write_char('.')
    let _ = self.next()
    let mut frac_digits = 0
    while true {
      match self.peek() {
        Some(d) if d >= '0' && d <= '9' => {
          buf.write_char(d)
          frac_digits += 1
          let _ = self.next()
        }
        _ => break
      }
    }
    if frac_digits == 0 {
      raise JsonPathError::LexError(
        self.pos,
        "expected digit after decimal point",
      )
    }
  }
  // Optional exponent
  if self.peek() == Some('e') || self.peek() == Some('E') {
    is_float = true
    buf.write_char(self.next().unwrap())
    if self.peek() == Some('+') || self.peek() == Some('-') {
      buf.write_char(self.next().unwrap())
    }
    let mut exp_digits = 0
    while true {
      match self.peek() {
        Some(d) if d >= '0' && d <= '9' => {
          buf.write_char(d)
          exp_digits += 1
          let _ = self.next()
        }
        _ => break
      }
    }
    if exp_digits == 0 {
      raise JsonPathError::LexError(self.pos, "expected digit in exponent")
    }
  }
  let text = buf.to_string()
  if !is_float {
    // Disallow -0 as an integer token (RFC 9535 §2.3.3.1); treat -0 as NumLit(-0.0)
    if negative && text == "-0" {
      return TokenKind::NumLit(-0.0)
    }
    // RFC 9535 restricts selector integers to the exact I-JSON range.
    let mut acc : Int64 = 0L
    let mut overflow = false
    for c in text {
      if c == '-' {
        continue
      }
      acc = acc * 10L + (c.to_int() - '0'.to_int()).to_int64()
      if acc > 9007199254740991L {
        overflow = true
        break
      }
    }
    if !overflow {
      return TokenKind::IntLit(if negative { -acc } else { acc })
    }
  }
  let parsed = Some(@json.parse(text)) catch { _ => None }
  match parsed {
    Some(Json::Number(d, ..)) => TokenKind::NumLit(d)
    _ =>
      raise JsonPathError::LexError(
        start_pos,
        "invalid number literal '\{text}'",
      )
  }
}

///|
fn tokenize(input : String) -> Array[Token] raise JsonPathError {
  let lex = Lexer::new(input)
  let tokens : Array[Token] = []
  while true {
    let previous_end = lex.pos
    while true {
      match lex.peek() {
        Some(c) if is_blank(c) => {
          let _ = lex.next()
        }
        _ => break
      }
    }
    let pos = lex.pos
    let after_blank = pos != previous_end
    match lex.peek() {
      None => {
        tokens.push({ kind: TokenKind::Eof, pos, after_blank, })
        break
      }
      Some('$') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::Dollar, pos, after_blank, })
      }
      Some('@') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::At, pos, after_blank, })
      }
      Some('*') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::Star, pos, after_blank, })
      }
      Some('[') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::LBracket, pos, after_blank, })
      }
      Some(']') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::RBracket, pos, after_blank, })
      }
      Some('(') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::LParen, pos, after_blank, })
      }
      Some(')') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::RParen, pos, after_blank, })
      }
      Some(',') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::Comma, pos, after_blank, })
      }
      Some(':') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::Colon, pos, after_blank, })
      }
      Some('?') => {
        let _ = lex.next()
        tokens.push({ kind: TokenKind::Question, pos, after_blank, })
      }
      Some('.') => {
        let _ = lex.next()
        if lex.peek() == Some('.') {
          let _ = lex.next()
          tokens.push({ kind: TokenKind::DotDot, pos, after_blank, })
        } else {
          tokens.push({ kind: TokenKind::Dot, pos, after_blank, })
        }
      }
      Some('=') => {
        let _ = lex.next()
        if lex.peek() == Some('=') {
          let _ = lex.next()
          tokens.push({ kind: TokenKind::EqEq, pos, after_blank, })
        } else {
          raise JsonPathError::LexError(pos, "expected '=='")
        }
      }
      Some('!') => {
        let _ = lex.next()
        if lex.peek() == Some('=') {
          let _ = lex.next()
          tokens.push({ kind: TokenKind::BangEq, pos, after_blank, })
        } else {
          tokens.push({ kind: TokenKind::Bang, pos, after_blank, })
        }
      }
      Some('<') => {
        let _ = lex.next()
        if lex.peek() == Some('=') {
          let _ = lex.next()
          tokens.push({ kind: TokenKind::Le, pos, after_blank, })
        } else {
          tokens.push({ kind: TokenKind::Lt, pos, after_blank, })
        }
      }
      Some('>') => {
        let _ = lex.next()
        if lex.peek() == Some('=') {
          let _ = lex.next()
          tokens.push({ kind: TokenKind::Ge, pos, after_blank, })
        } else {
          tokens.push({ kind: TokenKind::Gt, pos, after_blank, })
        }
      }
      Some('&') => {
        let _ = lex.next()
        if lex.peek() == Some('&') {
          let _ = lex.next()
          tokens.push({ kind: TokenKind::AndAnd, pos, after_blank, })
        } else {
          raise JsonPathError::LexError(pos, "expected '&&'")
        }
      }
      Some('|') => {
        let _ = lex.next()
        if lex.peek() == Some('|') {
          let _ = lex.next()
          tokens.push({ kind: TokenKind::OrOr, pos, after_blank, })
        } else {
          raise JsonPathError::LexError(pos, "expected '||'")
        }
      }
      Some('\'') => {
        let _ = lex.next()
        let s = lex.read_string('\'')
        tokens.push({ kind: TokenKind::StringLit(s), pos, after_blank, })
      }
      Some('"') => {
        let _ = lex.next()
        let s = lex.read_string('"')
        tokens.push({ kind: TokenKind::StringLit(s), pos, after_blank, })
      }
      Some('-') => {
        let num = lex.read_number(pos)
        tokens.push({ kind: num, pos, after_blank, })
      }
      Some(c) if c >= '0' && c <= '9' => {
        let num = lex.read_number(pos)
        tokens.push({ kind: num, pos, after_blank, })
      }
      Some(c) if is_name_first(c) => {
        let buf = StringBuilder()
        while true {
          match lex.peek() {
            Some(ch) if is_name_char(ch) => {
              buf.write_char(ch)
              let _ = lex.next()
            }
            _ => break
          }
        }
        tokens.push({
          kind: TokenKind::Ident(buf.to_string()),
          pos,
          after_blank,
        })
      }
      Some(c) =>
        raise JsonPathError::LexError(pos, "unexpected character '\{c}'")
    }
  }
  tokens
}
