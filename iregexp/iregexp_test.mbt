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
