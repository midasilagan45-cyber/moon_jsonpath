///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ordinary_paths")
  let registry = @jp.FuncRegistry::default()
  let mut calls = 0
  let mut exact = false
  registry.register(
    "marked",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(_) {
      calls += 1
      @jp.FuncValue::Logical(true)
    },
  )
  registry.register(
    "capture",
    [@jp.FuncType::NodesType],
    @jp.FuncType::LogicalType,
    fn(args) {
      calls += 1
      exact = match args[0] {
        @jp.FuncValue::Nodes(nodes) =>
          nodes.map(fn(n) { n.path.to_string() }) ==
          ["$['rows'][0]['hit']", "$['rows'][1]['hit']"] &&
          nodes.map(fn(n) { n.value }) == [Json::number(1), Json::number(2)]
        _ => false
      }
      @jp.FuncValue::Logical(exact)
    },
  )
  let simple = try! @json.parse("{\"items\":[{\"hit\":1},{\"hit\":2}]}")
  let (path, doc, expected, expected_calls, reps) = match name {
    "ordinary_paths" =>
      (
        "$.items[*].hit",
        simple,
        ["$['items'][0]['hit']", "$['items'][1]['hit']"],
        0,
        180000,
      )
    "deep_desc_single" => {
      let mut doc = Json::object({ "wanted": Json::number(42) })
      let b = StringBuilder()
      b.write_char('$')
      for _ in 0..<4000 {
        doc = Json::array([doc])
        b.write_string("[0]")
      }
      b.write_string("['wanted']")
      ("$..wanted", doc, [b.to_string()], 0, 200)
    }
    "filtered" => {
      let width = 1000
      let doc = Json::array(
        Array::makei(width, fn(i) {
          Json::object({ "hit": Json::number(i.to_double()) })
        }),
      )
      (
        "$[?marked(@.hit)].hit",
        doc,
        Array::makei(width, fn(i) { "$[\{i}]['hit']" }),
        width,
        250,
      )
    }
    "filter_arg_ordinary" => {
      let doc = try! @json.parse("[{\"rows\":[{\"hit\":1},{\"hit\":2}]}]")
      ("$[?capture(@.rows[*].hit)]", doc, ["$[0]"], 1, 150000)
    }
    _ => abort("unknown sustained fallback case")
  }
  let compiled = try! @jp.parse(path, registry~)
  calls = 0
  if compiled.eval_paths(doc, registry~) != expected || calls != expected_calls {
    abort("wrong full result or callback count")
  }
  let check = fn() {
    calls = 0
    exact = false
    let paths = compiled.eval_paths(doc, registry~)
    paths.length() == expected.length() &&
    paths[0] == expected[0] &&
    paths[paths.length() - 1] == expected[expected.length() - 1] &&
    calls == expected_calls &&
    (name != "filter_arg_ordinary" || exact)
  }
  let warmups = if reps > 10000 { 20000 } else { 15 }
  for _ in 0..<warmups {
    if !check() {
      abort("bad warmup")
    }
  }
  let t = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check() {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(t)
  if correct != reps {
    abort("bad timed result")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
