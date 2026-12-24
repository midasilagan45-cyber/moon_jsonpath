///|
fn wide_doc(width : Int32, target : Int32) -> Json {
  Json::array(
    Array::makei(width, fn(i) {
      if i == target {
        Json::object({
          "hit": if i == 0 {
            Json::null()
          } else {
            Json::number(i.to_double())
          },
          "n": Json::number(i.to_double()),
        })
      } else {
        Json::object({ "n": Json::number(i.to_double()) })
      }
    }),
  )
}

///|
fn deep_doc(depth : Int32) -> Json {
  let mut doc = Json::object({ "wanted": Json::number(42) })
  for _ in 0..<depth {
    doc = Json::array([doc])
  }
  doc
}

///|
fn singular_query(depth : Int32) -> String {
  let b = StringBuilder()
  b.write_char('$')
  for _ in 0..<depth {
    b.write_string("[0]")
  }
  b.write_string(".wanted")
  b.to_string()
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ordinary")
  let width = 30000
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
  let simple = try! @json.parse("{\"items\":[{\"n\":1},{\"n\":2}]}")
  let (query, doc, mode, expected, reps) = match name {
    "ordinary" =>
      ("$.items[1].n", simple, "first", Some(Json::number(2)), 20000)
    "ordinary_exists" =>
      ("$.items[1].n", simple, "exists", Some(Json::number(2)), 20000)
    "wide_early" =>
      ("$[*].hit", wide_doc(width, 0), "first", Some(Json::null()), 8)
    "wide_exists_early" =>
      ("$[*].hit", wide_doc(width, 0), "exists", Some(Json::null()), 8)
    "wide_late" =>
      (
        "$[*].hit",
        wide_doc(width, width - 1),
        "first",
        Some(Json::number((width - 1).to_double())),
        8,
      )
    "wide_absent" => ("$[*].hit", wide_doc(width, -1), "exists", None, 8)
    "descendant_early" =>
      (
        "$..hit",
        Json::object({ "hit": Json::null(), "rows": wide_doc(width, -1) }),
        "first",
        Some(Json::null()),
        8,
      )
    "deep_multi" =>
      ("$..*.wanted", deep_doc(1200), "first", Some(Json::number(42)), 5)
    "deep_singular" =>
      (singular_query(2500), deep_doc(2500), "first", Some(Json::number(42)), 8)
    "multi_union" =>
      (
        "$..['group','group'][*]..['hit','hit']",
        Json::object({ "group": wide_doc(10000, 0) }),
        "first",
        Some(Json::null()),
        5,
      )
    "wide_values" => ("$[*].n", wide_doc(width, -1), "values", None, 8)
    "filter_fallback" =>
      ("$[?@.n >= 0].n", wide_doc(1000, -1), "first", Some(Json::number(0)), 40)
    "callback_fallback" =>
      (
        "$[?marked(@.n)].n",
        wide_doc(1000, -1),
        "first",
        Some(Json::number(0)),
        40,
      )
    _ => abort("unknown first-match benchmark")
  }
  if mode == "values" {
    let all = try! @jp.query_values(query, doc, registry~)
    if all.length() != width {
      abort("bad full value count")
    }
    for i in 0..<all.length() {
      if all[i] != Json::number(i.to_double()) {
        abort("bad full value order")
      }
    }
  }
  let check = fn() {
    calls = 0
    let result = match mode {
      "first" => (try! @jp.query_first(query, doc, registry~)) == expected
      "exists" =>
        (try! @jp.exists(query, doc, registry~)) == (expected is Some(_))
      _ => {
        let vals = try! @jp.query_values(query, doc, registry~)
        vals.length() == width &&
        vals[0] == Json::number(0) &&
        vals[width - 1] == Json::number((width - 1).to_double())
      }
    }
    result && (name != "callback_fallback" || calls == 1000)
  }
  if !check() {
    abort("wrong first/existence/value result or callback count")
  }
  for _ in 0..<2 {
    if !check() {
      abort("wrong warmup")
    }
  }
  let tick = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<reps {
    if check() {
      correct += 1
    }
  }
  let us = @bench.monotonic_clock_end(tick)
  if correct != reps {
    abort("bad checked count")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
