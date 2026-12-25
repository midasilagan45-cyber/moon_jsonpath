///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or(
    "deep_prefix_branch",
  )
  let depth = 3500
  let mut leaf = match name {
    "deep_singular" => Json::object({ "hit": Json::null() })
    "deep_prefix_many" =>
      Json::array(
        Array::makei(2000, fn(i) {
          if i == 0 {
            Json::object({ "hit": Json::null() })
          } else {
            Json::object({})
          }
        }),
      )
    "deep_prefix_absent" => Json::array([Json::object({})])
    _ => Json::array([Json::object({ "hit": Json::null() })])
  }
  let suffix = StringBuilder()
  for _ in 0..<depth {
    leaf = Json::array([leaf])
    suffix.write_string("[0]")
  }
  let subpath = suffix.to_string() +
    (if name == "deep_singular" { ".hit" } else { "[*].hit" })
  let pure = name == "pure_api_deep"
  let q = if pure { "$" + subpath } else { "$[?@" + subpath + "]" }
  let doc = if pure { leaf } else { Json::array([leaf]) }
  let expect = if name == "deep_prefix_absent" { [] } else { ["$[0]"] }
  let compiled = try! @jp.parse(q)
  let check = fn() {
    if pure {
      compiled.eval_values(doc) == [Json::null()]
    } else {
      compiled.eval_paths(doc) == expect
    }
  }
  for _ in 0..<10 {
    if !check() {
      abort("bad warmup")
    }
  }
  let reps = if name == "pure_api_deep" { 150 } else { 100 }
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
