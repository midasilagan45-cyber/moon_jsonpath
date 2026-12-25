///|
test "document repair candidate preflight is bounded and conservative" {
  assert_false(source_may_need_number_repair("0.01e100001"[:]))
  let ordinary = "[" + "1,2,3,4,5,6,7,8,9,0,".repeat(7000) + "0]"
  assert_false(source_may_need_number_repair(ordinary[:]))
  for shift in [0, 1, 4095, 4096, 4097, 8191] {
    let text = " ".repeat(shift) + "0." + "0".repeat(100001) + "1e100002"
    assert_true(source_may_need_number_repair(text[:]))
    assert_true(
      number_has_clipped_exponent("0." + "0".repeat(100001) + "1e100002"),
    )
  }
  let long = "0." + "0".repeat(100000) + "1"
  assert_false(number_has_clipped_exponent(long + "e100000"))
  assert_true(number_has_clipped_exponent(long + "E+000100001"))
  assert_true(number_has_clipped_exponent(long + "e-100001"))
  assert_false(number_has_clipped_exponent(long))
  assert_false(number_has_clipped_exponent("0.01e999999999999999"))
}

///|
test "document repair retains lexical repr and corrects root and nested fields" {
  let positive = "0." + "0".repeat(100000) + "1e100001"
  let negative = "-0." + "0".repeat(100000) + "125E+100003"
  guard parse_cli_document(positive[:]) is Ok(Json::Number(one, repr~)) else {
    fail("valid root number was not decoded")
  }
  assert_eq(one, 1.0)
  assert_eq(repr, Some(positive))
  let text = "{\"z\":" +
    positive +
    ",\"a\":" +
    negative +
    ",\"b\":[" +
    positive +
    ",{\"k\":" +
    negative +
    "}],\"s\":\"0.0001e100001\"}"
  guard parse_cli_document(text[:]) is Ok(doc) else {
    fail("valid nested document was not decoded")
  }
  assert_eq(doc.stringify(), text)
  assert_eq(@jp.query_paths("$[?@==1]", doc), ["$['z']"])
  assert_eq(@jp.query_paths("$.b[?@==1]", doc), ["$['b'][0]"])
  assert_eq(@jp.query_paths("$.b[?@.k==-125]", doc), ["$['b'][1]"])
  assert_eq(@jp.query_paths("$[?@==-125]", doc), ["$['a']"])
}

///|
test "document repair does not hide original syntax and duplicate-key errors" {
  let n = "0." + "0".repeat(100000) + "1e100001"
  for text in ["{\"k\":" + n + ",\"\\u006b\":1}", "{\"k\":" + n + "e}"] {
    guard parse_cli_document(text[:]) is Err(e) else {
      fail("invalid JSON accepted")
    }
    assert_eq(e.code, 4)
  }
}

///|
test "digit-only and exponent-lookalike strings are excluded without masking later numbers" {
  let digits = "8".repeat(100000)
  let n1 = "0." + "0".repeat(100001) + "1E+100002"
  let n2 = "-0." + "0".repeat(100000) + "125e+100003"
  assert_false(source_may_need_number_repair(("\"" + digits + "\"")[:]))
  assert_false(source_may_need_number_repair(("\"" + digits + "E100000\"")[:]))
  // Both signs are part of the valid grammar. A long negative explicit
  // exponent can cancel a huge integer coefficient.
  let reverse = "1" + "0".repeat(100001) + "E-100001"
  assert_true(source_may_need_number_repair(reverse[:]))
  for padding in [0, 1, 4095, 4096, 4097, 8191] {
    let text = "{\"blob\":\"" +
      digits +
      "\",\"p\":\"" +
      "x".repeat(padding) +
      "\",\"rows\":[{\"n\":" +
      n1 +
      "},{\"n\":" +
      n2 +
      "},{\"n\":" +
      reverse +
      "}],\"escaped\":\"\\\"12.e+-001\"}"
    assert_true(source_may_need_number_repair(text[:]))
    guard parse_cli_document(text[:]) is Ok(doc) else {
      fail("valid document was rejected")
    }
    assert_eq(doc.stringify(), text)
    assert_eq(@jp.query_paths("$.rows[?@.n==1]", doc), [
      "$['rows'][0]", "$['rows'][2]",
    ])
    assert_eq(@jp.query_paths("$.rows[?@.n==-125]", doc), ["$['rows'][1]"])
  }
}

///|
test "rejected number-like spans are not rescanned and later token stays discoverable" {
  // Very long digit/punctuation lookalike maximal spans in a JSON string.
  // No trailing explicit exponent above the cap, so this is not a
  // potentially repairable document number.
  let span = ("7".repeat(7000) + ".e+-").repeat(24) + "123"
  let text = "{\"str\":" + Json::string(span).stringify() + "}"
  assert_false(source_may_need_number_repair(text[:]))
  let actual = "0." + "0".repeat(100000) + "1e100001"
  let following = text[:text.length() - 1].to_owned() +
    ",\"actual\":" +
    actual +
    "}"
  assert_true(source_may_need_number_repair(following[:]))
  guard parse_cli_document(following[:]) is Ok(doc) else {
    fail("valid document was rejected")
  }
  assert_eq(@jp.query_paths("$[?@==1]", doc), ["$['actual']"])
  assert_eq(doc.stringify(), following)
}
