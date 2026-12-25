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
// The input is an ASCII number whose full RFC grammar is already checked.
// Preserve its exact decimal value while eliminating insignificant zeros and
// absorbing the decimal-point position into the explicit exponent before
// asking the SDK to round it to Double. This avoids an SDK exponent cap
// being applied before cancellation by a long fractional prefix.
fn normalized_long_number(text : String) -> String {
  let len = text.length()
  let negative = text[0] == '-'
  let start = if negative { 1 } else { 0 }
  let mut i = start
  // These counts cannot exceed the ASCII token length, an Int32.
  let mut integer_digits = 0
  let mut digit_index = 0
  let mut point = -1
  let mut first = -1
  let mut first_digit = 0
  let mut last = -1
  while i < len {
    let c = text[i]
    if c == 'e' || c == 'E' {
      break
    }
    if c == '.' {
      point = i
    } else {
      if point < 0 {
        integer_digits += 1
      }
      if c != '0' {
        if first < 0 {
          first = i
          first_digit = digit_index
        }
        last = i
      }
      digit_index += 1
    }
    i += 1
  }
  if first < 0 {
    return if negative { "-0" } else { "0" }
  }
  let mut exp = 0L
  let mut exp_negative = false
  if i < len {
    i += 1
    if text[i] == '+' || text[i] == '-' {
      exp_negative = text[i] == '-'
      i += 1
    }
    // The point displacement is bounded by the length of the ASCII
    // token. Beyond len+1000, no cancellation could bring the value
    // into the binary64 range. Int64 multiplication is bounded here.
    let cap = len.to_int64() + 1000L
    while i < len {
      let digit = text[i].to_int() - '0'.to_int()
      // Leading exponent zeros do not require boxed Int64 arithmetic.
      if exp < cap && (exp != 0L || digit != 0) {
        let next = exp * 10L + digit.to_int64()
        exp = if next > cap { cap } else { next }
      }
      i += 1
    }
  }
  let e = (if exp_negative { -exp } else { exp }) +
    integer_digits.to_int64() -
    first_digit.to_int64() -
    1L
  // At decimal orders outside these bounds every nonzero significand
  // rounds to infinity or signed zero under the existing Double policy.
  // Delegate even these to the same SDK parser; do not invent a new
  // non-finite-number comparison policy.
  if e > 308L {
    return if negative { "-1e309" } else { "1e309" }
  }
  if e < -324L {
    return if negative { "-1e-325" } else { "1e-325" }
  }
  let buf = StringBuilder()
  if negative {
    buf.write_char('-')
  }
  buf.write_view(text[first:first + 1])
  if last > first {
    buf.write_char('.')
    if point > first && point <= last {
      // Both slices contain only digits. A StringView avoids copying the
      // potentially long significant coefficient before writing it.
      buf.write_view(text[first + 1:point])
      buf.write_view(text[point + 1:last + 1])
    } else {
      buf.write_view(text[first + 1:last + 1])
    }
  }
  buf.write_char('e')
  buf.write_string(e.to_string())
  buf.to_string()
}

///|
fn Lexer::read_number(
  self : Lexer,
  start_pos : Int32,
) -> TokenKind raise JsonPathError {
  let negative = self.peek() == Some('-')
  if negative {
    let _ = self.next()
  }
  // An exact selector integer is the common path. Accumulate it during
  // lexing instead of constructing and then rescanning its decimal string.
  // Once the exact range is exceeded, retain the original digits for
  // a possible fractional/exponent literal (which can still be finite).
  let mut magnitude = 0L
  let mut wide : StringBuilder? = None
  match self.peek() {
    Some('0') => {
      let _ = self.next()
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
            match wide {
              Some(b) => b.write_char(d)
              None => {
                // The previous magnitude is at most 2^53-1, so even
                // multiplying it by ten before this check fits Int64.
                magnitude = magnitude * 10L +
                  (d.to_int() - '0'.to_int()).to_int64()
                if magnitude > 9007199254740991L {
                  let b = StringBuilder()
                  if negative {
                    b.write_char('-')
                  }
                  b.write_string(magnitude.to_string())
                  wide = Some(b)
                }
              }
            }
            let _ = self.next()
          }
          _ => break
        }
      }
    _ => raise JsonPathError::LexError(start_pos, "expected digit in number")
  }
  let next = self.peek()
  let has_fraction = next == Some('.')
  let has_exponent = next == Some('e') || next == Some('E')
  if wide is None && !has_fraction && !has_exponent {
    // -0 is a valid numeric literal, but not an integer selector.
    if negative && magnitude == 0L {
      return TokenKind::NumLit(-0.0)
    }
    return TokenKind::IntLit(if negative { -magnitude } else { magnitude })
  }
  let buf = match wide {
    Some(b) => b
    None => {
      let b = StringBuilder()
      if negative {
        b.write_char('-')
      }
      b.write_string(magnitude.to_string())
      b
    }
  }
  if has_fraction {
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
  let mut exp_digits = 0
  if self.peek() == Some('e') || self.peek() == Some('E') {
    buf.write_char(self.next().unwrap())
    if self.peek() == Some('+') || self.peek() == Some('-') {
      buf.write_char(self.next().unwrap())
    }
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
  let conversion_text = if exp_digits >= 64 ||
    (exp_digits >= 5 && text.length() >= 32768) {
    // A huge explicit exponent can cancel a long coefficient/decimal
    // prefix. No shorter exponent can reach the SDK's observed cap;
    // normal-sized literals retain the established conversion path.
    normalized_long_number(text)
  } else if !has_fraction &&
    exp_digits == 0 &&
    text.length() - (if negative { 1 } else { 0 }) >= 310 {
    // A 310-digit positive decimal integer is already >=1e309. It
    // cannot be an index/step, and as a literal overflows Double.
    if negative {
      "-1e309"
    } else {
      "1e309"
    }
  } else {
    text
  }
  let parsed = Some(@json.parse(conversion_text)) catch { _ => None }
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
