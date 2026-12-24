///|
fn cache_entry_count(cache : RegexCache) -> Int32 {
  match cache.entries {
    Some(entries) => entries.length()
    None => 0
  }
}

///|
fn cache_recent_count(cache : RegexCache) -> Int32 {
  let mut count = 0
  if cache.recent is Some(slots) {
    for slot in slots {
      if slot is Some(_) {
        count += 1
      }
    }
  }
  count
}

///|
fn assert_cache_limits(cache : RegexCache) -> Unit raise Error {
  let mut sum = 0
  if cache.entries is Some(entries) {
    assert_true(entries.length() <= regex_cache_entry_limit)
    for key, entry in entries {
      assert_true(key.length() <= regex_cache_pattern_limit)
      assert_true(
        entry.state_bound >= 0 &&
        entry.state_bound.to_int64() <= regex_cache_entry_state_limit,
      )
      if entry.compiled is None {
        assert_eq(entry.state_bound, 0)
      }
      sum += entry.state_bound
      assert_true(cache.find_recent(key) is None)
    }
  }
  assert_eq(cache.reserved_states, sum)
  assert_true(sum <= regex_cache_state_limit)
  if cache.recent is Some(slots) {
    assert_eq(slots.length(), regex_cache_recent_limit)
    for slot in slots {
      if slot is Some(entry) {
        assert_true(entry.pattern.length() <= regex_cache_pattern_limit)
      }
    }
  }
  assert_true(cache_recent_count(cache) <= regex_cache_recent_limit)
}

///|
test "private cache is lazy, admits repeated patterns and separates full/search" {
  let cache = RegexCache::new()
  assert_true(cache.entries is None)
  assert_true(cache.recent is None)
  let first = cache.compiled_for("a+").unwrap()
  assert_true(first.full_match("aaa"))
  assert_false(first.full_match("xaa"))
  assert_eq(cache_entry_count(cache), 0)
  assert_eq(cache_recent_count(cache), 1)
  let admitted = cache.compiled_for("a+").unwrap()
  assert_true(admitted.search("xaa"))
  assert_false(admitted.full_match("xaa"))
  assert_eq(cache_entry_count(cache), 1)
  assert_eq(cache_recent_count(cache), 0)
  for _ in 0..<20 {
    assert_true(cache.compiled_for("a+").unwrap().full_match("a"))
    assert_false(cache.compiled_for("a+").unwrap().search("bbb"))
  }
  assert_cache_limits(cache)
  let other = RegexCache::new()
  assert_eq(cache_entry_count(other), 0)
  assert_eq(cache_recent_count(other), 0)
}

///|
test "negative cache is finite and only represents typed compile failure" {
  let cache = RegexCache::new()
  for p in ["[a-b-c]", "a{1001}", "(a{1000}){1000}", "\\p{NoSuchCategory}"] {
    assert_true(cache.compiled_for(p) is None)
    assert_true(cache.compiled_for(p) is None)
    assert_true(cache.compiled_for(p) is None)
    let entry = cache.entries.unwrap().get(p).unwrap()
    assert_true(entry.compiled is None)
    assert_eq(entry.state_bound, 0)
  }
  assert_eq(cache_entry_count(cache), 4)
  assert_eq(cache.reserved_states, 0)
  // Negative cache does not turn an adjacent valid pattern into a miss.
  assert_true(cache.compiled_for("a{0}").unwrap().full_match(""))
  assert_true(cache.compiled_for("a{0}").unwrap().search("nonempty"))
  assert_cache_limits(cache)
}

///|
test "large source and short large expanded regex are never retained" {
  let cache = RegexCache::new()
  let long = "a".repeat(regex_cache_pattern_limit + 1)
  assert_true(cache.compiled_for(long).unwrap().full_match(long))
  assert_true(cache.compiled_for(long).unwrap().full_match(long))
  assert_eq(cache_entry_count(cache), 0)
  assert_eq(cache_recent_count(cache), 0)
  let large = "(a{50}){100}"
  assert_true(regex_cache_state_bound(large) is None)
  for _ in 0..<3 {
    let compiled = cache.compiled_for(large).unwrap()
    assert_true(compiled.full_match("a".repeat(5000)))
    assert_false(compiled.full_match("a"))
  }
  assert_eq(cache_entry_count(cache), 0)
  assert_true(cache.find_recent(large) is Some((_, true)))
  assert_cache_limits(cache)
}

///|
test "probation and compiled FIFO entries remain capped under unique churn" {
  let cache = RegexCache::new()
  for i in 0..<100 {
    let p = "unique" + i.to_string()
    assert_true(cache.compiled_for(p).unwrap().full_match(p))
  }
  assert_eq(cache_entry_count(cache), 0)
  assert_eq(cache_recent_count(cache), regex_cache_recent_limit)
  assert_true(cache.find_recent("unique0") is None)
  for i in 0..<50 {
    let p = "hot" + i.to_string()
    assert_true(cache.compiled_for(p).unwrap().full_match(p))
    assert_true(cache.compiled_for(p).unwrap().full_match(p))
    assert_cache_limits(cache)
  }
  assert_eq(cache_entry_count(cache), regex_cache_entry_limit)
  assert_false(cache.entries.unwrap().contains("hot0"))
  assert_true(cache.entries.unwrap().contains("hot49"))
}

///|
test "state-weight eviction is applied before pattern count limit" {
  let cache = RegexCache::new()
  // Each valid repeated pattern has independent expanding copies and is
  // admitted only if its conservative individual bound fits.
  for i in 0..<20 {
    let p = "(ab){1000}x" + i.to_string()
    let weight = regex_cache_state_bound(p).unwrap()
    assert_true(weight > 6000)
    assert_true(cache.compiled_for(p) is Some(_))
    assert_true(cache.compiled_for(p) is Some(_))
    assert_cache_limits(cache)
  }
  assert_true(cache_entry_count(cache) < regex_cache_entry_limit)
  assert_true(cache.reserved_states <= regex_cache_state_limit)
  assert_false(cache.entries.unwrap().contains("(ab){1000}x0"))
  assert_true(cache.entries.unwrap().contains("(ab){1000}x19"))
}

///|
test "conservative state estimates account for known Thompson counts" {
  for
    (p, count) in [
      ("", 1),
      ("a", 2),
      ("a|b", 6),
      ("(a|b){1,3}", 22),
      ("(a|b){2,}", 20),
      ("a{1000}", 2000),
      ("(ab){1000}", 4000),
      ("((a{1000}){1000}){0}", 1),
      ("[a-zA-Z]", 2),
      ("\\p{Lo}", 2),
    ] {
    let bound = regex_cache_state_bound(p).unwrap()
    assert_true(bound >= count, msg=p)
  }
  assert_true(regex_cache_state_bound("(a{100}){1000}") is None)
  assert_true(regex_cache_state_bound("(a{1000}){1000}") is None)
}

///|
test "maximum compiler-state pattern remains usable but is not retained" {
  let cache = RegexCache::new()
  // The independently verified compiler policy admits exactly 200,000
  // states here. Cache retention has a deliberately much smaller bound.
  let pattern = "(a{100}){1000}"
  for _ in 0..<2 {
    assert_true(cache.compiled_for(pattern) is Some(_))
  }
  assert_eq(cache_entry_count(cache), 0)
  assert_true(cache.find_recent(pattern) is Some((_, true)))
  assert_eq(cache.reserved_states, 0)
  assert_cache_limits(cache)
}

///|
test "source length boundary and huge malformed patterns cannot grow retention" {
  let cache = RegexCache::new()
  let exact = "a".repeat(regex_cache_pattern_limit)
  assert_true(cache.compiled_for(exact) is Some(_))
  assert_true(cache.compiled_for(exact) is Some(_))
  assert_true(cache.entries.unwrap().contains(exact))
  let longer = exact + "a"
  let invalid = "[" + longer
  for _ in 0..<3 {
    assert_true(cache.compiled_for(longer) is Some(_))
    assert_true(cache.compiled_for(invalid) is None)
  }
  assert_eq(cache_entry_count(cache), 1)
  assert_true(cache.find_recent(longer) is None)
  assert_true(cache.find_recent(invalid) is None)
  assert_cache_limits(cache)
}
