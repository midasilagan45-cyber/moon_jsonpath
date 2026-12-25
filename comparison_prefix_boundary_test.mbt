///|
test "unequal UTF16 lengths never create a view ending inside a surrogate pair" {
  let p = "a".repeat(128)
  let doc = Json::array([
    Json::object({
      "a": Json::string(p + "\u{E000}"),
      "b": Json::string(p + "\u{10000}"),
    }),
    Json::object({
      "a": Json::string(p + "\u{FFFF}"),
      "b": Json::string(p + "😀"),
    }),
    Json::object({ "a": Json::string(p + "a😀"), "b": Json::string(p + "b") }),
    Json::object({
      "a": Json::string(p + "😀"),
      "b": Json::string(p + "\u{E000}"),
    }),
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a < @.b]", doc), [
    "$[0]", "$[1]", "$[2]",
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a > @.b]", doc), ["$[3]"])
}
