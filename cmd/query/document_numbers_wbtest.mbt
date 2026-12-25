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
