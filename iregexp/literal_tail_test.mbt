///|
// Parentheses preserve the meaning, while forcing the general parser and NFA.
test "literal tails agree with grouped expressions across both match modes" {
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  let samples = [
    "",
    "a",
    "aa",
    "aaa",
    "aaaa:",
    "bbaaz",
    "a\r\n",
    "\r",
    "\n",
    "\u{2028}",
    "é",
    "e\u{0301}",
    "a42",
    "中",
    "中文7",
    "𐐀𐐀",
    "🙂",
    "🙂🙂",
    "🙂🙂!",
    "🙂a",
    "🙂🙂9",
    "aa३",
    "^$",
    "^$a",
    "\r:a",
    "a\n",
    "\n\n",
    "a".repeat(68),
    high,
    low,
    high + "a",
    "a" + low,
    high + low,
    high + high + low,
  ]
  for
    prefix in [
      "",
      "a",
      "aa",
      "🙂",
      "中",
      "𐐀",
      "^$",
      "\r:",
      "a".repeat(62),
    ] {
    for
      tail in [
        "", ".*", ".+", "\\p{L}*", "\\p{N}+", "\\p{Lu}+", "\\p{Nd}*", "\\P{L}+",
        "\\P{M}*", "\\p{Lo}+", "\\p{So}+", "\\p{C}+",
      ] {
      let pattern = prefix + tail
      let regex = @iregexp.compile(pattern)
      let grouped = @iregexp.compile("(" + pattern + ")")
      for text in samples {
        let whole = grouped.full_match(text)
        let part = grouped.search(text)
        assert_eq(regex.full_match(text), whole)
        assert_eq(regex.search(text), part)
        assert_eq(@iregexp.full_match(pattern, text), whole)
        assert_eq(@iregexp.search(pattern, text), part)
      }
    }
  }
}

///|
test "a rejected first suffix must not hide an overlapping valid search" {
  assert_true(@iregexp.search("aa\\p{N}+", "aaa7"))
  assert_false(@iregexp.full_match("aa\\p{N}+", "aaa7"))
  assert_true(@iregexp.search("🙂🙂\\p{N}+", "🙂🙂🙂7"))
  assert_false(@iregexp.search("a.+", "a\ra\n"))
  assert_true(@iregexp.search("\\p{Lu}+", "😀𐐀"))
  assert_true(@iregexp.full_match("\n.*", "\nx"))
  assert_false(@iregexp.full_match("\n.*", "\nx\n"))
  assert_true(@iregexp.full_match("汉\\P{L}+", "汉𐒡"))
  assert_false(@iregexp.full_match("汉\\P{L}+", "汉𐐀"))
  assert_true(@iregexp.full_match("^$.*", "^$中文"))
  assert_false(@iregexp.full_match("^$.*", "中文"))
}

///|
test "escapes, alternatives, quantifiers and errors keep their parser behavior" {
  for
    pattern in [
      "x|z.*", "x?.*", "x+.*", "x{2}.*", "(x).*", "[x].*", "x\\..*", "x\\.\\*", "\\\\abc",
      "a.*b", "\\p{N}", "x|", "[a-z]+", "x.*.*", "x\\p{L}{0}", "x.+$", ".*x.*", "a{0}.*",
    ] {
    let re = @iregexp.compile(pattern)
    let grouped = @iregexp.compile("(" + pattern + ")")
    for input in ["", "x", "xx", "xy", "x.9", "x.*", "zoo", "123", "$", "a\nb"] {
      assert_eq(re.full_match(input), grouped.full_match(input))
      assert_eq(re.search(input), grouped.search(input))
    }
  }
  for
    pattern in [
      "x.*+", "x.**", "a\\p{Zz}+", "a\\P{Cs}*", "\\p{L", "\\p{}+", "\\.**", "x]\\p{L}+",
      "x).+", "x\\X.*", "x{.*", "*", "+", "aa\\p{L}++",
    ] {
    let expected = try {
      ignore(@iregexp.parse(pattern))
      None
    } catch {
      e => Some(e)
    }
    assert_true(expected is Some(_))
    let actual = try {
      ignore(@iregexp.compile(pattern))
      None
    } catch {
      e => Some(e)
    }
    assert_eq(actual, expected)
  }
}
