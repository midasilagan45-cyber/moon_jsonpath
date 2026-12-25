///|
test "long equal blocks may end inside a surrogate pair without changing scalar order" {
  let p = "a".repeat(519)
  let q = "a".repeat(520)
  let doc = Json::array([
    Json::object({
      "a": Json::string(p + "😀"),
      "b": Json::string(p + "😁"),
    }),
    Json::object({
      "a": Json::string(q + "\u{E000}a"),
      "b": Json::string(q + "\u{10000}"),
    }),
    Json::object({
      "a": Json::string(p + "🙂"),
      "b": Json::string(p + "🙂x"),
    }),
    Json::object({
      "a": Json::string(p + "🙂x"),
      "b": Json::string(p + "🙂"),
    }),
    Json::object({
      "a": Json::string((p + "😀").repeat(3)),
      "b": Json::string((p + "😀").repeat(3)),
    }),
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a < @.b]", doc), [
    "$[0]", "$[1]", "$[2]",
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a <= @.b]", doc), [
    "$[0]", "$[1]", "$[2]", "$[4]",
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a > @.b]", doc), ["$[3]"])
}
