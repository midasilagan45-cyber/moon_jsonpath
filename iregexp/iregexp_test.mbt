///|
test "iregexp literals and alternation" {
  inspect(@iregexp.full_match("abc", "abc"), content="true")
  inspect(@iregexp.full_match("abc", "abcd"), content="false")
  inspect(@iregexp.full_match("cat|dog", "dog"), content="true")
  inspect(@iregexp.full_match("cat|dog", "bird"), content="false")
  inspect(@iregexp.search("cat|dog", "my dog ran"), content="true")
}

///|
test "iregexp dot excludes CR and LF per RFC 9485" {
  inspect(@iregexp.full_match("a.b", "axb"), content="true")
  inspect(@iregexp.full_match("a.b", "a b"), content="true")
  inspect(@iregexp.full_match("a.b", "a\nb"), content="false")
  inspect(@iregexp.full_match("a.b", "a\rb"), content="false")
}

///|
test "iregexp quantifiers and ranges" {
  inspect(@iregexp.full_match("a?", ""), content="true")
  inspect(@iregexp.full_match("a?", "a"), content="true")
  inspect(@iregexp.full_match("a?", "aa"), content="false")
  inspect(
    @iregexp.full_match("[0-9]{4}-[0-9]{2}-[0-9]{2}", "2026-12-24"),
    content="true",
  )
  inspect(
    @iregexp.full_match("[0-9]{4}-[0-9]{2}-[0-9]{2}", "26-12-24"),
    content="false",
  )
  inspect(@iregexp.full_match("a{2,4}", "a"), content="false")
  inspect(@iregexp.full_match("a{2,4}", "aaa"), content="true")
  inspect(@iregexp.full_match("a{2,4}", "aaaaa"), content="false")
  inspect(@iregexp.full_match("a{2,}", "aaaaaa"), content="true")
}

///|
test "iregexp character classes and negation" {
  inspect(@iregexp.full_match("[^0-9]+", "hello"), content="true")
  inspect(@iregexp.full_match("[^0-9]+", "hello3"), content="false")
  inspect(@iregexp.full_match("[a-zA-Z0-9_-]+", "moon_bit-10"), content="true")
}

///|
test "iregexp unicode categories" {
  inspect(@iregexp.full_match("\\p{Lu}\\p{Ll}+", "Moonbit"), content="true")
  inspect(@iregexp.full_match("\\p{Lu}\\p{Ll}+", "moonbit"), content="false")
  inspect(@iregexp.full_match("\\p{Nd}+", "2026"), content="true")
  inspect(@iregexp.full_match("\\p{Lo}+", "黑客松"), content="true")
  inspect(@iregexp.full_match("\\P{Nd}+", "abc"), content="true")
  inspect(@iregexp.full_match("\\P{Nd}+", "ab3"), content="false")
}

///|
test "iregexp Thompson NFA resists ReDoS" {
  // Classic catastrophic backtracking input: (a+)+b against 30 'a's
  inspect(
    @iregexp.full_match("(a+)+b", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    content="false",
  )
  inspect(
    @iregexp.full_match("(a+)+b", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaab"),
    content="true",
  )
}

///|
test "iregexp rejects invalid patterns" {
  inspect(
    (Ok(@iregexp.compile("[z-a]")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  inspect(
    (Ok(@iregexp.compile("(abc")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  inspect(
    (Ok(@iregexp.compile("\\p{Invalid}")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  inspect(
    (Ok(@iregexp.compile("a{5,2}")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
}

///|
test "Unicode general categories work across planes and scripts" {
  for
    sample in [
      ("Lo", "क"),
      ("Mc", "ा"),
      ("Nd", "𝟎"),
      ("Lu", "𐐀"),
      ("Ll", "𐐨"),
      ("Sm", "∯"),
      ("So", "🪿"),
      ("Co", "\u{F0000}"),
      ("Mn", "\u{1E944}"),
      ("Cn", "\u{0378}"),
      ("Cn", "\u{10FFFF}"),
    ] {
    let (cat, value) = sample
    let part = "\\p{" + cat + "}"
    assert_true(@iregexp.full_match(part, value))
    assert_false(@iregexp.full_match("\\P{" + cat + "}", value))
    assert_true(@iregexp.full_match("[" + part + "]", value))
  }
  assert_true(@iregexp.full_match("\\p{L}\\p{M}", "का"))
  assert_false(@iregexp.full_match("\\p{L}", "𝟎"))
  assert_false(@iregexp.is_valid_category("Cs"))
}

///|
test "streaming search agrees with independent substring enumeration" {
  // Enumerate every word up to three scalar values and every possible span.
  let words = [""]
  let mut frontier = [""]
  for _ in 0..<3 {
    let next : Array[String] = []
    for word in frontier {
      for c in ["a", "b", "🙂", "\n"] {
        let w = word + c
        next.push(w)
        words.push(w)
      }
    }
    frontier = next
  }
  for
    pattern in [
      "", "ab", "ba?", "a|🙂", "(ab|b)*a", "a.b", "b{2,3}", "[^a]+", "\\p{So}b",
      "(|a)b",
    ] {
    let re = @iregexp.compile(pattern)
    for word in words {
      let chars = word.to_array()
      let mut found = re.full_match("")
      for lo in 0..<chars.length() {
        let buf = StringBuilder()
        for hi in lo..<chars.length() {
          buf.write_char(chars[hi])
          if re.full_match(buf.to_string()) {
            found = true
          }
        }
      }
      assert_eq(re.search(word), found)
    }
  }
}
