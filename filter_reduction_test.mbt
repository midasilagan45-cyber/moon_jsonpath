///|
fn reduction_wrap(body : String, forced : Bool) -> String {
  let b = StringBuilder()
  b.write_string("$[?")
  if forced {
    for _ in 0..<80 {
      b.write_string("reduction_identity(")
    }
  }
  b.write_string(body)
  if forced {
    for _ in 0..<80 {
      b.write_char(')')
    }
  }
  b.write_char(']')
  b.to_string()
}

///|
fn reduction_registry() -> @jsonpath.FuncRegistry {
  let reg = @jsonpath.FuncRegistry::default()
  reg.register(
    "reduction_identity",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  reg
}

///|
test "filter existence distinguishes present null false zero and empty containers from missing" {
  let doc = @json.parse(
    "[{\"k\":null},{\"k\":false},{\"k\":0},{\"k\":[]},{\"k\":{}},{}]",
  )
  for forced in [false, true] {
    let registry = reduction_registry()
    assert_eq(
      @jsonpath.query_paths(reduction_wrap("@.k", forced), doc, registry~),
      ["$[0]", "$[1]", "$[2]", "$[3]", "$[4]"],
    )
    assert_eq(
      @jsonpath.query_paths(reduction_wrap("!@.k", forced), doc, registry~),
      ["$[5]"],
    )
    assert_eq(
      @jsonpath.query_paths(reduction_wrap("@", forced), doc, registry~),
      ["$[0]", "$[1]", "$[2]", "$[3]", "$[4]", "$[5]"],
    )
    assert_eq(
      @jsonpath.query_paths(reduction_wrap("@.k[*]", forced), doc, registry~),
      [],
    )
  }
  assert_eq(
    @jsonpath.query_paths("$[?@]", @json.parse("[null,false,0,{},[]]")),
    ["$[0]", "$[1]", "$[2]", "$[3]", "$[4]"],
  )
}

///|
test "root and relative pure existence preserve reverse selector and duplicate semantics" {
  let doc = @json.parse(
    "{\"global\":[{\"k\":null}],\"rows\":[{\"a\":[{}, {\"k\":false}]},{\"a\":[{\"k\":1}]},{\"a\":[]},{}]}",
  )
  assert_eq(
    @jsonpath.query_paths("$.rows[?@.a[::-1].k && $.global[*].k]", doc),
    ["$['rows'][0]", "$['rows'][1]"],
  )
  assert_eq(
    @jsonpath.query_paths("$.rows[?@.a[::0].k || !$.global[0].k]", doc),
    [],
  )
  assert_eq(@jsonpath.query_paths("$.rows[?@.a[4294967296,-1,-1].k]", doc), [
    "$['rows'][0]", "$['rows'][1]",
  ])
  assert_eq(@jsonpath.query_paths("$.rows[?@.a[::-9007199254740991].k]", doc), [
    "$['rows'][0]", "$['rows'][1]",
  ])
}

///|
test "forced nested continuation pure tests backtrack to late deep descendant" {
  let depth = 2200
  let mut dead = Json::object({ "miss": Json::number(0) })
  let mut good = Json::object({ "hit": Json::null() })
  for _ in 0..<depth {
    dead = Json::array([dead])
    good = Json::array([good])
  }
  let doc = Json::array([Json::array([dead, good]), Json::array([dead])])
  let registry = reduction_registry()
  for forced in [false, true] {
    assert_eq(
      @jsonpath.query_paths(reduction_wrap("@..*.hit", forced), doc, registry~),
      ["$[0]"],
    )
  }
}

///|
test "runtime argument type changes preserve exact ValueType cardinality and Nothing" {
  let doc = @json.parse(
    "[{\"a\":[null]},{\"a\":[false]},{\"a\":[]},{\"a\":[1,1]},{}]",
  )
  for forced in [false, true] {
    let registry = reduction_registry()
    registry.register(
      "reduce_arg",
      [@jsonpath.FuncType::NodesType],
      @jsonpath.FuncType::LogicalType,
      fn(_) { @jsonpath.FuncValue::Logical(true) },
    )
    let compiled = @jsonpath.parse(
      reduction_wrap("reduce_arg(@.a[*])", forced),
      registry~,
    )
    let observed : Array[@jsonpath.FuncValue] = []
    registry.register(
      "reduce_arg",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        observed.push(args[0])
        @jsonpath.FuncValue::Logical(true)
      },
    )
    assert_eq(compiled.eval_paths(doc, registry~), [
      "$[0]", "$[1]", "$[2]", "$[3]", "$[4]",
    ])
    assert_eq(observed, [
      @jsonpath.FuncValue::Value(Some(Json::null())),
      @jsonpath.FuncValue::Value(Some(Json::boolean(false))),
      @jsonpath.FuncValue::Value(None),
      @jsonpath.FuncValue::Value(None),
      @jsonpath.FuncValue::Value(None),
    ])
    observed.clear()
    registry.register(
      "reduce_arg",
      [@jsonpath.FuncType::LogicalType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        observed.push(args[0])
        @jsonpath.FuncValue::Logical(true)
      },
    )
    assert_eq(compiled.eval_paths(doc, registry~), [
      "$[0]", "$[1]", "$[2]", "$[3]", "$[4]",
    ])
    assert_eq(
      observed,
      [true, true, false, true, false].map(fn(b) {
        @jsonpath.FuncValue::Logical(b)
      }),
    )
    // Repeated selectors count as two even when the actual path/value agrees.
    registry.register(
      "reduce_arg",
      [@jsonpath.FuncType::NodesType],
      @jsonpath.FuncType::LogicalType,
      fn(_) { @jsonpath.FuncValue::Logical(true) },
    )
    let duplicates = @jsonpath.parse(
      reduction_wrap("reduce_arg(@.a[0,0])", forced),
      registry~,
    )
    observed.clear()
    registry.register(
      "reduce_arg",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        observed.push(args[0])
        @jsonpath.FuncValue::Logical(true)
      },
    )
    ignore(duplicates.eval_paths(doc, registry~))
    assert_eq(observed, Array::make(5, @jsonpath.FuncValue::Value(None)))
  }
}

///|
test "custom NodesType after parse still receives exact independent paths and values" {
  let doc = @json.parse("[{\"a\":null},{\"a\":false},{}]")
  for forced in [false, true] {
    let registry = reduction_registry()
    registry.register(
      "observe",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(_) { @jsonpath.FuncValue::Logical(true) },
    )
    let compiled = @jsonpath.parse(
      reduction_wrap("observe(@.a)", forced),
      registry~,
    )
    let saved : Array[@jsonpath.Node] = []
    let counts : Array[Int32] = []
    registry.register(
      "observe",
      [@jsonpath.FuncType::NodesType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        if args[0] is @jsonpath.FuncValue::Nodes(nodes) {
          counts.push(nodes.length())
          for node in nodes {
            saved.push(node)
          }
        }
        @jsonpath.FuncValue::Logical(true)
      },
    )
    assert_eq(compiled.eval_paths(doc, registry~), ["$[0]", "$[1]", "$[2]"])
    assert_eq(counts, [1, 1, 0])
    assert_eq(saved.map(fn(n) { n.path.to_string() }), ["$['a']", "$['a']"])
    assert_eq(saved.map(fn(n) { n.value }), [Json::null(), Json::boolean(false)])
    saved[0].path.segments.push(@jsonpath.PathSegment::Name("mutated"))
    assert_eq(saved[1].path.to_string(), "$['a']")
  }
}

///|
test "filter-containing existence and runtime ValueType cardinality never skip nested callbacks" {
  let doc = @json.parse(
    "[{\"a\":[{\"id\":1},{\"id\":2},{\"id\":3}]},{\"a\":[{\"id\":4}]}]",
  )
  for forced in [false, true] {
    let registry = reduction_registry()
    let observed : Array[Json] = []
    registry.register(
      "mark",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        if args[0] is @jsonpath.FuncValue::Value(Some(value)) {
          observed.push(value)
        }
        @jsonpath.FuncValue::Logical(true)
      },
    )
    assert_eq(
      @jsonpath.query_paths(
        reduction_wrap("@.a[?mark(@.id)]", forced),
        doc,
        registry~,
      ),
      ["$[0]", "$[1]"],
    )
    let wanted = [1, 2, 3, 4].map(fn(i) { Json::number(i.to_double()) })
    assert_eq(observed, wanted)
    observed.clear()
    registry.register(
      "consume",
      [@jsonpath.FuncType::NodesType],
      @jsonpath.FuncType::LogicalType,
      fn(_) { @jsonpath.FuncValue::Logical(true) },
    )
    let compiled = @jsonpath.parse(
      reduction_wrap("consume(@.a[?mark(@.id)].id)", forced),
      registry~,
    )
    let args_seen : Array[@jsonpath.FuncValue] = []
    registry.register(
      "consume",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        args_seen.push(args[0])
        @jsonpath.FuncValue::Logical(true)
      },
    )
    assert_eq(compiled.eval_paths(doc, registry~), ["$[0]", "$[1]"])
    assert_eq(observed, wanted)
    assert_eq(args_seen, [
      @jsonpath.FuncValue::Value(None),
      @jsonpath.FuncValue::Value(Some(Json::number(4))),
    ])
  }
}

///|
test "pure argument reads actual document after earlier callback mutation and preserves short circuit" {
  for forced in [false, true] {
    let doc = @json.parse("[{\"old\":1},{\"old\":2}]")
    let registry = reduction_registry()
    let trace : Array[String] = []
    registry.register(
      "modify",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        trace.push("modify")
        if args[0] is @jsonpath.FuncValue::Value(Some(Json::Object(fields))) {
          fields["added"] = Json::null()
        }
        @jsonpath.FuncValue::Logical(true)
      },
    )
    registry.register(
      "seen",
      [@jsonpath.FuncType::ValueType],
      @jsonpath.FuncType::LogicalType,
      fn(args) {
        trace.push("seen")
        @jsonpath.FuncValue::Logical(
          args[0] == @jsonpath.FuncValue::Value(Some(Json::null())),
        )
      },
    )
    registry.register("skip", [], @jsonpath.FuncType::LogicalType, fn(_) {
      trace.push("skip")
      @jsonpath.FuncValue::Logical(true)
    })
    let q = reduction_wrap(
      "modify(@) && @.added && (seen(@.added) || skip())", forced,
    )
    assert_eq(@jsonpath.query_paths(q, doc, registry~), ["$[0]", "$[1]"])
    assert_eq(trace, ["modify", "seen", "modify", "seen"])
  }
}
