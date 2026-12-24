///|
fn repeat_text(s : String, count : Int32) -> String {
  let out = StringBuilder()
  for _ in 0..<count {
    out.write_string(s)
  }
  out.to_string()
}

///|
test "deep optional chain accepts empty without stack overflow" {
  let pattern = repeat_text("a?", 4000)
  assert_true(@iregexp.full_match(pattern, ""))
  assert_false(@iregexp.full_match(pattern, "b"))
  assert_true(@iregexp.search(pattern, "xyz"))
}

///|
test "epsilon cycles and repeated state closure keep matching semantics" {
  let re = @iregexp.compile("((|a)*)*b")
  for text in ["b", "ab", "aaaaab"] {
    assert_true(re.full_match(text))
    assert_true(re.search("x" + text + "y"))
  }
  for text in ["", "a", "aaaa", "c"] {
    assert_false(re.full_match(text))
    assert_false(re.search(text))
  }
  // Reuse one compiled regex through success, failure and success.
  assert_true(re.full_match("aab"))
  assert_false(re.full_match("acb"))
  assert_true(re.full_match("b"))
}

///|
test "character class permits a bare hyphen only at either edge" {
  for pattern in ["[-]", "[-a-z]", "[a-z-]", "[a\\-b]", "[\\p{L}-]", "[--]"] {
    assert_true(@iregexp.full_match(pattern, "-"), msg=pattern)
  }
  assert_true(@iregexp.full_match("[-a-z]", "m"))
  assert_false(@iregexp.full_match("[-a-z]", "4"))
  assert_true(@iregexp.full_match("[!-\\-]", "#"))
  assert_true(@iregexp.full_match("[!-\\-]", "-"))
  assert_false(@iregexp.full_match("[^a-z-]", "-"))
}

///|
test "reject misplaced unescaped hyphens and raw hyphen range endpoints" {
  for pattern in ["[a-b-c]", "[\\p{L}-z]", "[--z]", "[!--]", "[a-b--]"] {
    let rejected = try {
      ignore(@iregexp.parse(pattern))
      false
    } catch {
      _ => true
    }
    assert_true(rejected, msg=pattern)
  }
}

///|
test "nested repeat resource refusal is distinct from malformed quantifier" {
  // Finite syntax is valid; only expanded automaton budget is exceeded.
  let pattern = "(a{500}){500}"
  ignore(@iregexp.parse(pattern))
  let refused = try {
    ignore(@iregexp.compile(pattern))
    false
  } catch {
    @iregexp.RegexError::InvalidQuantifier(_, message) =>
      message.has_prefix("implementation resource limit:")
    _ => false
  }
  assert_true(refused)
  // Valid expression under budget and a zero-copy expression must still work.
  assert_true(@iregexp.full_match("(a{20}){20}", repeat_text("a", 400)))
  assert_false(@iregexp.full_match("(a{20}){20}", repeat_text("a", 399)))
  assert_true(@iregexp.full_match("((a{1000}){1000}){0}", ""))
}

///|
test "long epsilon chain never consumes host recursion stack" {
  // 12,000 optional copies compile to 48,000 states; below the documented
  // expanded budget. Empty acceptance must not depend on JS stack size.
  let pattern = repeat_text("a?", 12000)
  let compiled = @iregexp.compile(pattern)
  assert_true(compiled.full_match(""))
  assert_false(compiled.full_match("b"))
}

///|
test "left-associated wide alternation closure is stack safe" {
  let pattern = repeat_text("a|", 12000) + "z"
  let compiled = @iregexp.compile(pattern)
  assert_true(compiled.full_match("a"))
  assert_true(compiled.full_match("z"))
  assert_false(compiled.full_match("b"))
  assert_true(compiled.search("ybz"))
}
