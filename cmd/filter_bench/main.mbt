///|
fn wrapped(
  depth : Int32,
  left : String,
  expression : String,
  right : String,
) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_string(left)
  }
  b.write_string(expression)
  for _ in 0..<depth {
    b.write_string(right)
  }
  b.to_string()
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ordinary")
  let data = try! @json.parse(
    "[{\"a\":1,\"b\":null},{\"a\":2},{\"b\":false},{}]",
  )
  let (query, expected, reps, compiled_only) = match name {
    "ordinary" =>
      ("$[?(@.a == 1 || @.b) && !@.missing]", ["$[0]", "$[2]"], 10000, false)
    "simple_compiled" => ("$[?@.a == 1]", ["$[0]"], 30000, true)
    "mixed_compiled" =>
      ("$[?(@.a == 1 || @.b) && !@.missing]", ["$[0]", "$[2]"], 20000, true)
    "moderate_groups" =>
      (
        "$[?" + wrapped(300, "(", "@.a", ")") + "]",
        ["$[0]", "$[1]"],
        200,
        false,
      )
    "moderate_not" =>
      (
        "$[?" + wrapped(300, "!(", "@.a", ")") + "]",
        ["$[0]", "$[1]"],
        200,
        false,
      )
    "deep_groups" =>
      (
        "$[?" + wrapped(4000, "(", "@.a", ")") + "]",
        ["$[0]", "$[1]"],
        30,
        false,
      )
    "deep_not" =>
      (
        "$[?" + wrapped(4000, "!(", "@.a", ")") + "]",
        ["$[0]", "$[1]"],
        30,
        false,
      )
    "deep_and" =>
      ("$[?" + wrapped(4000, "(", "@.a", " && @.b)") + "]", ["$[0]"], 15, false)
    "flat_and" =>
      ("$[?" + wrapped(4000, "", "@.a", " && @.b") + "]", ["$[0]"], 20, false)
    _ => abort("unknown filter benchmark case")
  }
  let registry = @jp.FuncRegistry::default()
  let compiled = try! @jp.parse(query, registry~)
  let check = fn() {
    let q = if compiled_only {
      compiled
    } else {
      try! @jp.parse(query, registry~)
    }
    q.eval_paths(data, registry~) == expected
  }
  if !check() {
    abort("incorrect filter result")
  }
  // Warmup and input construction are outside the measured loop.
  for _ in 0..<3 {
    if !check() {
      abort("incorrect warmup")
    }
  }
  let tick = @bench.monotonic_clock_start()
  let mut count = 0
  for _ in 0..<reps {
    if check() {
      count += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if count != reps {
    abort("wrong result count")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{count} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
