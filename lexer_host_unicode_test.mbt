///|
fn expect_host_lex_error(query : String, expected : Int32) -> Unit raise Error {
  let err = try {
    ignore(@jsonpath.parse(query))
    None
  } catch {
    e => Some(e)
  }
  assert_eq(
    err,
    Some(
      @jsonpath.JsonPathError::LexError(
        expected, "unpaired surrogate in string literal",
      ),
    ),
  )
}

///|
test "RFC 9535 raw isolated UTF16 code units in either quote are rejected at exact scalar offsets" {
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  assert_eq(high.code_units().length(), 1)
  assert_eq(low.code_units().length(), 1)
  for quote in ["'", "\""] {
    for
      prefix in ["", "plain", "🙂中文", "a".repeat(128), "🙂".repeat(64)] {
      for lone in [high, low] {
        let stem = "$[" + quote + prefix
        let expected = 3 + prefix.char_length()
        // Both delimiter/EOF positions and a continuation after the malformed
        // scalar matter; no raw UTF-8 encoding of these host units is needed.
        expect_host_lex_error(stem + lone + quote + "]", expected)
        expect_host_lex_error(stem + lone + "x" + quote + "]", expected)
        expect_host_lex_error(stem + lone, expected)
        expect_host_lex_error(stem + "\\n" + lone + quote + "]", expected + 2)
      }
    }
  }
}

///|
test "host-constructed adjacent valid surrogate pair remains a single scalar and later errors are exact" {
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  let joined = high + low
  assert_eq(joined, "🙂")
  let name = "a" + joined + "终"
  let doc : Json = Json::object(Map([(name, Json::number(7))]))
  assert_eq(@jsonpath.query_values("$['" + name + "']", doc), [Json::number(7)])
  assert_eq(@jsonpath.query_values("$." + name, doc), [Json::number(7)])
  expect_host_lex_error("$['" + joined + low + "']", 4)
  expect_host_lex_error("$[?@=='" + joined + high + "']", 8)
  let err = try {
    ignore(@jsonpath.parse("$." + joined + low))
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(@jsonpath.JsonPathError::LexError(pos, _)) else {
    fail("raw surrogate in shorthand accepted")
  }
  assert_eq(pos, 3)
}

///|
test "interleaved long Unicode runs and escape errors preserve old positions" {
  let raw = "a'\\u0000/".repeat(250) + "🙂".repeat(200)
  let path = "$[\"" + raw + "\\n\\\"z\"]"
  let expected = "a'\u0000/".repeat(250) + "🙂".repeat(200) + "\n\"z"
  let doc = Json::object(Map([(expected, Json::null())]))
  assert_eq(@jsonpath.query_first(path, doc), Some(Json::null()))
  let broken = "$[\"" + raw + "\\n\\uD83D\\u0041\"]"
  let err = try {
    ignore(@jsonpath.parse(broken))
    None
  } catch {
    e => Some(e)
  }
  assert_eq(
    err,
    Some(
      @jsonpath.JsonPathError::LexError(
        3 + raw.char_length() + 2,
        "invalid low surrogate in string literal",
      ),
    ),
  )
}
