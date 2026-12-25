///|
fn comparison_relation(a : Json, b : Json, order : Int32) -> Unit raise Error {
  let doc = Json::array([
    Json::object({ "a": a, "b": b }),
    Json::object({ "a": b, "b": a }),
    Json::object({ "a": a, "b": a }),
  ])
  let orders = [order, -order, 0]
  for op in ["==", "!=", "<", "<=", ">", ">="] {
    let expected : Array[String] = []
    for i in 0..<orders.length() {
      let r = orders[i]
      let good = match op {
        "==" => r == 0
        "!=" => r != 0
        "<" => r < 0
        "<=" => r <= 0
        ">" => r > 0
        _ => r >= 0
      }
      if good {
        expected.push("$[\{i}]")
      }
    }
    assert_eq(
      @jsonpath.query_paths("$[?@.a " + op + " @.b]", doc),
      expected,
      msg=op,
    )
  }
}

///|
test "RFC string ordering is lexicographic not length first for ASCII" {
  comparison_relation(Json::string("z"), Json::string("aa"), 1)
  comparison_relation(Json::string("ab"), Json::string("a"), 1)
  comparison_relation(Json::string("aab"), Json::string("b"), -1)
  comparison_relation(Json::string(""), Json::string("a"), -1)
}

///|
test "Unicode scalar ordering at equal UTF16 length across private-use and supplementary" {
  comparison_relation(Json::string("\u{E000}a"), Json::string("\u{10000}"), -1)
  comparison_relation(Json::string("a\u{10000}"), Json::string("a\u{E000}a"), 1)
  comparison_relation(Json::string("\u{FFFF}x"), Json::string("\u{10000}"), -1)
  comparison_relation(Json::string("😀"), Json::string("\u{E000}\u{E000}"), 1)
  comparison_relation(Json::string("\u{D7FF}z"), Json::string("\u{10FFFF}"), -1)
}

///|
test "supplementary scalar ordering within and across surrogate pair ranges" {
  comparison_relation(Json::string("\u{10000}"), Json::string("\u{10001}"), -1)
  comparison_relation(Json::string("\u{103FF}"), Json::string("\u{10400}"), -1)
  comparison_relation(
    Json::string("\u{10FFFE}"),
    Json::string("\u{10FFFF}"),
    -1,
  )
  comparison_relation(Json::string("🙂a"), Json::string("🙂b"), -1)
  comparison_relation(Json::string("🙂"), Json::string("🙂\u{0000}"), -1)
}

///|
test "lexical scalar ordering has no normalization or locale shortcut" {
  comparison_relation(Json::string("e\u{0301}"), Json::string("é"), -1)
  comparison_relation(Json::string("a😀"), Json::string("b"), -1)
  comparison_relation(Json::string("\u{0000}z"), Json::string("\u{0001}"), -1)
  comparison_relation(Json::string("中"), Json::string("文"), -1)
  comparison_relation(Json::string("A"), Json::string("a"), -1)
}

///|
test "length counts scalars rather than code units, graphemes or bytes" {
  let doc = Json::array([
    Json::string(""),
    Json::string("a"),
    Json::string("😀"),
    Json::string("e\u{0301}"),
    Json::string("👩‍👩‍👧‍👦"),
    Json::string("🇨🇳"),
    Json::string("\u{10FFFF}\u{0000}"),
    Json::array([Json::null(), Json::boolean(false)]),
    Json::object({ "😀": Json::null() }),
    Json::null(),
  ])
  assert_eq(@jsonpath.query_paths("$[?length(@) == 0]", doc), ["$[0]"])
  assert_eq(@jsonpath.query_paths("$[?length(@) == 1]", doc), [
    "$[1]", "$[2]", "$[8]",
  ])
  assert_eq(@jsonpath.query_paths("$[?length(@) == 2]", doc), [
    "$[3]", "$[5]", "$[6]", "$[7]",
  ])
  assert_eq(@jsonpath.query_paths("$[?length(@) == 7]", doc), ["$[4]"])
  assert_eq(@jsonpath.query_paths("$[?length(@) == @.absent]", doc), ["$[9]"])
}

///|
test "numeric, mixed, absent and null comparisons preserve partial ordering" {
  comparison_relation(Json::number(-0.0), Json::number(0.0), 0)
  comparison_relation(Json::number(-1.5), Json::number(0.0), -1)
  comparison_relation(
    Json::number(9007199254740990.0),
    Json::number(9007199254740991.0),
    -1,
  )
  let doc = @json.parse(
    "[{\"a\":null,\"b\":null},{},{\"a\":false,\"b\":false},{\"a\":0,\"b\":false},{\"a\":1,\"b\":\"1\"},{\"a\":null},{\"a\":[1],\"b\":[1]},{\"a\":{\"x\":1,\"y\":2},\"b\":{\"y\":2,\"x\":1}}]",
  )
  let equal = ["$[0]", "$[1]", "$[2]", "$[6]", "$[7]"]
  assert_eq(@jsonpath.query_paths("$[?@.a == @.b]", doc), equal)
  assert_eq(@jsonpath.query_paths("$[?@.a != @.b]", doc), [
    "$[3]", "$[4]", "$[5]",
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a <= @.b]", doc), equal)
  assert_eq(@jsonpath.query_paths("$[?@.a >= @.b]", doc), equal)
  assert_eq(@jsonpath.query_paths("$[?@.a < @.b]", doc), [])
  assert_eq(@jsonpath.query_paths("$[?@.a > @.b]", doc), [])
}

///|
test "deep mixed structural comparison keeps ordered array and unordered object semantics" {
  let mut a = Json::string("😀")
  let mut b = Json::string("😀")
  let mut different = Json::string("🙂")
  for i in 0..<3600 {
    if i % 2 == 0 {
      a = Json::array([a])
      b = Json::array([b])
      different = Json::array([different])
    } else {
      a = Json::object({ "k": a })
      b = Json::object({ "k": b })
      different = Json::object({ "k": different })
    }
  }
  let doc = Json::array([
    Json::object({ "a": a, "b": b }),
    Json::object({ "a": a, "b": different }),
  ])
  for op in ["==", "<=", ">="] {
    assert_eq(@jsonpath.query_paths("$[?@.a " + op + " @.b]", doc), ["$[0]"])
  }
  assert_eq(@jsonpath.query_paths("$[?@.a != @.b]", doc), ["$[1]"])
  for op in ["<", ">"] {
    assert_eq(@jsonpath.query_paths("$[?@.a " + op + " @.b]", doc), [])
  }
}

///|
test "wide structural comparison detects late mixed nested and key mismatches" {
  let a = Array::makei(4000, fn(i) { Json::number(i.to_double()) })
  let b = a.copy()
  let c = a.copy()
  a.push(
    Json::object({
      "x": Json::array([Json::null(), Json::boolean(false)]),
      "y": Json::number(2),
    }),
  )
  b.push(
    Json::object({
      "y": Json::number(2),
      "x": Json::array([Json::null(), Json::boolean(false)]),
    }),
  )
  c.push(
    Json::object({
      "y": Json::number(2),
      "x": Json::array([Json::boolean(false), Json::null()]),
    }),
  )
  let doc = Json::array([
    Json::object({ "a": Json::array(a), "b": Json::array(b) }),
    Json::object({ "a": Json::array(a), "b": Json::array(c) }),
    Json::object({
      "a": Json::object({ "x": Json::null() }),
      "b": Json::object({ "y": Json::null() }),
    }),
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a == @.b]", doc), ["$[0]"])
  assert_eq(@jsonpath.query_paths("$[?@.a != @.b]", doc), ["$[1]", "$[2]"])
}

///|
test "comparison operands evaluate left then right even for unordered or equal values" {
  let registry = @jsonpath.FuncRegistry::default()
  let trace : Array[String] = []
  registry.register(
    "emit",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::ValueType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(Json::String(s))) {
        trace.push(s)
      }
      args[0]
    },
  )
  let doc = Json::array([Json::null()])
  for op in ["==", "!=", "<", "<=", ">", ">="] {
    trace.clear()
    ignore(
      @jsonpath.query_paths(
        "$[?emit('left') " + op + " emit('right')]",
        doc,
        registry~,
      ),
    )
    assert_eq(trace, ["left", "right"])
  }
}
