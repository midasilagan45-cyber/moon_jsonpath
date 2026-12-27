///|
test "prepared values preserve repeated index negative boundary and null" {
  let doc = @json.parse("{\"events\":[{\"id\":1},{\"id\":null},{\"id\":3}]}")
  let p = @jsonpath.prepare_values(
    "$.events[2,-3,1,2,2147483647,-2147483648,9007199254740991].id",
  )
  let want = [Json::number(3), Json::number(1), Json::null(), Json::number(3)]
  assert_eq(p.eval_values(doc), want)
  let other = @json.parse("{\"events\":[{\"id\":9},{\"id\":8}]}")
  assert_eq(p.eval_values(other), [Json::number(8)])
  assert_eq(p.eval_values(doc), want)
  let got = p.eval_values(doc)
  got.truncate(0)
  assert_eq(p.eval_values(doc), want)
  assert_eq(@jsonpath.prepare_values("$").eval_values(doc), [doc])
  assert_eq(
    @jsonpath.prepare_values("$.events[-2147483647].id").eval_values(doc),
    [],
  )
  assert_eq(@jsonpath.prepare_values("$.events[1].id").eval_values(doc), [
    Json::null(),
  ])
}

///|
test "prepared fallback matches existing complex expressions on multiple documents" {
  let one = @json.parse(
    "{\"rows\":[{\"id\":1,\"name\":\"abc\"},{\"id\":2,\"name\":\"x\"}]}",
  )
  let two = @json.parse(
    "{\"rows\":[{\"id\":3,\"name\":\"abc\"},null,{\"id\":4,\"name\":\"abcd\"}]}",
  )
  for
    path in [
      "$..id", "$.rows[*].id", "$.rows[::-1].id", "$.rows[?match(@.name,'a.*')].id",
      "$.rows[?length(@.name)==3].id", "$.rows[1,0,1].name",
    ] {
    let p = @jsonpath.prepare_values(path)
    for doc in [one, two, one] {
      assert_eq(p.eval_values(doc), @jsonpath.query_values(path, doc), msg=path)
    }
  }
  let mut deep = Json::number(7)
  let path = StringBuilder()
  path.write_char('$')
  for _ in 0..<512 {
    deep = Json::object({ "a": deep })
    path.write_string(".a")
  }
  let p = @jsonpath.prepare_values(path.to_string())
  assert_eq(p.eval_values(deep), [Json::number(7)])
  assert_eq(p.eval_values(Json::null()), [])
}

///|
test "prepared mixed queries keep explicit registry ownership and runtime overrides" {
  let doc = @json.parse("[{\"id\":1},{\"id\":2}]")
  let reg = @jsonpath.FuncRegistry::default()
  let seen : Array[Json] = []
  reg.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Value(Some(x)) {
        seen.push(x)
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  let p = @jsonpath.prepare_values("$[?observe(@.id),0].id", registry=reg)
  assert_eq(p.eval_values(doc), [
    Json::number(1),
    Json::number(2),
    Json::number(1),
  ])
  assert_eq(seen, [Json::number(1), Json::number(2)])
  let alt = @jsonpath.FuncRegistry::default()
  alt.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(_) { @jsonpath.FuncValue::Logical(false) },
  )
  assert_eq(p.eval_values(doc, registry=alt), [Json::number(1)])
  reg.register(
    "observe",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(_) { @jsonpath.FuncValue::Logical(false) },
  )
  assert_eq(p.eval_values(doc), [Json::number(1)])
}

///|
test "prepared invalid selectors preserve parsing error identity" {
  for
    path in [
      "$[01]", "$[-0]", "$[9007199254740992]", "$[?unknown()]", "$[?length()]", "$[?@[ 0 ] == 1]",
      "$.", "[", "$['bad",
    ] {
    let p = try {
      ignore(@jsonpath.prepare_values(path))
      None
    } catch {
      e => Some(e)
    }
    let q = try {
      ignore(@jsonpath.parse(path))
      None
    } catch {
      e => Some(e)
    }
    assert_true(q is Some(_), msg=path)
    assert_eq(p, q, msg=path)
  }
}

///|
test "prepared exact index arithmetic across varied document lengths" {
  let indices : Array[Int64] = [
    0L, 1L, 4L, -1L, -2L, -5L, 0L, 2147483646L, 2147483647L, 2147483648L, -2147483647L,
    -2147483648L, 9007199254740991L, -9007199254740991L,
  ]
  let query = StringBuilder()
  query.write_string("$[")
  for i in 0..<indices.length() {
    if i > 0 {
      query.write_char(',')
    }
    query.write_string(indices[i].to_string())
  }
  query.write_char(']')
  let p = @jsonpath.prepare_values(query.to_string())
  for len in [0, 1, 2, 5, 17, 50] {
    let doc = Json::array(
      Array::makei(len, fn(i) {
        if i % 3 == 0 {
          Json::null()
        } else {
          Json::number(i.to_double())
        }
      }),
    )
    guard doc is Json::Array(values) else { abort("fixture") }
    let expected : Array[Json] = []
    for idx in indices {
      if idx >= 0L && idx < len.to_int64() {
        expected.push(values[idx.to_int()])
      } else if idx < 0L && idx >= -len.to_int64() {
        expected.push(values[(len.to_int64() + idx).to_int()])
      }
    }
    assert_eq(p.eval_values(doc), expected)
    assert_eq(@jsonpath.query_values(query.to_string(), doc), expected)
  }
}

///|
test "prepared callbacks can reenter with independent runtime override" {
  let doc = @json.parse("[1,2]")
  let reg = @jsonpath.FuncRegistry::default()
  let alt = @jsonpath.FuncRegistry::default()
  alt.register("gate", [], LogicalType, fn(_) { Logical(false) })
  let holder : Ref[@jsonpath.PreparedValueQuery?] = Ref(None)
  let mut seen = 0
  reg.register("gate", [], LogicalType, fn(_) {
    seen += 1
    guard holder.val is Some(p) else { abort("missing prepared query") }
    guard p.eval_values(doc, registry=alt) == [] else { abort("reentry") }
    Logical(true)
  })
  let prepared = @jsonpath.prepare_values("$[?gate()]", registry=reg)
  holder.val = Some(prepared)
  assert_eq(prepared.eval_values(doc), [Json::number(1), Json::number(2)])
  assert_eq(seen, 2)
}

///|
test "prepared repeated branches at depth 15 16 17 preserve occurrences" {
  for depth in [15, 16, 17] {
    let mut doc = Json::number(7)
    let query = StringBuilder()
    query.write_char('$')
    for i in 0..<depth {
      doc = Json::object({ "a": doc })
      query.write_string(
        if i == 2 || i == 10 {
          "['a','a']"
        } else {
          "['a','missing']"
        },
      )
    }
    let p = @jsonpath.prepare_values(query.to_string())
    assert_eq(p.eval_values(doc), Array::make(4, Json::number(7)))
    assert_eq(p.eval_values(Json::null()), [])
  }
}

///|
test "prepared results retain object alias and mixed callback barrier semantics" {
  let first : Map[String, Json] = {
    "id": Json::number(1),
    "v": Json::number(1),
  }
  let doc = Json::array([
    Json::object(first),
    Json::object({ "id": Json::number(2), "v": Json::number(2) }),
  ])
  let repeated = @jsonpath.prepare_values("$[0,0]")
  let items = repeated.eval_values(doc)
  guard items[0] is Json::Object(obj) else { abort("fixture") }
  obj["v"] = Json::number(5)
  guard items[1] is Json::Object(other) else { abort("fixture") }
  assert_eq(other.get("v"), Some(Json::number(5)))
  let registry = @jsonpath.FuncRegistry::default()
  let seen : Array[Json] = []
  registry.register("mutate", [ValueType], LogicalType, fn(args) {
    if args[0] is Value(Some(x)) {
      seen.push(x)
      if x == Json::number(2) {
        first["v"] = Json::number(99)
      }
    }
    Logical(true)
  })
  let p = @jsonpath.prepare_values("$[?mutate(@.id),0].v", registry~)
  assert_eq(p.eval_values(doc), [
    Json::number(99),
    Json::number(2),
    Json::number(99),
  ])
  assert_eq(seen, [Json::number(1), Json::number(2)])
}

///|
test "prepared expanding choices preserve order duplicates null and slice rules" {
  let doc = @json.parse(
    "{\"obj\":{\"z\":1,\"a\":null,\"b\":{\"v\":7}},\"arr\":[0,null,2,3]}",
  )
  assert_eq(@jsonpath.prepare_values("$.obj['a',*,'z']").eval_values(doc), [
    Json::null(),
    Json::number(1),
    Json::null(),
    @json.parse("{\"v\":7}"),
    Json::number(1),
  ])
  assert_eq(@jsonpath.prepare_values("$.arr[2,::-2,-1,::0]").eval_values(doc), [
    Json::number(2),
    Json::number(3),
    Json::null(),
    Json::number(3),
  ])
  assert_eq(@jsonpath.prepare_values("$.arr[100,-100,::-1]").eval_values(doc), [
    Json::number(3),
    Json::number(2),
    Json::null(),
    Json::number(0),
  ])
  assert_eq(@jsonpath.prepare_values("$.obj[::1]").eval_values(doc), [])
  assert_eq(@jsonpath.prepare_values("$.arr['z',*]").eval_values(doc), [
    Json::number(0),
    Json::null(),
    Json::number(2),
    Json::number(3),
  ])
  let nested = @json.parse(
    "{\"rows\":[{\"kids\":{\"b\":{\"id\":20},\"a\":{\"id\":null}}},{\"kids\":[{\"id\":30},{},{\"id\":31}]}]}",
  )
  assert_eq(
    @jsonpath.prepare_values("$.rows[1,0,1].kids[*,0].id").eval_values(nested),
    [
      Json::number(30),
      Json::number(31),
      Json::number(30),
      Json::number(20),
      Json::null(),
      Json::number(30),
      Json::number(31),
      Json::number(30),
    ],
  )
}

///|
test "prepared wildcard and slice reuse different document shapes and lengths" {
  let paths = [
    "$[*]", "$[::-1]", "$[::0]", "$[-9007199254740991:9007199254740991:2]", "$[9007199254740991:-9007199254740991:-2]",
    "$[::9007199254740991]", "$[::-9007199254740991]", "$[1,-1,*]",
  ]
  for path in paths {
    let p = @jsonpath.prepare_values(path)
    for len in [0, 1, 3, 5, 17] {
      let doc = Json::array(
        Array::makei(len, fn(i) {
          if i % 3 == 0 {
            Json::null()
          } else {
            Json::number(i.to_double())
          }
        }),
      )
      assert_eq(p.eval_values(doc), @jsonpath.query_values(path, doc), msg=path)
    }
  }
  let p = @jsonpath.prepare_values("$[*]")
  assert_eq(p.eval_values(@json.parse("{\"z\":1,\"a\":2}")), [
    Json::number(1),
    Json::number(2),
  ])
  assert_eq(p.eval_values(@json.parse("{\"a\":3,\"z\":4}")), [
    Json::number(3),
    Json::number(4),
  ])
  assert_eq(p.eval_values(Json::null()), [])
}

///|
test "prepared wildcard recursion threshold retains all nested values" {
  for depth in [15, 16, 17, 64] {
    let mut doc = Json::number(6)
    let b = StringBuilder()
    b.write_char('$')
    for _ in 0..<depth {
      doc = Json::array([doc])
      b.write_string("[*]")
    }
    let p = @jsonpath.prepare_values(b.to_string())
    assert_eq(p.eval_values(doc), [Json::number(6)])
    assert_eq(p.eval_values(Json::null()), [])
  }
}

///|
test "prepared slice and wildcard see mutation of the same underlying document" {
  let values : Array[Json] = [Json::number(1), Json::number(2)]
  let doc = Json::array(values)
  let p = @jsonpath.prepare_values("$[::-1,0]")
  assert_eq(p.eval_values(doc), [
    Json::number(2),
    Json::number(1),
    Json::number(1),
  ])
  values.push(Json::number(3))
  assert_eq(p.eval_values(doc), [
    Json::number(3),
    Json::number(2),
    Json::number(1),
    Json::number(1),
  ])
  values.truncate(1)
  assert_eq(p.eval_values(doc), [Json::number(1), Json::number(1)])
  values.truncate(0)
  assert_eq(p.eval_values(doc), [])
  let members : Map[String, Json] = {
    "z": Json::number(1),
    "a": Json::number(2),
    "b": Json::number(3),
  }
  let obj = Json::object(members)
  let wildcard = @jsonpath.prepare_values("$[*]")
  assert_eq(wildcard.eval_values(obj), [
    Json::number(1),
    Json::number(2),
    Json::number(3),
  ])
  members.remove("a")
  members["a"] = Json::number(4)
  let result = wildcard.eval_values(obj)
  assert_eq(result, [Json::number(1), Json::number(3), Json::number(4)])
  result.truncate(0)
  assert_eq(wildcard.eval_values(obj), [
    Json::number(1),
    Json::number(3),
    Json::number(4),
  ])
}
