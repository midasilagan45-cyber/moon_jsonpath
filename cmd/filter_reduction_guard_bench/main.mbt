///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or(
    "prior_deep_first",
  )
  let mut doc = Json::object({ "hit": Json::number(42) })
  let path = StringBuilder()
  path.write_char('$')
  for _ in 0..<2500 {
    doc = Json::array([doc])
    path.write_string("[0]")
  }
  path.write_string(".hit")
  let (q, input, reps, warmups) = if name == "prior_ordinary_exists" ||
    name == "prior_ordinary_first" {
    (
      "$.items[1].hit",
      try! @json.parse("{\"items\":[{}, {\"hit\":42}]}"),
      160000,
      20000,
    )
  } else if name == "prior_compiled_deep" {
    (path.to_string(), doc, 350, 20)
  } else {
    (path.to_string(), doc, 80, 10)
  }
  let compiled = try! @jp.parse(q)
  let check = fn() {
    match name {
      "prior_deep_first" | "prior_ordinary_first" =>
        (try! @jp.query_first(q, input)) == Some(Json::number(42))
      "prior_deep_exists" | "prior_ordinary_exists" => try! @jp.exists(q, input)
      "prior_compiled_deep" => compiled.eval_values(input) == [Json::number(42)]
      _ => abort("unknown prior API sustained guard")
    }
  }
  for _ in 0..<warmups {
    if !check() {
      abort("bad warmup")
    }
  }
  let t = @bench.monotonic_clock_start()
  let mut count = 0
  for _ in 0..<reps {
    if check() {
      count += 1
    }
  }
  let us = @bench.monotonic_clock_end(t)
  if count != reps {
    abort("bad result")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{count} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
