///|
fn chain_doc(depth : Int32, leaf : Json) -> Json {
  let mut doc = leaf
  for _ in 0..<depth {
    doc = Json::array([doc])
  }
  doc
}

///|
fn chain_suffix(depth : Int32) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_string("[0]")
  }
  b.to_string()
}

///|
fn row_doc(width : Int32, depth : Int32, sparse : Bool) -> Json {
  Json::array(
    Array::makei(width, fn(i) {
      chain_doc(
        depth,
        if !sparse || i == width - 1 {
          Json::object({ "hit": Json::number(i.to_double()) })
        } else {
          Json::object({ "miss": Json::number(i.to_double()) })
        },
      )
    }),
  )
}

///|
fn rows_expected(width : Int32, depth : Int32, sparse : Bool) -> Array[String] {
  let tail = chain_suffix(depth) + "['hit']"
  if sparse {
    ["$[\{width-1}]" + tail]
  } else {
    Array::makei(width, fn(i) { "$[\{i}]" + tail })
  }
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ordinary")
  let registry = @jp.FuncRegistry::default()
  let mut calls = 0
  registry.register(
    "marked",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(_) {
      calls += 1
      @jp.FuncValue::Logical(true)
    },
  )
  let ordinary = try! @json.parse("{\"items\":[{\"hit\":1},{\"hit\":2}]}")
  let hit = Json::object({ "wanted": Json::number(42) })
  let (q, doc, expected, reps) = match name {
    "ordinary" => ("$.items[1].hit", ordinary, ["$['items'][1]['hit']"], 25000)
    "ordinary_union" =>
      (
        "$.items[1,0,1].hit",
        ordinary,
        ["$['items'][1]['hit']", "$['items'][0]['hit']", "$['items'][1]['hit']"],
        20000,
      )
    "ordinary_paths" =>
      (
        "$.items[*].hit",
        ordinary,
        ["$['items'][0]['hit']", "$['items'][1]['hit']"],
        18000,
      )
    "deep_singular" =>
      (
        "$" + chain_suffix(4000) + ".wanted",
        chain_doc(4000, hit),
        ["$" + chain_suffix(4000) + "['wanted']"],
        10,
      )
    "deep_desc_pruned" =>
      (
        "$..*.wanted",
        chain_doc(4000, hit),
        ["$" + chain_suffix(4000) + "['wanted']"],
        6,
      )
    "deep_desc_single" =>
      (
        "$..wanted",
        chain_doc(4000, hit),
        ["$" + chain_suffix(4000) + "['wanted']"],
        20,
      )
    "nested_wide" =>
      (
        "$[*]" + chain_suffix(35) + ".hit",
        row_doc(5000, 35, false),
        rows_expected(5000, 35, false),
        5,
      )
    "nested_sparse" =>
      (
        "$[*]" + chain_suffix(20) + ".hit",
        row_doc(10000, 20, true),
        rows_expected(10000, 20, true),
        5,
      )
    "wide_dense" =>
      ("$[*].hit", row_doc(30000, 0, false), rows_expected(30000, 0, false), 8)
    "wide_sparse" =>
      ("$[*].hit", row_doc(30000, 0, true), rows_expected(30000, 0, true), 12)
    "mixed_desc" =>
      (
        "$..[0,-1]..hit",
        row_doc(800, 10, false),
        // root first/last row, then each row descends through ten
        // singleton arrays (each child selected twice), with one hit each.
        [
          "$[0]" + chain_suffix(10) + "['hit']",
          "$[799]" + chain_suffix(10) + "['hit']",
        ] +
        Array::makei(800 * 20, fn(i) {
          "$[\{i/20}]" + chain_suffix(10) + "['hit']"
        }),
        5,
      )
    "filtered" =>
      (
        "$[?marked(@.hit)].hit",
        row_doc(1000, 0, false),
        rows_expected(1000, 0, false),
        30,
      )
    _ => abort("unknown path benchmark")
  }
  let query = try! @jp.parse(q, registry~)
  let full = query.eval(doc, registry~)
  if full.map(fn(node) { node.path.to_string() }) != expected {
    abort("wrong full ordered normalized path list")
  }
  let check = fn() {
    calls = 0
    if name == "ordinary_paths" {
      query.eval_paths(doc, registry~) == expected
    } else {
      let nodes = query.eval(doc, registry~)
      nodes.length() == expected.length() &&
      (
        nodes.is_empty() ||
        (
          nodes[0].path.to_string() == expected[0] &&
          nodes[nodes.length() - 1].path.to_string() ==
          expected[expected.length() - 1]
        )
      ) &&
      (name != "filtered" || calls == 1000)
    }
  }
  for _ in 0..<3 {
    if !check() {
      abort("bad warmup")
    }
  }
  let tick = @bench.monotonic_clock_start()
  let mut count = 0
  for _ in 0..<reps {
    if check() {
      count += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if count != reps {
    abort("bad timed count")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{count} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
