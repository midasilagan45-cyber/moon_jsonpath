///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ascii_lt")
  let rows = if name == "ordinary" { 4 } else { 20000 }
  let a = Json::string(if name == "ordinary" { "aa" } else { "alpha" })
  let b = Json::string(if name == "ordinary" { "bb" } else { "bravo" })
  let doc = Json::array(
    Array::makei(rows, fn(i) {
      if i % 2 == 0 {
        Json::object({ "a": a, "b": b })
      } else {
        Json::object({ "a": b, "b": a })
      }
    }),
  )
  let expected = Array::makei(rows / 2, fn(i) { "$[\{i*2}]" })
  let compiled = try! @jp.parse("$[?@.a < @.b]")
  let check = fn(full : Bool) {
    let nodes = compiled.eval(doc)
    if full {
      nodes.map(fn(n) { n.path.to_string() }) == expected
    } else {
      nodes.length() == expected.length() &&
      nodes[0].path.to_string() == expected[0] &&
      nodes[nodes.length() - 1].path.to_string() ==
      expected[expected.length() - 1]
    }
  }
  if !check(true) {
    abort("incorrect full path list")
  }
  let reps = if name == "ordinary" { 220000 } else { 80 }
  let warmups = if name == "ordinary" { 50000 } else { 12 }
  for _ in 0..<warmups {
    if !check(false) {
      abort("incorrect warmup")
    }
  }
  let t = @bench.monotonic_clock_start()
  let mut count = 0
  for _ in 0..<reps {
    if check(false) {
      count += 1
    }
  }
  let us = @bench.monotonic_clock_end(t)
  if count != reps {
    abort("incorrect timed path list")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{count} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
