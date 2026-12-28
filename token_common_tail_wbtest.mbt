///|
test "token positions and blank flags across all punctuation" {
  let input = "\t$@.*[](),:?... == != ! < <= > >= && ||\r\n"
  let tokens = tokenize(input)
  let expected : Array[TokenKind] = [
    Dollar,
    At,
    Dot,
    Star,
    LBracket,
    RBracket,
    LParen,
    RParen,
    Comma,
    Colon,
    Question,
    DotDot,
    Dot,
    EqEq,
    BangEq,
    Bang,
    Lt,
    Le,
    Gt,
    Ge,
    AndAnd,
    OrOr,
    Eof,
  ]
  let positions = [
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 19, 22, 24, 26, 29, 31, 34, 37,
    41,
  ]
  assert_eq(tokens.length(), expected.length())
  for i in 0..<expected.length() {
    assert_true(tokens[i].kind == expected[i])
    assert_eq(tokens[i].pos, positions[i])
    assert_eq(tokens[i].after_blank, i == 0 || i >= 13)
  }
}

///|
test "token quote delimiters, signed numbers, and Unicode scalar offsets" {
  let tokens = tokenize("🙂'a\\'b'\"c\\\"d\" -0 -1 0 1.5 -2E+3 ")
  let expected : Array[TokenKind] = [
    Ident("🙂"),
    StringLit("a'b"),
    StringLit("c\"d"),
    NumLit(-0.0),
    IntLit(-1L),
    IntLit(0L),
    NumLit(1.5),
    NumLit(-2000.0),
    Eof,
  ]
  let positions = [0, 1, 7, 14, 17, 20, 22, 26, 32]
  assert_eq(tokens.length(), expected.length())
  for i in 0..<expected.length() {
    assert_true(tokens[i].kind == expected[i])
    assert_eq(tokens[i].pos, positions[i])
    assert_eq(tokens[i].after_blank, i >= 3)
  }
  guard tokens[3].kind is NumLit(d) else {
    abort("expected numeric negative zero")
  }
  assert_eq(d.reinterpret_as_int64(), -9223372036854775808L)
}

///|
test "tokenizer failures preserve exact scalar positions and messages, and EOF is once" {
  let cases = [
    ("🙂 =", 2, "expected '=='"),
    ("🙂 &", 2, "expected '&&'"),
    ("🙂 |", 2, "expected '||'"),
    ("🙂 -", 2, "expected digit in number"),
    ("🙂 01", 2, "leading zero in number literal"),
    ("🙂 1.", 4, "expected digit after decimal point"),
    ("🙂 -1e+", 6, "expected digit in exponent"),
    ("🙂 'x", 2, "unterminated string literal"),
    ("🙂 \"x", 2, "unterminated string literal"),
    ("🙂 #", 2, "unexpected character '#'"),
  ]
  for (input, pos, message) in cases {
    let result = Ok(tokenize(input)) catch { e => Err(e) }
    match result {
      Err(e) => assert_true(e == JsonPathError::LexError(pos, message))
      _ => abort("expected lexical error")
    }
  }
  for
    (input, n, pos, blank) in [
      ("", 1, 0, false),
      ("$", 2, 1, false),
      (" \t", 1, 2, true),
    ] {
    let tokens = tokenize(input)
    assert_eq(tokens.length(), n)
    assert_true(tokens[n - 1].kind is Eof)
    assert_eq(tokens[n - 1].pos, pos)
    assert_eq(tokens[n - 1].after_blank, blank)
  }
}
