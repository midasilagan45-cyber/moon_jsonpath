///|
test "filter strings compare by Unicode scalar value, not UTF-16 units" {
  let doc = Json::array([
    Json::string("\u{E000}"),
    Json::string("𐀀"),
    Json::string("𐀀a"),
  ])
  let chosen = @jsonpath.query_paths("$[?@ > '\u{E000}']", doc)
  assert_eq(chosen, ["$[1]", "$[2]"])
  assert_eq(@jsonpath.query_paths("$[?@ > '𐀀']", doc), ["$[2]"])
}

///|
test "exact-range wide slice arithmetic and index bounds" {
  let doc = @json.parse("[10,20,30]")
  assert_eq(
    @jsonpath.query_paths("$[0:9007199254740991:9007199254740991]", doc),
    ["$[0]"],
  )
  assert_eq(@jsonpath.query_paths("$[::-9007199254740991]", doc), ["$[2]"])
  assert_eq(@jsonpath.query_paths("$[4294967296]", doc), [])
  assert_eq(@jsonpath.query_paths("$[-4294967296]", doc), [])
  let rejected = try {
    ignore(@jsonpath.parse("$[9007199254740992]"))
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "space inside an existence query is allowed, not inside a singular comparison" {
  let doc = @json.parse("[{\"city\":\"Hefei\"}]")
  assert_eq(@jsonpath.query_paths("$[?@[ 'city' ]]", doc), ["$[0]"])
  for
    text in [
      "$[?@[ 'city' ] == 'Hefei']", "$[?'Hefei' == @['city' ]]", "$ .. city", "$ ",
    ] {
    let rejected = try {
      ignore(@jsonpath.parse(text))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}
