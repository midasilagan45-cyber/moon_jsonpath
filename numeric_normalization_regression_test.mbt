///|
test "long exponent normalization preserves coefficient across original decimal point" {
  let zeros = "0".repeat(42000)
  let doc = Json::array([
    Json::number(12.5),
    Json::number(-12.5),
    Json::number(1.25),
    Json::number(1.0),
    Json::number(9007199254740991L.to_double()),
  ])
  for
    (literal, expected) in [
      ("12.5e+" + zeros + "0", "$[0]"),
      ("-12.5000E-" + zeros + "0", "$[1]"),
      ("1250.0" + zeros + "e-" + zeros + "3", "$[2]"),
      ("1" + "0".repeat(100001) + ".25e-100001", "$[3]"),
      ("9007199254740991e+" + zeros + "0", "$[4]"),
    ] {
    assert_eq(@jsonpath.query_paths("$[?@==" + literal + "]", doc), [expected])
  }
}

///|
test "normalized very long exponents retain binary64 rounding edge policy" {
  let zeros = "0".repeat(42000)
  let doc = Json::array([Json::null()])
  let registry = @jsonpath.FuncRegistry::default()
  let mut expected = 0L
  registry.register(
    "expected_bits",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      @jsonpath.FuncValue::Logical(
        match args[0] {
          @jsonpath.FuncValue::Value(Some(Json::Number(d, ..))) =>
            d.reinterpret_as_int64() == expected
          _ => false
        },
      )
    },
  )
  for
    (literal, bits) in [
      ("5e-" + zeros + "324", 1L),
      ("-5e-" + zeros + "324", -9223372036854775807L),
      ("2e-" + zeros + "324", 0L),
      ("3e-" + zeros + "324", 1L),
      ("1.7976931348623157e+" + zeros + "308", 9218868437227405311L),
      ("1.7976931348623159e+" + zeros + "308", 9218868437227405312L),
      ("1e+" + "9".repeat(42000), 9218868437227405312L),
      ("-1e-" + "9".repeat(42000), -9223372036854775808L),
    ] {
    expected = bits
    assert_eq(
      @jsonpath.query_paths(
        "$[?expected_bits(" + literal + ")]",
        doc,
        registry~,
      ),
      ["$[0]"],
    )
  }
}

///|
test "normalization must not truncate far sticky digit beyond exact halfway" {
  let midpoint = "1.00000000000000011102230246251565404236316680908203125"
  let zeros = "0".repeat(42000)
  let doc = Json::array([
    Json::number(1.0),
    Json::number(4607182418800017409L.reinterpret_as_double()),
  ])
  assert_eq(
    @jsonpath.query_paths(
      "$[?@==" + midpoint + zeros + "e+" + zeros + "0]",
      doc,
    ),
    ["$[0]"],
  )
  assert_eq(
    @jsonpath.query_paths(
      "$[?@==" + midpoint + zeros + "1e+" + zeros + "0]",
      doc,
    ),
    ["$[1]"],
  )
}
