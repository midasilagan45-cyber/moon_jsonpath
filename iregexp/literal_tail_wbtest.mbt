///|
test "bounded literal recognition never shadows grammar or resource diagnostics" {
  for
    pattern in [
      "",
      "x",
      "^$",
      "𐐀.*",
      "\\p{Lu}+",
      "汉\\P{N}*",
      "x".repeat(64),
      "🙂".repeat(31) + ".+",
      "a".repeat(57) + "\\p{Nd}+",
    ] {
    assert_true(compile(pattern) is Simple(_), msg=pattern)
  }
  for
    pattern in [
      "a".repeat(65),
      "a".repeat(58) + "\\p{Nd}+",
      "😀".repeat(32) + ".*",
      ".",
      "?",
      ".*?",
      "x+.*",
      "[a].*",
      "x|z.*",
      "a\\..*",
      "x*.*",
      "(x)",
      "a{2}",
      "a\\\\p{L}*",
      "a\\p{Cs}+",
      "a\\P{zz}*",
      "a\\p{L}++",
      "x\\p{L}",
      "x\\p{L}.+",
      "a\\P{L}.*",
      "x\\p{L}\u{0}+",
      "(a{1000}){1000}",
    ] {
    assert_true(literal_tail(pattern) is None, msg=pattern)
  }
}
