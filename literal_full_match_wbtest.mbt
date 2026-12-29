///|
test "short literal and optional dot-star agree with the independent NFA" {
  for
    prefix in [
      "",
      "^",
      "$",
      "汉字🙂",
      "x\n",
      "y\r",
      "a\u0000b",
      "a-9,",
      "q".repeat(62),
    ] {
    for suffix in ["", ".*"] {
      let pattern = prefix + suffix
      let re = @iregexp.compile("(" + pattern + ")")
      for tail in ["", "🙂", "\u2028\u2029", "a\nb", "\r", "\n", "尾"] {
        for input in [prefix + tail, tail + prefix, tail] {
          assert_eq(
            literal_full_match(pattern, input),
            Some(re.full_match(input)),
          )
        }
      }
    }
  }
}

///|
test "recognition rejects every metacharacter before considering the input" {
  for ch in "\\|.[](){}?*+" {
    let s = ch.to_string()
    for pattern in [s, "x" + s + "y", "x" + s + ".*"] {
      assert_true(literal_full_match(pattern, "y") is None)
    }
  }
  for
    (pattern, text) in [
      ("other|ok", "ok"),
      ("x?y", "y"),
      ("[a-c].*", "bm"),
      ("a\\.*", "a.."),
    ] {
    assert_true(literal_full_match(pattern, text) is None)
    assert_true(@iregexp.full_match(pattern, text))
  }
}

///|
test "each ASCII scalar in prefix position agrees with normal-char syntax" {
  for code in 0..<128 {
    let s = code.unsafe_to_char().to_string()
    let pattern = s + ".*"
    if "\\|.[](){}?*+".contains(s[:]) {
      assert_true(literal_full_match(pattern, s) is None)
    } else {
      let re = @iregexp.compile("(" + pattern + ")")
      for text in ["", s, s + "🙂", s + "\n", "ab"] {
        assert_eq(literal_full_match(pattern, text), Some(re.full_match(text)))
      }
    }
  }
}

///|
test "literal recognition falls back at the UTF-16 budget and on lone surrogates" {
  let short = "🙂".repeat(31)
  assert_eq(literal_full_match(short + ".*", short + "y"), Some(true))
  assert_true(literal_full_match(short + "a.*", short) is None)
  assert_eq(literal_full_match(short + "ab", short), Some(false))
  assert_true(literal_full_match(short + "abc", short) is None)
  for code in [0xD800, 0xDBFF, 0xDC00, 0xDFFF] {
    let lone = String::from_array([code.unsafe_to_char()])
    for bad in [lone, lone + ".*", "a" + lone + "b.*"] {
      assert_true(literal_full_match(bad, bad) is None)
    }
    // Use the reference matcher for non-scalar host inputs instead of
    // imposing extra semantics beyond the interoperable JSON domain.
    for pattern in [".*", "a.*", "a"] {
      let re = @iregexp.compile("(" + pattern + ")")
      for
        text in [lone, "a" + lone, "a" + lone + "\r", "a\n" + lone, lone + "\n"] {
        assert_eq(literal_full_match(pattern, text), Some(re.full_match(text)))
      }
    }
  }
}

///|
test "match still evaluates dynamic text, invalid patterns and registered overrides" {
  let rows = Json::array([
    Json::object({ "t": Json::string("^tag$"), "p": Json::string("^tag$") }),
    Json::object({ "t": Json::string("tag"), "p": Json::string("^tag$") }),
    Json::object({ "t": Json::string("tag雪"), "p": Json::string("tag.*") }),
    Json::object({ "t": Json::string("tag\n"), "p": Json::string("tag.*") }),
    Json::object({ "t": Json::string("tag"), "p": Json::string("bad|tag") }),
    Json::object({ "t": Json::string("bad"), "p": Json::string("bad|a{1001}") }),
  ])
  let registry = FuncRegistry::default()
  let expr = "$[?match(@.t,@.p)]"
  let q = prepare_values(expr, registry~)
  let expected = query_values("$[0,2,4]", rows)
  assert_eq(q.eval_values(rows), expected)
  assert_eq(query_paths(expr, rows), ["$[0]", "$[2]", "$[4]"])
  let mut calls = 0
  registry.register("match", [ValueType, ValueType], LogicalType, fn(_) {
    calls += 1
    Logical(false)
  })
  assert_eq(q.eval_values(rows), [])
  assert_eq(calls, 6)
  assert_eq(q.eval_values(rows, registry=FuncRegistry::default()), expected)
}
