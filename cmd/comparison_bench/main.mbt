///|
fn paths(rows : Int32, keep : (Int32) -> Bool) -> Array[String] {
  let out : Array[String] = []
  for i in 0..<rows {
    if keep(i) {
      out.push("$[\{i}]")
    }
  }
  out
}

///|
fn pair_rows(rows : Int32, a : Json, b : Json, reverse : Bool) -> Json {
  Json::array(
    Array::makei(rows, fn(i) {
      if reverse && i % 2 == 1 {
        Json::object({ "a": b, "b": a })
      } else {
        Json::object({ "a": a, "b": b })
      }
    }),
  )
}

///|
fn all_paths(rows : Int32) -> Array[String] {
  paths(rows, fn(_) { true })
}

///|
fn even_paths(rows : Int32) -> Array[String] {
  paths(rows, fn(i) { i % 2 == 0 })
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("ordinary")
  let (q, doc, expected, reps, warmups) = match name {
    "ordinary" =>
      (
        "$[?@.a < @.b]",
        pair_rows(4, Json::string("aa"), Json::string("bb"), true),
        even_paths(4),
        90000,
        12000,
      )
    "ascii_lt" =>
      (
        "$[?@.a < @.b]",
        pair_rows(20000, Json::string("alpha"), Json::string("bravo"), true),
        even_paths(20000),
        10,
        4,
      )
    "ascii_le" => {
      let rows = 18000
      (
        "$[?@.a <= @.b]",
        Json::array(
          Array::makei(rows, fn(i) {
            let (a, b) = match i % 3 {
              0 => ("alpha", "alpha")
              1 => ("alpha", "bravo")
              _ => ("bravo", "alpha")
            }
            Json::object({ "a": Json::string(a), "b": Json::string(b) })
          }),
        ),
        paths(rows, fn(i) { i % 3 != 2 }),
        10,
        4,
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
        even_paths(rows),
        10,
        4,
      )
    }
    "numeric_le" =>
      (
        "$[?@.a <= @.b]",
        pair_rows(20000, Json::number(-2), Json::number(4), true),
        even_paths(20000),
        10,
        4,
      )
    "long_common_le" => {
      let prefix = "a".repeat(4096)
      (
        "$[?@.a <= @.b]",
        pair_rows(
          400,
          Json::string(prefix + "x"),
          Json::string(prefix + "y"),
          true,
        ),
        even_paths(400),
        12,
        4,
      )
    }
    "long_prefix_length" => {
      let prefix = "a".repeat(4096)
      (
        "$[?@.a < @.b]",
        pair_rows(400, Json::string(prefix), Json::string(prefix + "z"), true),
        even_paths(400),
        12,
        4,
      )
    }
    "long_unicode" => {
      let prefix = "😀a".repeat(1500)
      (
        "$[?@.a >= @.b]",
        pair_rows(
          400,
          Json::string(prefix + "🙂"),
          Json::string(prefix + "😀"),
          true,
        ),
        even_paths(400),
        12,
        4,
      )
    }
    "length_ascii" => {
      let text = "a".repeat(10000)
      (
        "$[?length(@.a) == 10000]",
        pair_rows(500, Json::string(text), Json::null(), false),
        all_paths(500),
        10,
        4,
      )
    }
    "length_unicode" => {
      let text = "a😀e\u{0301}".repeat(1500)
      (
        "$[?length(@.a) == 6000]",
        pair_rows(500, Json::string(text), Json::null(), false),
        all_paths(500),
        10,
        4,
      )
    }
    "flat_array_eq" | "flat_array_mismatch" => {
      let a = Array::makei(3000, fn(i) { Json::number(i.to_double()) })
      let b = Array::makei(3000, fn(i) { Json::number(i.to_double()) })
      if name == "flat_array_mismatch" {
        b[2999] = Json::number(-1)
      }
      (
        "$[?@.a == @.b]",
        pair_rows(160, Json::array(a), Json::array(b), false),
        if name == "flat_array_mismatch" {
          []
        } else {
          all_paths(160)
        },
        8,
        4,
      )
    }
    "flat_object_eq" => {
      let a : Map[String, Json] = Map([])
      let b : Map[String, Json] = Map([])
      for i in 0..<1200 {
        a["k" + i.to_string()] = Json::number(i.to_double())
      }
      for i in 0..<1200 {
        let j = 1199 - i
        b["k" + j.to_string()] = Json::number(j.to_double())
      }
      (
        "$[?@.a == @.b]",
        pair_rows(150, Json::object(a), Json::object(b), false),
        all_paths(150),
        8,
        4,
      )
    }
    "mixed_array_eq" => {
      let a = Array::makei(2000, fn(i) { Json::number(i.to_double()) })
      let b = a.copy()
      a.push(
        Json::object({
          "x": Json::array([Json::null()]),
          "y": Json::string("a"),
        }),
      )
      b.push(
        Json::object({
          "y": Json::string("a"),
          "x": Json::array([Json::null()]),
        }),
      )
      (
        "$[?@.a >= @.b]",
        pair_rows(160, Json::array(a), Json::array(b), false),
        all_paths(160),
        8,
        4,
      )
    }
    "deep_equal" => {
      let mut a = Json::number(42)
      let mut b = Json::number(42)
      for _ in 0..<3500 {
        a = Json::array([a])
        b = Json::array([b])
      }
      ("$[?@.a == @.b]", pair_rows(40, a, b, false), all_paths(40), 12, 4)
    }
    _ => abort("unknown comparison workload")
  }
  let compiled = try! @jp.parse(q)
  let check = fn(full : Bool) {
    let nodes = compiled.eval(doc)
    if full {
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
  }
  if !check(true) {
    abort("wrong full result")
  }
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
    abort("bad timed result")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{correct} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
