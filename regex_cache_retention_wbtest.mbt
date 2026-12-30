///|
fn independent_raw_pattern_cases() -> Array[(String, String, Bool, Bool)] {
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  let nul = String::from_array([(0).unsafe_to_char()])
  [
    ("", "", true, true),
    ("", "x", false, true),
    ("abc", "xabcx", false, true),
    ("policyScopeLongLiteral", "policyScopeLongLiteral", true, true),
    ("漢🙂é", "x漢🙂éy", false, true),
    (high + low, "🙂", true, true),
    ("a" + nul + "b", "a" + nul + "b", true, true),
    ("validPrefix" + high, "validPrefix", false, false),
    ("validPrefix" + low, "validPrefix", false, false),
    ("漢🙂" + high + "x", "漢🙂x", false, false),
    ("[a-b-c]", "a", false, false),
    ("[a-z]{1,3}:[a-z]+", "abc:ok", true, true),
    ("[a-z]{1,3}:[a-z]+", "tool:name", false, true),
    ("(red|blue)-[0-9]+", "red-xblue-1", false, true),
    ("(red|blue)-[0-9]+", "red-２", false, false),
    ("(ab|a)b", "ab", true, true),
    ("pay-[a-z]+", "pay-支付", false, false),
    ("[a-z]{1,3}a", "aa", true, true),
    ("[a-z]{2,1}", "ab", false, false),
    ("\\p{Lo}+", "中文", true, true),
    ("\\P{Lo}+", "中文", false, false),
    ("x".repeat(512), "x".repeat(512), true, true),
    ("x".repeat(513), "x".repeat(513), true, true),
    ("(a{50}){100}", "a", false, false),
  ]
}

///|
test "private cache across realistic sliced roots and exact Unicode raw keys" {
  let cache = RegexCache::new()
  for
    (pattern, text, expected_full, expected_search) in independent_raw_pattern_cases() {
    // Independent host sliced String, including invalid raw UTF16 units.
    let prefix = "source-document-metadata-".repeat(32)
    let backing = prefix + pattern + "suffix"
    let sliced = backing[prefix.length():prefix.length() + pattern.length()].to_owned()
    assert_eq(sliced.code_units(), pattern.code_units())
    for _ in 0..<3 {
      let compiled = cache.compiled_for(sliced)
      assert_eq(
        match compiled {
          Some(r) => r.full_match(text)
          None => false
        },
        expected_full,
      )
      assert_eq(
        match compiled {
          Some(r) => r.search(text)
          None => false
        },
        expected_search,
      )
      if cache.entries is Some(entries) {
        for k, _ in entries {
          if k == sliced {
            assert_eq(k.code_units(), pattern.code_units())
          }
        }
      }
      if cache.recent is Some(slots) {
        for entry in slots {
          if entry is Some(e) && e.pattern == sliced {
            assert_eq(e.pattern.code_units(), pattern.code_units())
          }
        }
      }
      assert_cache_limits(cache)
    }
  }
  let large = "(a{50}){100}"
  assert_true(cache.find_recent(large) is Some((_, true)))
  assert_false(cache.entries.unwrap().contains(large))
}

///|
test "reuse compiled match/search and registry with heterogeneous documents and dynamic invalid keys" {
  let registry = FuncRegistry::default()
  let qm = parse("$[?match(@.s,@.p)].id", registry~)
  let qs = parse("$[?search(@.s,@.p)].id", registry~)
  let cases = independent_raw_pattern_cases()
  for batch in 0..<8 {
    for i in 0..<cases.length() {
      let at = if batch % 2 == 0 { i } else { cases.length() - 1 - i }
      let (pat, text, full, search) = cases[at]
      let id = Json::number((batch * 100 + at).to_double())
      let root = Json::array([
        Json::object({
          "id": id,
          "s": Json::string(text),
          "p": Json::string(pat),
          "extra": Json::string("batch-" + batch.to_string()),
        }),
      ])
      for (q, accepted) in [(qm, full), (qs, search)] {
        let expected = if accepted { [id] } else { [] }
        let paths = if accepted { ["$[0]['id']"] } else { [] }
        assert_eq(q.eval_values(root, registry~), expected)
        assert_eq(q.eval_paths(root, registry~), paths)
        assert_eq(q.eval(root, registry~).map(fn(n) { n.value }), expected)
        assert_eq(q.eval_first(root, registry~), expected.get(0))
        assert_eq(q.eval_exists(root, registry~), accepted)
      }
    }
  }
}

///|
test "runtime registry override and mutable compiled AST preserve short circuit across batches" {
  let cached = FuncRegistry::default()
  let q = parse("$[?match(@.s,@.p) || search(@.s,@.p)].id", registry=cached)
  let q2 = parse("$[?search(@.s,@.p)].id", registry=cached)
  let replacement = FuncRegistry::default()
  let calls : Array[Json] = []
  replacement.register("match", [ValueType, ValueType], LogicalType, fn(args) {
    guard args[0] is Value(Some(value)) else { abort("callback arg") }
    calls.push(value)
    Logical(value == Json::string("override"))
  })
  let original = q.segments[0]
  for i in 0..<48 {
    let pattern = "tenantPolicyRule-" + i.to_string()
    let good = Json::number(i.to_double())
    let other = Json::number((-i - 1).to_double())
    let root = Json::array([
      Json::object({
        "id": good,
        "s": Json::string(pattern),
        "p": Json::string(pattern),
      }),
      Json::object({
        "id": other,
        "s": Json::string("override"),
        "p": Json::string("never"),
      }),
    ])
    q.segments[0] = original
    assert_eq(q.eval_values(root, registry=cached), [good])
    calls.clear()
    assert_eq(q.eval_values(root, registry=replacement), [good, other])
    assert_eq(calls, [Json::string(pattern), Json::string("override")])
    q.segments[0] = q2.segments[0]
    calls.clear()
    assert_eq(q.eval_values(root, registry=replacement), [good])
    assert_true(calls.is_empty())
    assert_eq(q.eval_values(root, registry=cached), [good])
  }
}

///|
test "owning the cache key preserves every UTF16 code unit, including raw host surrogates" {
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  let nul = String::from_array([(0).unsafe_to_char()])
  let raw = String::from_array(
    Array::makei(512, fn(i) {
      let units = [
        0, 0x41, 0xD800, 0xD83D, 0xDE42, 0xDFFF, 0xFFFF, 0x7FF, 0xE000,
      ]
      units[i % units.length()].unsafe_to_char()
    }),
  )
  for
    p in [
      "",
      "a",
      "123456789012",
      "1234567890123",
      "漢🙂é",
      high,
      low,
      high + low,
      low + high,
      nul + "a" + nul,
      raw,
      "z".repeat(512),
    ] {
    let detached = owned_regex_cache_key(p)
    assert_eq(detached.code_units(), p.code_units())
    assert_eq(detached, p)
  }
}
