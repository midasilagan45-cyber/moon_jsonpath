///|
test "twenty-thousand pure groups remain a two-state Unicode regex" {
  let b = StringBuilder()
  for _ in 0..<20000 {
    b.write_char('(')
  }
  b.write_string("🙂")
  for _ in 0..<20000 {
    b.write_char(')')
  }
  let re = @iregexp.compile(b.to_string())
  assert_true(re.full_match("🙂"))
  assert_false(re.full_match("🙂🙂"))
}

///|
test "eight-thousand real AST levels can be compiled and traversed" {
  let b = StringBuilder()
  let input = StringBuilder()
  let depth = 8000
  for _ in 0..<depth {
    b.write_char('(')
  }
  b.write_char('a')
  input.write_char('a')
  for _ in 0..<depth {
    b.write_string("b)")
    input.write_char('b')
  }
  let re = @iregexp.compile(b.to_string())
  assert_true(re.full_match(input.to_string()))
  assert_false(re.full_match("a"))
}
