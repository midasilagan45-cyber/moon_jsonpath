///|
test "normalized path leaves slash and Unicode intact but escapes apostrophe, backslash and C0" {
  let key = "🙂/'\\\u0000\b\t\n\u000b\f\r\u001f中"
  let expected = "$['🙂/\\'\\\\\\u0000\\b\\t\\n\\u000b\\f\\r\\u001f中']"
  let p = @jsonpath.NormalizedPath::root().push_name(key)
  let members : Map[String, Json] = Map([])
  members[key] = Json::boolean(false)
  let doc = Json::object(members)
  assert_eq(p.to_string(), expected)
  assert_eq(@jsonpath.query_paths(expected, doc), [expected])
  assert_eq(@jsonpath.query_values(expected, doc), [Json::boolean(false)])
}

///|
test "normalized path repeated escape runs retain exact boundaries and independent snapshots" {
  for
    n in [
      1, 2, 3, 15, 31, 32, 63, 64, 65, 127, 128, 129, 255, 256, 257, 512, 4097,
    ] {
    let name = "\u0004".repeat(n) +
      "🐋" +
      "\\".repeat(n) +
      "'".repeat(n) +
      "é"
    let expected = "$['" +
      "\\u0004".repeat(n) +
      "🐋" +
      "\\\\".repeat(n) +
      "\\'".repeat(n) +
      "é']"
    let p = @jsonpath.NormalizedPath::root().push_name(name)
    let members : Map[String, Json] = Map([])
    members[name] = Json::null()
    let doc = Json::object(members)
    assert_eq(p.to_string(), expected)
    assert_eq(@jsonpath.query_values(expected, doc), [Json::null()])
  }
}

///|
test "multiple paths with empty members and index zero preserve exact RFC spelling" {
  let doc = @json.parse("[{\"\":{\"x\":1}}, {\"\":{\"x\":2}}]")
  let paths = @jsonpath.query_paths("$[*][''].x", doc)
  assert_eq(paths, ["$[0]['']['x']", "$[1]['']['x']"])
  assert_eq(@jsonpath.query_values(paths[0], doc), [Json::number(1.0)])
  assert_eq(@jsonpath.query_values(paths[1], doc), [Json::number(2.0)])
}

///|
test "decimal boundaries keep ordinary indices and do not reinterpret manually constructed negatives" {
  let p = @jsonpath.NormalizedPath::root()
  for i in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 19, 99, 100, 2147483647, -1] {
    assert_eq(p.push_index(i).to_string(), "$[" + i.to_string() + "]")
  }
}

///|
// Preserving legacy host code units is a compatibility property, not an
// assertion that isolated surrogates constitute valid Unicode JSON strings.
test "normalized path host code-unit compatibility" {
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  assert_eq(high.length(), 1)
  assert_eq(high[0].to_int(), 55357)
  assert_eq(low.length(), 1)
  assert_eq(low[0].to_int(), 56898)
  for first in [high, low] {
    for second in [high, low] {
      let name = first + "'" + second + "\\" + high + low
      let expected = "$['" + first + "\\'" + second + "\\\\" + high + low + "']"
      let path = @jsonpath.NormalizedPath::root().push_name(name)
      let fields : Map[String, Json] = Map([])
      fields[name] = Json::null()
      assert_eq(path.to_string().code_units(), expected.code_units())
      let paths = @jsonpath.query_paths("$.*", Json::object(fields))
      assert_eq(paths.length(), 1)
      assert_eq(paths[0].code_units(), expected.code_units())
    }
  }
}
