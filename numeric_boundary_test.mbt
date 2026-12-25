///|
test "fractional long exponent cancellation preserves exact interoperable value" {
  let doc = Json::array([
    Json::number(1),
    Json::number(0.1),
    Json::number(10),
    Json::number(0),
  ])
  for n in [99998, 99999, 100000, 100001, 100012] {
    let literal = "0." + "0".repeat(n) + "1e" + (n + 1).to_string()
    assert_eq(
      @jsonpath.query_paths("$[?@==" + literal + "]", doc),
      ["$[0]"],
      msg="zero count \{n}",
    )
  }
}

///|
test "long exponent cancellation retains sign and significant fraction" {
  let doc = Json::array([
    Json::number(-1.25),
    Json::number(-0.125),
    Json::number(-12.5),
    Json::number(0),
  ])
  let n = 100004
  let literal = "-0." + "0".repeat(n) + "125e+" + (n + 1).to_string()
  assert_eq(@jsonpath.query_paths("$[?@==" + literal + "]", doc), ["$[0]"])
  assert_eq(@jsonpath.query_paths("$[?@<" + literal + "]", doc), ["$[2]"])
  assert_eq(@jsonpath.query_paths("$[?@>=" + literal + "]", doc), [
    "$[0]", "$[1]", "$[3]",
  ])
}

///|
test "huge integer coefficient cancellation preserves exact interoperable value" {
  let doc = Json::array([
    Json::number(2.5),
    Json::number(25),
    Json::number(0),
    Json::number(1),
  ])
  for n in [1000, 100001] {
    let literal = "25" + "0".repeat(n) + "e-" + (n + 1).to_string()
    assert_eq(
      @jsonpath.query_paths("$[?@==" + literal + "]", doc),
      ["$[0]"],
      msg="zero count \{n}",
    )
  }
}

///|
test "long exponent leading zeros and negative zero remain valid literals" {
  let doc = Json::array([
    Json::number(0),
    Json::number(10),
    Json::number(0.1),
    Json::number(1),
    Json::null(),
  ])
  let zeros = "0".repeat(100010)
  assert_eq(@jsonpath.query_paths("$[?@==1e+" + zeros + "1]", doc), ["$[1]"])
  assert_eq(@jsonpath.query_paths("$[?@==1E-" + zeros + "1]", doc), ["$[2]"])
  for literal in ["-0", "-0.0", "-0E-" + zeros + "1", "0e" + "9".repeat(5000)] {
    assert_eq(
      @jsonpath.query_paths("$[?@==" + literal + "]", doc),
      ["$[0]"],
      msg="zero literal",
    )
  }
}

///|
test "wide selector I-JSON range and numeric grammar stay syntactically distinct" {
  let doc = Json::array([Json::number(10), Json::number(20), Json::number(30)])
  for
    text in [
      "$[9007199254740991]", "$[-9007199254740991]", "$[922337203685477]", "$[-2147483649]",
    ] {
    assert_eq(@jsonpath.query_paths(text, doc), [])
  }
  assert_eq(@jsonpath.query_paths("$[::9007199254740991]", doc), ["$[0]"])
  assert_eq(@jsonpath.query_paths("$[::-9007199254740991]", doc), ["$[2]"])
  for
    text in [
      "$[9007199254740992]",
      "$[-9007199254740992]",
      "$[::9007199254740992]",
      "$[-0]",
      "$[0e0]",
      "$[1.0]",
      "$[0.0:]",
      "$[1e2:]",
      "$[+1]",
      "$[01]",
      "$[-01]",
      "$[1" + "0".repeat(20000) + "]",
    ] {
    let rejected = try {
      ignore(@jsonpath.parse(text))
      false
    } catch {
      _ => true
    }
    assert_true(rejected, msg="invalid selector")
  }
}

///|
test "malformed numeric literals keep scalar diagnostics independently of length" {
  let prefix = "$['😀'][?@ == "
  let digits = "1" + "0".repeat(12000)
  for
    (literal, pos, reason) in [
      (digits + "e+", 13 + digits.length() + 2, "expected digit in exponent"),
      (
        digits + ".",
        13 + digits.length() + 1,
        "expected digit after decimal point",
      ),
      ("01", 13, "leading zero in number literal"),
    ] {
    let actual = try {
      ignore(@jsonpath.parse(prefix + literal + "]"))
      None
    } catch {
      e => Some(e)
    }
    assert_eq(actual, Some(@jsonpath.JsonPathError::LexError(pos, reason)))
  }
}

///|
test "typed callback observes signed zero and binary64 policy on noninteroperable literals" {
  let registry = @jsonpath.FuncRegistry::default()
  registry.register(
    "negative_zero",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      @jsonpath.FuncValue::Logical(
        match args[0] {
          @jsonpath.FuncValue::Value(Some(Json::Number(d, ..))) =>
            d == 0.0 && (1.0 / d).is_neg_inf()
          _ => false
        },
      )
    },
  )
  registry.register(
    "positive_infinity",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      @jsonpath.FuncValue::Logical(
        match args[0] {
          @jsonpath.FuncValue::Value(Some(Json::Number(d, ..))) =>
            d.is_inf() && d > 0.0
          _ => false
        },
      )
    },
  )
  let doc = Json::array([Json::null()])
  let zeros = "0".repeat(42000)
  for
    literal in [
      "-0",
      "-0.0",
      "-0e0",
      "-0.0e" + "9".repeat(42000),
      "-1e-" + "9".repeat(42000),
      "-0." + zeros + "1",
    ] {
    assert_eq(
      @jsonpath.query_paths(
        "$[?negative_zero(" + literal + ")]",
        doc,
        registry~,
      ),
      ["$[0]"],
    )
  }
  // This infinity/underflow behavior is an existing binary64 policy for
  // non-interoperable numbers, not a required RFC 9535 result.
  for literal in ["1e400", "1e+" + "9".repeat(42000), "1" + zeros + "e0"] {
    assert_eq(
      @jsonpath.query_paths(
        "$[?positive_infinity(" + literal + ")]",
        doc,
        registry~,
      ),
      ["$[0]"],
    )
  }
}

///|
test "very long exact decimal retains correct binary64 rounding boundary" {
  let midpoint = "1.00000000000000011102230246251565404236316680908203125"
  let doc = Json::array([
    Json::number(1.0),
    Json::number(4607182418800017409L.reinterpret_as_double()),
  ])
  assert_eq(@jsonpath.query_paths("$[?@==" + midpoint + "e0]", doc), ["$[0]"])
  let near = midpoint + "0".repeat(42000) + "1e0"
  assert_eq(@jsonpath.query_paths("$[?@==" + near + "]", doc), ["$[1]"])
}
