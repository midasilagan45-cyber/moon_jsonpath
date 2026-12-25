///|
fn main {
  let name = "nodes_sustained"
  let registry = @jp.FuncRegistry::default()
  let mut calls = 0
  let mut good = true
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
  let doc = Json::array(
    Array::makei(300, fn(i) {
      Json::object({
        "a": Json::array(
          Array::makei(30, fn(j) {
            Json::object({ "hit": Json::number((i + j).to_double()) })
          }),
        ),
      })
    }),
  )
  let compiled = try! @jp.parse("$[?nodes_check(@.a[*].hit)]", registry~)
  let expected = Array::makei(300, fn(i) { "$[\{i}]" })
  let check = fn(full : Bool) {
    calls = 0
    good = true
    let nodes = compiled.eval(doc, registry~)
    let correct = if full {
      nodes.map(fn(n) { n.path.to_string() }) == expected
    } else {
      nodes.length() == expected.length() &&
      nodes[0].path.to_string() == expected[0] &&
      nodes[nodes.length() - 1].path.to_string() ==
      expected[expected.length() - 1]
    }
    correct && good && calls == 300
  }
  if !check(true) {
    abort("wrong full path list")
  }
  for _ in 0..<24 {
    if !check(false) {
      abort("bad warmup")
    }
  }
  let reps = 240
  let t = @bench.monotonic_clock_start()
  let mut count = 0
  for _ in 0..<reps {
    if check(false) {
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
