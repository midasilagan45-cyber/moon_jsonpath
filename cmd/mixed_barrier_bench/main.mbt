///|
fn repeated(s : String, n : Int32) -> String {
  let b = StringBuilder()
  for _ in 0..<n {
    b.write_string(s)
  }
  b.to_string()
}

///|
fn chain(depth : Int32, leaf : Json) -> Json {
  let mut v = leaf
  for _ in 0..<depth {
    v = Json::object({ "n": v })
  }
  v
}

///|
fn small_case(name : String) -> (() -> Bool, Int32) {
  let doc = Json::array([
    Json::object({ "k": Json::number(1) }),
    Json::object({ "k": Json::number(2) }),
    Json::object({ "k": Json::number(3) }),
  ])
  let filter = name != "pure_values" && name != "pure_paths"
  let q = if filter { "$[?@.k>1].k" } else { "$[*].k" }
  let registry = @jp.FuncRegistry::default()
  let re = try! @jp.parse(q, registry~)
  let values = if filter {
    [Json::number(2), Json::number(3)]
  } else {
    [Json::number(1), Json::number(2), Json::number(3)]
  }
  let paths = if filter {
    ["$[1]['k']", "$[2]['k']"]
  } else {
    ["$[0]['k']", "$[1]['k']", "$[2]['k']"]
  }
  let check = fn() {
    if name == "ordinary_filter_paths" || name == "pure_paths" {
      re.eval_paths(doc, registry~) == paths
    } else if name == "ordinary_filter_first" {
      (try! @jp.query_first(q, doc, registry~)) == Some(Json::number(2))
    } else {
      re.eval_values(doc, registry~) == values
    }
  }
  (check, 24000)
}

///|
fn deep_case(name : String) -> (() -> Bool, Int32) {
  let depth = 3200
  let suffix = name == "deep_paths_suffix" || name == "deep_values_suffix"
  let registry = @jp.FuncRegistry::default()
  let leaf = Json::object({ "v": Json::number(123) })
  let (doc, q, expected_path) = if suffix {
    (
      Json::array([
        Json::object({ "ok": Json::boolean(true), "n": chain(depth, leaf) }),
      ]),
      "$[?@.ok==true].n" + repeated(".n", depth) + ".v",
      "$[0]['n']" + repeated("['n']", depth) + "['v']",
    )
  } else {
    (
      chain(
        depth,
        Json::array([
          Json::object({ "ok": Json::boolean(true), "v": Json::number(123) }),
          Json::object({ "ok": Json::boolean(false), "v": Json::number(456) }),
        ]),
      ),
      "$" + repeated(".n", depth) + "[?@.ok==true].v",
      "$" + repeated("['n']", depth) + "[0]['v']",
    )
  }
  let re = try! @jp.parse(q, registry~)
  let check = fn() {
    if name == "deep_paths_prefix" || name == "deep_paths_suffix" {
      re.eval_paths(doc, registry~) == [expected_path]
    } else {
      re.eval_values(doc, registry~) == [Json::number(123)]
    }
  }
  (check, 15)
}

///|
fn wide_case(name : String) -> (() -> Bool, Int32) {
  let width = 100
  let count = 1000
  let late = name == "late_suffix_first"
  let rows : Array[Json] = []
  let expected : Array[Json] = []
  for i in 0..<width {
    let arr : Array[Json] = []
    if !late || i == width - 1 {
      for j in 0..<count {
        let v = Json::number((i * count + j).to_double())
        arr.push(v)
        expected.push(v)
      }
    }
    rows.push(
      Json::object({
        "id": Json::number(i.to_double()),
        "data": Json::array(arr),
      }),
    )
  }
  let doc = Json::array(rows)
  let registry = @jp.FuncRegistry::default()
  let trace : Array[Int32] = []
  registry.register(
    "mark",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jp.FuncValue::Value(Some(Json::Number(n, ..))) =>
          trace.push(n.to_int())
        _ => abort("wrong mark argument")
      }
      @jp.FuncValue::Logical(true)
    },
  )
  let q = "$[?mark(@.id)].data[*]"
  let re = try! @jp.parse(q, registry~)
  let order = Array::makei(width, fn(i) { i })
  let check = fn() {
    trace.clear()
    let ok = match name {
      "wide_suffix_first" | "late_suffix_first" =>
        (try! @jp.query_first(q, doc, registry~)) == expected.get(0)
      "wide_suffix_exists" => try! @jp.exists(q, doc, registry~)
      _ => re.eval_values(doc, registry~) == expected
    }
    ok && trace == order
  }
  (check, if late { 80 } else { 10 })
}

///|
fn multi_case() -> (() -> Bool, Int32) {
  let width = 1800
  let rows : Array[Json] = []
  let expected : Array[Json] = []
  let expected_trace : Array[Int32] = []
  for i in 0..<width {
    let ch : Array[Json] = []
    for j in 0..<4 {
      let id = i * 4 + j
      ch.push(
        Json::object({
          "id": Json::number(id.to_double()),
          "v": Json::number(id.to_double()),
        }),
      )
    }
    rows.push(
      Json::object({
        "id": Json::number(i.to_double()),
        "children": Json::array(ch),
      }),
    )
    expected_trace.push(i)
  }
  for i in 0..<width {
    if i % 3 != 1 {
      for j in 0..<4 {
        let id = i * 4 + j
        expected_trace.push(-id - 1)
        if id % 2 == 0 {
          expected.push(Json::number(id.to_double()))
        }
      }
    }
  }
  let doc = Json::array(rows)
  let registry = @jp.FuncRegistry::default()
  let trace : Array[Int32] = []
  registry.register(
    "firstmark",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jp.FuncValue::Value(Some(Json::Number(n, ..))) => {
          let i = n.to_int()
          trace.push(i)
          @jp.FuncValue::Logical(i % 3 != 1)
        }
        _ => abort("bad firstmark")
      }
    },
  )
  registry.register(
    "secondmark",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jp.FuncValue::Value(Some(Json::Number(n, ..))) => {
          let i = n.to_int()
          trace.push(-i - 1)
          @jp.FuncValue::Logical(i % 2 == 0)
        }
        _ => abort("bad secondmark")
      }
    },
  )
  let re = try! @jp.parse(
    "$[?firstmark(@.id)].children[?secondmark(@.id)].v",
    registry~,
  )
  (
    fn() {
      trace.clear()
      re.eval_values(doc, registry~) == expected && trace == expected_trace
    },
    70,
  )
}

///|
fn descendant_case() -> (() -> Bool, Int32) {
  let depth = 2500
  let mut node = Json::object({ "id": Json::number(depth.to_double()) })
  for i in 0..<depth {
    let id = depth - i - 1
    node = Json::object({ "id": Json::number(id.to_double()), "next": node })
  }
  let registry = @jp.FuncRegistry::default()
  let trace : Array[Int32] = []
  registry.register(
    "mark",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jp.FuncValue::Value(Some(Json::Number(n, ..))) => {
          trace.push(n.to_int())
          @jp.FuncValue::Logical(true)
        }
        _ => @jp.FuncValue::Logical(false)
      }
    },
  )
  let re = try! @jp.parse("$..[?mark(@.id)].id", registry~)
  let values = Array::makei(depth, fn(i) { Json::number((i + 1).to_double()) })
  let order = Array::makei(depth, fn(i) { i + 1 })
  (
    fn() {
      trace.clear()
      re.eval_values(node, registry~) == values && trace == order
    },
    15,
  )
}

///|
fn nested_case() -> (() -> Bool, Int32) {
  let depth = 2200
  let doc = Json::array([
    chain(
      depth,
      Json::array([
        Json::object({ "id": Json::number(1), "v": Json::number(7) }),
      ]),
    ),
  ])
  let registry = @jp.FuncRegistry::default()
  let mut count = 0
  registry.register(
    "identity",
    [@jp.FuncType::LogicalType],
    @jp.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  registry.register(
    "mark",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      count += 1
      @jp.FuncValue::Logical(
        args[0] == @jp.FuncValue::Value(Some(Json::number(1))),
      )
    },
  )
  let expected = "$" + repeated("['n']", depth) + "[0]['v']"
  registry.register(
    "capture",
    [@jp.FuncType::NodesType],
    @jp.FuncType::LogicalType,
    fn(args) {
      count += 1
      match args[0] {
        @jp.FuncValue::Nodes(nodes) =>
          @jp.FuncValue::Logical(
            nodes.length() == 1 &&
            nodes[0].path.to_string() == expected &&
            nodes[0].value == Json::number(7),
          )
        _ => @jp.FuncValue::Logical(false)
      }
    },
  )
  let q = "$[?" +
    repeated("identity(", 80) +
    "capture(@" +
    repeated(".n", depth) +
    "[?mark(@.id)].v)" +
    repeated(")", 80) +
    "]"
  let re = try! @jp.parse(q, registry~)
  (
    fn() {
      count = 0
      re.eval_paths(doc, registry~) == ["$[0]"] && count == 2
    },
    18,
  )
}

///|
fn shallow_paths_case(name : String) -> (() -> Bool, Int32) {
  let width = 12000
  let rows = Array::makei(width, fn(i) {
    Json::object({
      "id": Json::number(i.to_double()),
      "a": Json::object({ "b": Json::number(i.to_double()) }),
    })
  })
  let doc = Json::array(rows)
  let filter = name != "pure_short_paths"
  let q = if filter { "$[?@.id>=0].a.b" } else { "$[*].a.b" }
  let compiled = try! @jp.parse(q)
  let registry = @jp.FuncRegistry::default()
  let expected = Array::makei(width, fn(i) { "$[\{i}]['a']['b']" })
  (fn() { compiled.eval_paths(doc, registry~) == expected }, 24)
}

///|
fn host_func_case() -> (() -> Bool, Int32) {
  let width = 8000
  let doc = Json::array(
    Array::makei(width, fn(i) { Json::number(i.to_double()) }),
  )
  let registry = @jp.FuncRegistry::default()
  let mut calls = 0
  registry.register(
    "check",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      calls += 1
      if args[0] is @jp.FuncValue::Value(Some(Json::Number(n, ..))) {
        @jp.FuncValue::Logical(n.to_int() % 2 == 0)
      } else {
        abort("wrong callback")
      }
    },
  )
  let expected = Array::makei(width / 2, fn(i) {
    Json::number((2 * i).to_double())
  })
  let compiled = try! @jp.parse("$[?check(@)]", registry~)
  (
    fn() {
      calls = 0
      compiled.eval_values(doc, registry~) == expected && calls == width
    },
    60,
  )
}

///|
fn main {
  let name = @env.get_env_var("JSONPATH_BENCH_CASE").unwrap_or(
    "ordinary_filter_values",
  )
  let (check, reps) = match name {
    "ordinary_filter_values"
    | "ordinary_filter_paths"
    | "ordinary_filter_first"
    | "pure_values"
    | "pure_paths" => small_case(name)
    "deep_values_prefix"
    | "deep_paths_prefix"
    | "deep_values_suffix"
    | "deep_paths_suffix" => deep_case(name)
    "wide_suffix_values"
    | "wide_suffix_first"
    | "wide_suffix_exists"
    | "late_suffix_first" => wide_case(name)
    "multiple_barriers" => multi_case()
    "descendant_values" => descendant_case()
    "nested_nodes_paths" => nested_case()
    "shallow_filter_paths" | "pure_short_paths" => shallow_paths_case(name)
    "host_func_values" => host_func_case()
    _ => abort("unknown benchmark case")
  }
  // Small cases are additionally measured after a substantial JIT warm-up,
  // without changing documents, query logic or expected result checks.
  let steady = @env.get_env_var("JSONPATH_BENCH_STEADY").unwrap_or("") == "1" &&
    reps == 24000
  let warmups = if steady { 8000 } else { 3 }
  let measured = if steady { 160000 } else { reps }
  for _ in 0..<warmups {
    if !check() {
      abort("wrong warmup")
    }
  }
  let tick = @bench.monotonic_clock_start()
  let mut correct = 0
  for _ in 0..<measured {
    if check() {
      correct += 1
    }
  }
  let elapsed = @bench.monotonic_clock_end(tick)
  if correct != measured {
    abort("incorrect result or callback order")
  }
  println(
    "case=\{name} repeats=\{measured} correct=\{correct} total_us=\{elapsed} us_per_query=\{elapsed / measured.to_double()}",
  )
}
