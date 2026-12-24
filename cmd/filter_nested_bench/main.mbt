///|
fn body(depth : Int32, left : String, leaf : String, right : String) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_string(left)
  }
  b.write_string(leaf)
  for _ in 0..<depth {
    b.write_string(right)
  }
  b.to_string()
}

///|
fn make_doc(depth : Int32) -> Json {
  let mut good = Json::object({ "score": Json::number(3) })
  let mut bad = Json::object({ "score": Json::number(9) })
  for _ in 0..<depth {
    good = Json::array([good])
    bad = Json::array([bad])
  }
  Json::object({ "limit": Json::number(7), "items": Json::array([good, bad]) })
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("nested_8")
  let registry = @jp.FuncRegistry::default()
  registry.register(
    "identity_value",
    [@jp.FuncType::ValueType],
    @jp.FuncType::ValueType,
    fn(args) { args[0] },
  )
  let (query, doc, reps, compiled_only, expected) = match name {
    "nested_8" =>
      (
        "$.items[?" + body(8, "@[?", "@.score < $.limit", "]") + "]",
        make_doc(8),
        2000,
        false,
        ["$['items'][0]"],
      )
    "nested_48" =>
      (
        "$.items[?" + body(48, "@[?", "@.score < $.limit", "]") + "]",
        make_doc(48),
        300,
        false,
        ["$['items'][0]"],
      )
    "nested_compiled_48" =>
      (
        "$.items[?" + body(48, "@[?", "@.score < $.limit", "]") + "]",
        make_doc(48),
        500,
        true,
        ["$['items'][0]"],
      )
    "nested_2000" =>
      (
        "$.items[?" + body(2000, "@[?", "@.score < $.limit", "]") + "]",
        make_doc(2000),
        10,
        false,
        ["$['items'][0]"],
      )
    "count_1200" =>
      (
        "$.items[?" +
        body(1200, "count(@[?", "@.score < $.limit", "]) > 0") +
        "]",
        make_doc(1200),
        10,
        false,
        ["$['items'][0]"],
      )
    "function_2000" =>
      (
        "$[?" + body(2000, "identity_value(", "@.a", ")") + " == 1]",
        try! @json.parse("[{\"a\":1},{\"a\":2},{}]"),
        10,
        false,
        ["$[0]"],
      )
    _ => abort("unknown nested filter benchmark")
  }
  let compiled = try! @jp.parse(query, registry~)
  let check = fn() {
    let q = if compiled_only {
      compiled
    } else {
      try! @jp.parse(query, registry~)
    }
    q.eval_paths(doc, registry~) == expected
  }
  if !check() {
    abort("incorrect result")
  }
  for _ in 0..<3 {
    if !check() {
      abort("incorrect warmup")
    }
  }
  let tick = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check() {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if correct != reps {
    abort("incorrect result count")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
