///|
test "RFC character predicates use scalar values, not UTF-16 or line separator conventions" {
  let dot = @iregexp.compile(".")
  for c in ["\u{0}", "\u{85}", "\u{2028}", "\u{2029}", "🙂", "\u{10FFFF}"] {
    assert_true(dot.full_match(c))
  }
  assert_false(dot.full_match("\r"))
  assert_false(dot.full_match("\n"))
  assert_true(@iregexp.full_match("\\p{Lu}", "𐐀"))
  assert_true(@iregexp.full_match("\\p{Ll}", "𐐨"))
  assert_true(@iregexp.full_match("[\u{D7FF}-\u{E000}]", "\u{E000}"))
  assert_false(@iregexp.full_match("[\u{D7FF}-\u{E000}]", "🙂"))
  assert_false(@iregexp.full_match("é", "e\u{301}"))
  assert_true(@iregexp.full_match("e\\p{Mn}", "e\u{301}"))
}

///|
test "indexed classes combine range unions, category unions and whole-class complement" {
  let p = "[z-za-cb-ee-f\\p{Nd}\\p{Sm}\\p{So}\\p{Co}\\p{Mn}]"
  let positive = @iregexp.compile(p)
  let negative = @iregexp.compile(
    "[^" + "z-za-cb-ee-f\\p{Nd}\\p{Sm}\\p{So}\\p{Co}\\p{Mn}]",
  )
  for s in ["a", "f", "z", "𝟎", "🙂", "∯", "\u{F0000}", "\u{301}"] {
    assert_true(positive.full_match(s))
    assert_false(negative.full_match(s))
  }
  for s in ["g", "𐐀", "黑", "\r", "\u{10FFFF}"] {
    assert_false(positive.full_match(s))
    assert_true(negative.full_match(s))
  }
  assert_true(@iregexp.full_match("[\\p{L}\\P{L}abcdefgh]+", "a🙂\n𝟎"))
  assert_false(@iregexp.search("[^\\p{L}\\P{L}abcdefgh]", "a🙂\n𝟎"))
}

///|
test "nullable alternation and complement search independently restart at Unicode scalar boundaries" {
  let a = @iregexp.compile("(\\p{So}|){2,3}\\p{Nd}")
  assert_false(a.full_match("x🙂𝟎"))
  assert_true(a.search("x🙂𝟎"))
  assert_true(a.full_match("𝟎"))
  assert_false(a.search("🙂a"))
  assert_true(@iregexp.compile("([^\\P{Nd}]|)*").search(""))
  assert_true(@iregexp.compile("([^\\P{Nd}]|)*").search("字"))
  assert_false(@iregexp.compile("([^\\P{Nd}]|)*").full_match("字"))
}

///|
test "range quantifier accepts long legal leading zeros and retains resource diagnostics" {
  let prefix = StringBuilder()
  prefix.write_string("a{")
  for _ in 0..<20000 {
    prefix.write_char('0')
  }
  prefix.write_string("1}")
  assert_true(@iregexp.full_match(prefix.to_string(), "a"))
  assert_false(@iregexp.full_match(prefix.to_string(), "aa"))
  let huge = StringBuilder()
  huge.write_string("a{")
  for _ in 0..<20000 {
    huge.write_char('9')
  }
  huge.write_char('}')
  match (Ok(@iregexp.compile(huge.to_string())) catch { e => Err(e) }) {
    Err(@iregexp.RegexError::InvalidQuantifier(pos, message)) => {
      assert_eq(pos, 1)
      assert_true(message.has_prefix("implementation resource limit:"))
    }
    _ => abort("expected range resource error")
  }
}
