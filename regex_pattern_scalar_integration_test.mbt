///|
test "invalid dynamic host pattern is false in JSONPath match and search" {
  let lone = String::from_array([(0xD83D).unsafe_to_char()])
  let paired = lone + String::from_array([(0xDE42).unsafe_to_char()])
  let rows : Json = Json::array([
    Json::object({ "s": Json::string(lone), "p": Json::string(lone) }),
    Json::object({
      "s": Json::string("漢🙂"),
      "p": Json::string("漢" + paired),
    }),
  ])
  assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p)]", rows), ["$[1]"])
  assert_eq(@jsonpath.query_paths("$[?search(@.s,@.p)]", rows), ["$[1]"])
}
