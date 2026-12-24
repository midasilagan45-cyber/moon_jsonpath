///|
test "4000 grouped Unicode pattern through the public JSONPath match and search builtins" {
  let b = StringBuilder()
  let depth = 4000
  for _ in 0..<depth {
    b.write_char('(')
  }
  b.write_string("🙂")
  for _ in 0..<depth {
    b.write_char(')')
  }
  let pattern = b.to_string()
  let data = Json::array([
    Json::string("🙂"),
    Json::string("a🙂b"),
    Json::string("abc"),
  ])
  assert_eq(@jsonpath.query_paths("$[?match(@, '" + pattern + "')]", data), [
    "$[0]",
  ])
  assert_eq(@jsonpath.query_paths("$[?search(@, '" + pattern + "')]", data), [
    "$[0]", "$[1]",
  ])
}
