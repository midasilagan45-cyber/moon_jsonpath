///|
// Same-size replacement only: no structural edits, no map iterator invalidation.
// Expected behavior is the existing documented selected-array-slot contract.
fn slot_probe(
  depth : Int32,
  descendant : Bool,
  mode : Int32,
  accept : Bool,
) -> Unit raise Error {
  let items = [Json::number(1), Json::number(2), Json::number(3)]
  let doc = Json::array([Json::object({ "items": Json::array(items) })])
  let r = @jsonpath.FuncRegistry::default()
  let marks : Array[Json] = []
  let captured : Array[@jsonpath.Node] = []
  r.register("idlogic", [LogicalType], LogicalType, fn(a) { a[0] })
  r.register("replace", [ValueType], LogicalType, fn(a) {
    if a[0] is Value(Some(v)) {
      marks.push(v)
      if v == Json::number(1) {
        items[0] = Json::number(101)
      }
      if v == Json::number(2) {
        items[1] = Json::null()
      }
    }
    Logical(accept)
  })
  r.register("observe", [NodesType], LogicalType, fn(a) {
    if a[0] is Nodes(n) {
      captured.append(n)
    }
    Logical(captured.length() == (if accept { 3 } else { 0 }))
  })
  let b = StringBuilder()
  b.write_string("$[?")
  for _ in 0..<depth {
    b.write_string("idlogic(")
  }
  b.write_string("observe(@.items")
  if descendant {
    b.write_string("..")
  }
  b.write_string("[?replace(@)])")
  for _ in 0..<depth {
    b.write_char(')')
  }
  b.write_char(']')
  let q = @jsonpath.parse(b.to_string(), registry=r)
  match mode {
    0 =>
      assert_eq(q.eval(doc, registry=r).map(fn(n) { n.value }), [
        Json::object({ "items": Json::array(items) }),
      ])
    1 =>
      assert_eq(q.eval_values(doc, registry=r), [
        Json::object({ "items": Json::array(items) }),
      ])
    2 => assert_eq(q.eval_paths(doc, registry=r), ["$[0]"])
    3 =>
      assert_eq(
        q.eval_first(doc, registry=r),
        Some(Json::object({ "items": Json::array(items) })),
      )
    _ => assert_true(q.eval_exists(doc, registry=r))
  }
  assert_eq(marks, [Json::number(1), Json::number(2), Json::number(3)])
  if accept {
    assert_eq(captured.map(fn(n) { n.path.to_string() }), [
      "$['items'][0]", "$['items'][1]", "$['items'][2]",
    ])
    assert_eq(captured.map(fn(n) { n.value }), [
      Json::number(101),
      Json::null(),
      Json::number(3),
    ])
  } else {
    assert_eq(captured.length(), 0)
  }
}

///|
test "callback selected array slots child shallow" {
  for mode in 0..<5 {
    slot_probe(0, false, mode, true)
  }
}

///|
test "callback selected array slots child scheduled" {
  for mode in 0..<5 {
    slot_probe(80, false, mode, true)
  }
}

///|
test "callback selected array slots descendant shallow" {
  for mode in 0..<5 {
    slot_probe(0, true, mode, true)
  }
}

///|
test "callback selected array slots descendant scheduled" {
  for mode in 0..<5 {
    slot_probe(80, true, mode, true)
  }
}

///|
test "callback rejected slots remain rejected at any depth" {
  for d in [0, 80] {
    for deep in [false, true] {
      for mode in 0..<5 {
        slot_probe(d, deep, mode, false)
      }
    }
  }
}

///|
// No mutation to array size. A nested RFC value() comparison must see the
// same selected slot as a shallow equivalent under the existing host API.
fn fresh_slot_value(
  depth : Int32,
  descendant : Bool,
  mode : Int32,
) -> Unit raise Error {
  let arr = [Json::number(7)]
  let doc = Json::array([
    Json::object({ "items": Json::array(arr), "id": Json::string("record") }),
  ])
  let registry = @jsonpath.FuncRegistry::default()
  let observed = []
  registry.register("idlogic", [LogicalType], LogicalType, fn(a) { a[0] })
  registry.register("swap", [ValueType], LogicalType, fn(a) {
    if a[0] is Value(Some(v)) {
      observed.push(v)
    }
    arr[0] = Json::null()
    Logical(true)
  })
  let b = StringBuilder()
  b.write_string("$[?")
  for _ in 0..<depth {
    b.write_string("idlogic(")
  }
  b.write_string("value(@.items")
  if descendant {
    b.write_string("..")
  }
  b.write_string("[?swap(@)])==null")
  for _ in 0..<depth {
    b.write_char(')')
  }
  b.write_string("].id")
  let q = @jsonpath.parse(b.to_string(), registry~)
  match mode {
    0 =>
      assert_eq(q.eval(doc, registry~).map(fn(n) { n.value }), [
        Json::string("record"),
      ])
    1 => assert_eq(q.eval_values(doc, registry~), [Json::string("record")])
    2 => assert_eq(q.eval_paths(doc, registry~), ["$[0]['id']"])
    3 => assert_eq(q.eval_first(doc, registry~), Some(Json::string("record")))
    _ => assert_true(q.eval_exists(doc, registry~))
  }
  assert_eq(observed, [Json::number(7)])
  assert_eq(arr[0], Json::null())
}

///|
test "fresh selected slot child depth boundaries preserve value()" {
  for d in [0, 15, 30, 31, 32, 33, 34, 64, 128] {
    for mode in 0..<5 {
      fresh_slot_value(d, false, mode)
    }
  }
}

///|
test "fresh selected slot descendant depth boundaries preserve value()" {
  for d in [0, 15, 30, 31, 32, 33, 34, 64, 128] {
    for mode in 0..<5 {
      fresh_slot_value(d, true, mode)
    }
  }
}

///|
// Direct object filtering retains the value it iterated over. The scheduled
// array correction must not re-read map members or alter established order.
fn fresh_object_slot(depth : Int32, descendant : Bool) -> Unit raise Error {
  let obj : Map[String, Json] = { "a": Json::number(7), "b": Json::number(8) }
  let doc = Json::array([Json::object({ "items": Json::object(obj) })])
  let r = @jsonpath.FuncRegistry::default()
  let marks = []
  let observed : Array[Json] = []
  r.register("idlogic", [LogicalType], LogicalType, fn(a) { a[0] })
  r.register("swap", [ValueType], LogicalType, fn(a) {
    if a[0] is Value(Some(v)) {
      marks.push(v)
    }
    if marks.length() == 1 {
      obj["a"] = Json::null()
    }
    Logical(true)
  })
  r.register("observe", [NodesType], LogicalType, fn(a) {
    if a[0] is Nodes(n) {
      observed.append(n.map(fn(x) { x.value }))
    }
    Logical(true)
  })
  let b = StringBuilder()
  b.write_string("$[?")
  for _ in 0..<depth {
    b.write_string("idlogic(")
  }
  b.write_string("observe(@.items")
  if descendant {
    b.write_string("..")
  }
  b.write_string("[?swap(@)])")
  for _ in 0..<depth {
    b.write_char(')')
  }
  b.write_char(']')
  assert_true(@jsonpath.exists(b.to_string(), doc, registry=r))
  assert_eq(marks, [Json::number(7), Json::number(8)])
  assert_eq(observed, [Json::number(7), Json::number(8)])
  assert_eq(obj["a"], Json::null())
}

///|
test "fresh map replacement preserves direct and scheduled existing captured values" {
  for d in [0, 33, 80] {
    for deep in [false, true] {
      fresh_object_slot(d, deep)
    }
  }
}
