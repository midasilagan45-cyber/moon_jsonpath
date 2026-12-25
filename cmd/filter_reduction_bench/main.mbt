///|
fn row_paths(rows : Int32, keep : (Int32) -> Bool) -> Array[String] {
  let paths : Array[String] = []
  for i in 0..<rows {
    if keep(i) {
      paths.push("$[\{i}]")
    }
  }
  paths
}

///|
fn wide_rows(rows : Int32, width : Int32, target : Int32) -> Json {
  Json::array(
    Array::makei(rows, fn(i) {
      Json::object({
        "a": Json::array(
          Array::makei(width, fn(j) {
            if j == target || target == -2 {
              Json::object({ "hit": Json::number((i + j).to_double()) })
            } else {
              Json::object({ "miss": Json::number(j.to_double()) })
            }
          }),
        ),
      })
    }),
  )
}

///|
fn forced_text(body : String) -> String {
  let p = StringBuilder()
  p.write_string("$[?")
  for _ in 0..<80 {
    p.write_string("ident(")
  }
  p.write_string(body)
  for _ in 0..<80 {
    p.write_char(')')
  }
  p.write_char(']')
  p.to_string()
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("simple_exists")
  let registry = @jp.FuncRegistry::default()
  let mut calls = 0
  let mut good = true
  registry.register(
    "logical",
    [@jp.FuncType::LogicalType],
    @jp.FuncType::LogicalType,
    fn(args) {
      calls += 1
      good = good && args[0] == @jp.FuncValue::Logical(true)
      @jp.FuncValue::Logical(true)
    },
  )
  registry.register(
    "ident",
    [@jp.FuncType::LogicalType],
    @jp.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  registry.register(
    "convert",
    [@jp.FuncType::NodesType],
    @jp.FuncType::LogicalType,
    fn(_) { @jp.FuncValue::Logical(true) },
  )
  registry.register(
    "mark",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      calls += 1
      good = good && args[0] is @jp.FuncValue::Value(Some(_))
      @jp.FuncValue::Logical(true)
    },
  )
  registry.register(
    "nodes_check",
    [@jp.FuncType::NodesType],
    @jp.FuncType::LogicalType,
    fn(args) {
      calls += 1
      if args[0] is @jp.FuncValue::Nodes(nodes) {
        good = good &&
          nodes.length() == 30 &&
          nodes[0].path.to_string() == "$['a'][0]['hit']" &&
          nodes[29].path.to_string() == "$['a'][29]['hit']"
      } else {
        good = false
      }
      @jp.FuncValue::Logical(true)
    },
  )
  let all = fn(n) { row_paths(n, fn(_) { true }) }
  let (path, doc, expected, reps, want_calls) = match name {
    "ordinary" =>
      (
        "$[?@.k]",
        try! @json.parse("[{\"k\":null},{},{\"k\":false}]"),
        ["$[0]", "$[2]"],
        70000,
        0,
      )
    "simple_exists" => {
      let rows = 20000
      (
        "$[?@.k]",
        Json::array(
          Array::makei(rows, fn(i) {
            if i % 2 == 0 {
              Json::object({ "k": Json::null() })
            } else {
              Json::object({})
            }
          }),
        ),
        row_paths(rows, fn(i) { i % 2 == 0 }),
        8,
        0,
      )
    }
    "simple_value" => {
      let rows = 18000
      (
        "$[?length(@.name) > 0]",
        Json::array(
          Array::makei(rows, fn(i) {
            if i % 2 == 0 {
              Json::object({ "name": Json::string("abc") })
            } else {
              Json::object({ "name": Json::string("") })
            }
          }),
        ),
        row_paths(rows, fn(i) { i % 2 == 0 }),
        8,
        0,
      )
    }
    "wide_early" => ("$[?@.a[*].hit]", wide_rows(100, 1000, 0), all(100), 6, 0)
    "wide_late" => ("$[?@.a[*].hit]", wide_rows(100, 1000, 999), all(100), 6, 0)
    "wide_absent" => ("$[?@.a[*].hit]", wide_rows(100, 1000, -1), [], 6, 0)
    "wide_all" => ("$[?@.a[*].hit]", wide_rows(80, 1000, -2), all(80), 6, 0)
    "desc_early" => {
      let mut chain = Json::object({ "miss": Json::number(0) })
      for _ in 0..<4000 {
        chain = Json::array([chain])
      }
      (
        "$[?@..hit]",
        Json::array([Json::object({ "hit": Json::null(), "deep": chain })]),
        ["$[0]"],
        80,
        0,
      )
    }
    "logical_arg" =>
      ("$[?logical(@.a[*].hit)]", wide_rows(100, 1000, -2), all(100), 6, 100)
    "value_override" =>
      ("$[?convert(@.a[*])]", wide_rows(100, 1000, -2), all(100), 6, 100)
    "forced" =>
      (
        forced_text("logical(@.a[*].hit)"),
        wide_rows(60, 500, -2),
        all(60),
        5,
        60,
      )
    "nested_callbacks" =>
      ("$[?@.a[?mark(@.hit)]]", wide_rows(1000, 4, -2), all(1000), 25, 4000)
    "nodes_callback" =>
      ("$[?nodes_check(@.a[*].hit)]", wide_rows(300, 30, -2), all(300), 30, 300)
    _ => abort("unknown filter reduction benchmark")
  }
  let compiled = try! @jp.parse(path, registry~)
  if name == "value_override" {
    registry.register(
      "convert",
      [@jp.FuncType::ValueType],
      @jp.FuncType::LogicalType,
      fn(args) {
        calls += 1
        good = good && args[0] == @jp.FuncValue::Value(None)
        @jp.FuncValue::Logical(true)
      },
    )
  }
  let check = fn(full : Bool) {
    calls = 0
    good = true
    let nodes = compiled.eval(doc, registry~)
    let correct = if full {
      nodes.map(fn(n) { n.path.to_string() }) == expected
    } else {
      nodes.length() == expected.length() &&
      (
        nodes.is_empty() ||
        (
          nodes[0].path.to_string() == expected[0] &&
          nodes[nodes.length() - 1].path.to_string() ==
          expected[expected.length() - 1]
        )
      )
    }
    correct && good && calls == want_calls
  }
  if !check(true) {
    abort("wrong full path list or callback")
  }
  let warmups = if name == "ordinary" { 10000 } else { 3 }
  for _ in 0..<warmups {
    if !check(false) {
      abort("bad warmup")
    }
  }
  let t = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check(false) {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(t)
  if correct != reps {
    abort("wrong timed result")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
