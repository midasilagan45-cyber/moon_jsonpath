///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or(
    "filter_arg_deep",
  )
  let depth = 3500
  let leaf = Json::object({ "hit": Json::number(43) })
  let mut chain = leaf
  let tail = StringBuilder()
  tail.write_char('$')
  for _ in 0..<depth {
    chain = Json::array([chain])
    tail.write_string("[0]")
  }
  tail.write_string("['hit']")
  let doc = Json::array([chain])
  let registry = @jp.FuncRegistry::default()
  let mut calls = 0
  let mut exact = false
  let (input, body, expected, reps) = match name {
    "filter_arg_deep" | "filter_arg_forced" =>
      (doc, "capture(@..*.hit)", [tail.to_string()], 6)
    "filter_arg_ordinary" =>
      (
        try! @json.parse("[{\"rows\":[{\"hit\":43},{\"hit\":43}]}]"),
        "capture(@.rows[*].hit)",
        ["$['rows'][0]['hit']", "$['rows'][1]['hit']"],
        18000,
      )
    _ => abort("unknown filter subquery path benchmark")
  }
  registry.register(
    "capture",
    [@jp.FuncType::NodesType],
    @jp.FuncType::LogicalType,
    fn(args) {
      calls += 1
      if args[0] is @jp.FuncValue::Nodes(nodes) {
        exact = nodes.map(fn(n) { n.path.to_string() }) == expected &&
          nodes.map(fn(n) { n.value }) ==
          Array::make(expected.length(), Json::number(43))
      }
      @jp.FuncValue::Logical(exact)
    },
  )
  registry.register(
    "identity",
    [@jp.FuncType::LogicalType],
    @jp.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  let q = StringBuilder()
  q.write_string("$[?")
  if name == "filter_arg_forced" {
    for _ in 0..<80 {
      q.write_string("identity(")
    }
  }
  q.write_string(body)
  if name == "filter_arg_forced" {
    for _ in 0..<80 {
      q.write_char(')')
    }
  }
  q.write_char(']')
  let query = try! @jp.parse(q.to_string(), registry~)
  let check = fn() {
    calls = 0
    exact = false
    query.eval_paths(input, registry~) == ["$[0]"] && calls == 1 && exact
  }
  for _ in 0..<3 {
    if !check() {
      abort("wrong callback path, value, count or result")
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
