///|
fn expect_non_scalar_pattern(
  pattern : String,
  offset : Int32,
  raw : String,
) -> Unit raise Error {
  let invalid = raw[0].unsafe_to_char()
  let expected = @iregexp.RegexError::UnexpectedChar(offset, invalid)
  let parse_error = try {
    ignore(@iregexp.parse(pattern))
    None
  } catch {
    error => Some(error)
  }
  assert_eq(parse_error, Some(expected))
  let compile_error = try {
    ignore(@iregexp.compile(pattern))
    None
  } catch {
    error => Some(error)
  }
  assert_eq(compile_error, Some(expected))
}

///|
test "RFC 9485 excludes isolated host surrogate units from literal and class patterns" {
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  assert_eq(high.code_units().length(), 1)
  assert_eq(low.code_units().length(), 1)
  for raw in [high, low] {
    for prefix in ["", "abc", "🙂漢", "a".repeat(65), "🙂".repeat(64)] {
      let n = prefix.char_length()
      expect_non_scalar_pattern(prefix + raw, n, raw)
      expect_non_scalar_pattern(prefix + raw + ".+", n, raw)
      expect_non_scalar_pattern(prefix + "\\p{" + raw + "}+", n + 3, raw)
      expect_non_scalar_pattern(prefix + "[" + raw + "]", n + 1, raw)
      expect_non_scalar_pattern(prefix + "[a-" + raw + "]", n + 3, raw)
      expect_non_scalar_pattern(prefix + "\\p{" + raw + "}", n + 3, raw)
      expect_non_scalar_pattern(prefix + "\\" + raw, n + 1, raw)
    }
  }
  let paired = high + low
  assert_eq(paired, "🙂")
  assert_true(@iregexp.full_match(paired, "🙂"))
  assert_true(@iregexp.full_match("[" + paired + "]", "🙂"))
  assert_true(@iregexp.search("漢" + paired, "xx漢🙂yy"))
  expect_non_scalar_pattern("漢" + paired + high, 2, high)
  expect_non_scalar_pattern("[" + paired + low + "]", 2, low)
}
