///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("deep_equal")
  let (q, doc, expected, reps, warmups) = match name {
    "deep_equal" => {
      let mut a = Json::number(42)
      let mut b = Json::number(42)
      for _ in 0..<3500 {
        a = Json::array([a])
        b = Json::array([b])
      }
      (
        "$[?@.a == @.b]",
        Json::array(
          Array::makei(40, fn(_) { Json::object({ "a": a, "b": b }) }),
        ),
        Array::makei(40, fn(i) { "$[\{i}]" }),
        120,
        20,
      )
    }
    "ascii_eq" => {
      let rows = 20000
      (
        "$[?@.a == @.b]",
        Json::array(
          Array::makei(rows, fn(i) {
            Json::object({
              "a": Json::string("alpha"),
              "b": Json::string(if i % 2 == 0 { "alpha" } else { "bravo" }),
            })
          }),
        ),
        Array::makei(rows / 2, fn(i) { "$[\{i*2}]" }),
        60,
        10,
      )
    }
    "length_ascii" => {
      let text = Json::string("a".repeat(10000))
      (
        "$[?length(@.a) == 10000]",
        Json::array(
          Array::makei(500, fn(_) {
            Json::object({ "a": text, "b": Json::null() })
          }),
        ),
        Array::makei(500, fn(i) { "$[\{i}]" }),
        40,
        10,
      )
    }
    _ => abort("unknown comparison guard")
  }
  let compiled = try! @jp.parse(q)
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
    abort("wrong full path result")
  }
  for _ in 0..<warmups {
    if !check(false) {
      abort("bad warmup")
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
    abort("wrong timed result")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{count} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
