///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or("fixed_literal")
  let (width, reps, query, mode) = match name {
    "fixed_literal" => (4000, 8, "$[?match(@.s, '[A-Z]{2}[0-9]{4}')]", "fresh")
    "dynamic_repeat" => (4000, 8, "$[?search(@.s,@.p)]", "fresh")
    "shared_match_search" =>
      (4000, 8, "$[?match(@.s,@.p) || search(@.s,@.p)]", "fresh")
    "unique" => (3000, 6, "$[?match(@.s,@.p)]", "fresh")
    "diverse" => (4000, 6, "$[?match(@.s,@.p)]", "fresh")
    "invalid" => (4000, 10, "$[?match(@.s,@.p)]", "fresh")
    "resource" => (3000, 8, "$[?search(@.s,@.p)]", "fresh")
    "large_bypass" => (36, 4, "$[?match(@.s,@.p)]", "fresh")
    "unicode" => (4000, 8, "$[?match(@.s,@.p)]", "fresh")
    "non_string" => (4000, 10, "$[?match(@.s,@.p)]", "fresh")
    "small_fresh" => (3, 10000, "$[?match(@.s,'aa?')]", "fresh")
    "small_reuse" => (3, 20000, "$[?match(@.s,'aa?')]", "compiled")
    "callback" =>
      (1000, 20, "$[?match(@.s,@.p) || search(@.s,@.p)]", "callback")
    _ => abort("unknown regex cache benchmark")
  }
  let rows : Array[Json] = []
  let expected : Array[String] = []
  for i in 0..<width {
    let (text, pat, accepted) = match name {
      "fixed_literal" =>
        (
          Json::string(if i % 2 == 0 { "AB1234" } else { "bad" }),
          Json::null(),
          i % 2 == 0,
        )
      "dynamic_repeat" => {
        let yes = i % 3 != 1
        let (positive, negative, pattern) = match i % 4 {
          0 => ("x a12 y", "zzz", "a[0-9]+")
          1 => ("x中文y", "123", "\\p{Lo}+")
          2 => ("a dog b", "bird", "cat|dog")
          _ => ("a🙂b", "x", "🙂+")
        }
        (
          Json::string(if yes { positive } else { negative }),
          Json::string(pattern),
          yes,
        )
      }
      "shared_match_search" =>
        (
          Json::string(
            match i % 3 {
              0 => "cat123"
              1 => "x cat123 y"
              _ => "dog"
            },
          ),
          Json::string("cat[0-9]+"),
          i % 3 != 2,
        )
      "unique" => {
        let pattern = "p" + i.to_string() + "z"
        (
          Json::string(if i % 2 == 0 { pattern } else { "bad" }),
          Json::string(pattern),
          i % 2 == 0,
        )
      }
      "diverse" => {
        let pattern = "p" + (i % 48).to_string() + "z"
        (
          Json::string(if i % 3 == 0 { pattern } else { "none" }),
          Json::string(pattern),
          i % 3 == 0,
        )
      }
      "invalid" => (Json::string("a"), Json::string("[a-b-c]"), false)
      "resource" => (Json::string("a"), Json::string("(a{1000}){1000}"), false)
      "large_bypass" => (Json::string("x"), Json::string("(a{50}){100}"), false)
      "unicode" =>
        (
          Json::string(if i % 2 == 0 { "का" } else { "🙂" }),
          Json::string("\\p{Lo}\\p{M}"),
          i % 2 == 0,
        )
      "non_string" =>
        match i % 4 {
          0 => (Json::null(), Json::string("a"), false)
          1 => (Json::number(42), Json::string("a"), false)
          2 => (Json::string("a"), Json::null(), false)
          _ => (Json::string("a"), Json::number(42), false)
        }
      "callback" =>
        (
          Json::string(
            match i % 3 {
              0 => "yes"
              1 => "maybe"
              _ => "no"
            },
          ),
          Json::string("unused"),
          i % 3 != 2,
        )
      _ =>
        (
          Json::string(
            match i {
              0 => "a"
              1 => "aa"
              _ => "b"
            },
          ),
          Json::null(),
          i < 2,
        )
    }
    rows.push(Json::object({ "s": text, "p": pat }))
    if accepted {
      expected.push("$[\{i}]")
    }
  }
  let doc = Json::array(rows)
  let registry = @jp.FuncRegistry::default()
  let mut match_calls = 0
  let mut search_calls = 0
  if mode == "callback" {
    registry.register(
      "match",
      [@jp.FuncType::ValueType, @jp.FuncType::ValueType],
      @jp.FuncType::LogicalType,
      fn(args) {
        match_calls += 1
        @jp.FuncValue::Logical(
          args[0] == @jp.FuncValue::Value(Some(Json::string("yes"))),
        )
      },
    )
    registry.register(
      "search",
      [@jp.FuncType::ValueType, @jp.FuncType::ValueType],
      @jp.FuncType::LogicalType,
      fn(args) {
        search_calls += 1
        @jp.FuncValue::Logical(
          args[0] == @jp.FuncValue::Value(Some(Json::string("maybe"))),
        )
      },
    )
  }
  let compiled = try! @jp.parse(query, registry~)
  let check = fn() {
    match_calls = 0
    search_calls = 0
    let paths = if mode == "compiled" {
      compiled.eval_paths(doc, registry~)
    } else if mode == "callback" {
      try! @jp.query_paths(query, doc, registry~)
    } else {
      try! @jp.query_paths(query, doc)
    }
    paths == expected &&
    (
      mode != "callback" ||
      (match_calls == width && search_calls == width - (width + 2) / 3)
    )
  }
  if !check() {
    abort("wrong complete result paths or external callback count")
  }
  for _ in 0..<2 {
    if !check() {
      abort("wrong warmup")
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
    abort("wrong result count")
  }
  println(
    "case=\{name} repeats=\{reps} correct=\{count} total_us=\{us} us_per_query=\{us/reps.to_double()}",
  )
}
