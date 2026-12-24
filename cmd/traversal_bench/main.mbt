///|
/// Deterministic benchmark documents. Generation, compilation, and process
/// startup are outside the reported elapsed query time.
fn chain(depth : Int32) -> Json {
  let mut value = Json::object({ "wanted": Json::number(42) })
  for i in 0..<depth {
    value = if i % 2 == 0 {
      Json::array([value])
    } else {
      Json::object({ "branch": value })
    }
  }
  value
}

///|
fn wide(count : Int32) -> Json {
  let items : Array[Json] = []
  for i in 0..<count {
    items.push(
      if i % 1000 == 0 {
        Json::object({ "wanted": Json::number(i.to_double()) })
      } else {
        Json::object({
          "nope": Json::array([Json::number(i.to_double()), Json::null()]),
        })
      },
    )
  }
  Json::array(items)
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("moderate")
  let (doc, path, expected, reps) = match name {
    "moderate" =>
      (
        Json::array(Array::makei(100, fn(_) { chain(30) })),
        "$..wanted",
        100,
        100,
      )
    "sparse" => (chain(1200), "$..wanted", 1, 30)
    "deep" => (chain(4000), "$..wanted", 1, 30)
    "wide" => (wide(12000), "$..wanted", 12, 20)
    "dense" => (wide(500), "$..*", 1998, 50)
    // Nontrivial recursive equality; neither side shares the other's nodes.
    "equal" =>
      (
        Json::array([Json::object({ "a": chain(1000), "b": chain(1000) })]),
        "$[?@.a == @.b]",
        1,
        50,
      )
    _ => abort("Unrecognized JSONPATH_BENCH_CASE")
  }
  let query = try! @jp.parse(path)
  let registry = @jp.FuncRegistry::default()
  // First validate expected count. This is not part of measured runtime.
  let count = query.eval(doc, registry~).length()
  if count != expected {
    abort("wrong result count: \{count}, expected \{expected}")
  }
  let tick = @bench.monotonic_clock_start()
  let mut actual = 0
  for _ in 0..<reps {
    actual += query.eval(doc, registry~).length()
  }
  let elapsed = @bench.monotonic_clock_end(tick)
  if actual != expected * reps {
    abort("result count changed")
  }
  println(
    "case=\{name} repeats=\{reps} expected=\{expected} total_us=\{elapsed} us_per_query=\{elapsed / reps.to_double()}",
  )
}
