///|
fn nested_arrays(rows : Int32, columns : Int32) -> Json {
  Json::array(
    Array::makei(rows, fn(i) {
      Json::array(
        Array::makei(columns, fn(j) {
          Json::number((i * columns + j).to_double())
        }),
      )
    }),
  )
}

///|
fn nested_paths(rows : Int32, columns : Int32) -> Array[String] {
  Array::makei(rows * columns, fn(i) { "$[\{i/columns}][\{i%columns}]" })
}

///|
fn verify_dense_paths(
  query : @jp.Query,
  doc : Json,
  expected : Array[String],
) -> Bool {
  query.eval(doc).map(fn(n) { n.path.to_string() }) == expected
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("dense_twostage")
  let (q, doc, expected, reps) = match name {
    "dense_twostage" =>
      ("$[*][*]", nested_arrays(500, 120), nested_paths(500, 120), 8)
    "dense_slice" =>
      (
        "$[*][::-1]",
        nested_arrays(500, 120),
        Array::makei(500 * 120, fn(i) { "$[\{i/120}][\{119-i%120}]" }),
        8,
      )
    "dense_desc" =>
      ("$..*..*", nested_arrays(1000, 40), nested_paths(1000, 40), 8)
    "dense_deep" => {
      let mut doc = Json::number(1)
      let p = StringBuilder()
      p.write_string("$[0]")
      let paths : Array[String] = []
      for _ in 0..<1200 {
        doc = Json::array([doc])
        p.write_string("[0]")
        paths.push(p.to_string())
      }
      // A chain of 1200 arrays has 1199 grandchildren selected by the second
      // wildcard. The final path must end at depth 1200, not 1201.
      ignore(paths.pop())
      ("$..*[*]", doc, paths, 5)
    }
    _ => abort("unknown density benchmark")
  }
  let parsed = try! @jp.parse(q)
  if !verify_dense_paths(parsed, doc, expected) {
    abort("wrong full dense paths")
  }
  let check = fn() {
    let nodes = parsed.eval(doc)
    nodes.length() == expected.length() &&
    nodes[0].path.to_string() == expected[0] &&
    nodes[nodes.length() - 1].path.to_string() ==
    expected[expected.length() - 1]
  }
  for _ in 0..<12 {
    if !check() {
      abort("bad warmup")
    }
  }
  let reps = reps * 4
  let tick = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check() {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if correct != reps {
    abort("bad result")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
