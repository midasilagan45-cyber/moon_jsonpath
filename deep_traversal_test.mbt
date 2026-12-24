///|
fn nested_leaf(depth : Int32, number : Int32) -> Json {
  let mut value = Json::object({ "wanted": Json::number(number.to_double()) })
  for i in 0..<depth {
    value = if i % 2 == 0 {
      Json::array([value])
    } else {
      Json::object({ "branch": value })
    }
  }
  value
}

///|
fn path_to_leaf(depth : Int32) -> String {
  let buf = StringBuilder()
  buf.write_char('$')
  for i = depth - 1; i >= 0; i = i - 1 {
    buf.write_string(if i % 2 == 0 { "[0]" } else { "['branch']" })
  }
  buf.write_string("['wanted']")
  buf.to_string()
}

///|
test "deep sparse descendant values and paths" {
  let depth = 4000
  let value = nested_leaf(depth, 42)
  let wanted = path_to_leaf(depth)
  assert_eq(@jsonpath.query_values("$..wanted", value), [Json::number(42)])
  assert_eq(@jsonpath.query_paths("$..wanted", value), [wanted])
  assert_eq(@jsonpath.query_paths("$..missing", value), [])
  assert_eq(@jsonpath.query_paths("$..['wanted','wanted']", value), [
    wanted, wanted,
  ])
}

///|
test "mixed descendant preorder, duplicates, and nonempty start path" {
  let input =
    #|{"box":[{"wanted":10,"branch":[{"wanted":11},{"wanted":12}]},{"wanted":13}],"outside":{"wanted":99}}
  let value = @json.parse(input)
  let expected = [
    "$['box'][0]['wanted']", "$['box'][0]['wanted']", "$['box'][0]['branch'][0]['wanted']",
    "$['box'][0]['branch'][0]['wanted']", "$['box'][0]['branch'][1]['wanted']", "$['box'][0]['branch'][1]['wanted']",
    "$['box'][1]['wanted']", "$['box'][1]['wanted']",
  ]
  assert_eq(
    @jsonpath.query_paths("$.box..['wanted','wanted']", value),
    expected,
  )
  assert_eq(
    @jsonpath.query_values("$.box..['wanted','wanted']", value),
    [10, 10, 11, 11, 12, 12, 13, 13].map(fn(n) { Json::number(n.to_double()) }),
  )
  assert_eq(@jsonpath.query_paths("$.box[0,0]..wanted", value), [
    "$['box'][0]['wanted']", "$['box'][0]['branch'][0]['wanted']", "$['box'][0]['branch'][1]['wanted']",
    "$['box'][0]['wanted']", "$['box'][0]['branch'][0]['wanted']", "$['box'][0]['branch'][1]['wanted']",
  ])
}

///|
test "deep structural equality and inequality in filter" {
  let first = nested_leaf(4000, 7)
  let second = nested_leaf(4000, 7)
  let different = nested_leaf(4000, 8)
  let doc = Json::array([
    Json::object({ "a": first, "b": second }),
    Json::object({ "a": first, "b": different }),
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a == @.b]", doc), ["$[0]"])
  assert_eq(@jsonpath.query_paths("$[?@.a != @.b]", doc), ["$[1]"])
}

///|
test "wide sparse descendant traversal keeps exact array order" {
  let count = 12000
  let rows : Array[Json] = []
  for i in 0..<count {
    rows.push(
      if i % 1000 == 0 {
        Json::object({ "wanted": Json::number(i.to_double()) })
      } else {
        Json::object({
          "nope": Json::array([Json::number(i.to_double()), Json::null()]),
        })
      },
    )
  }
  let doc = Json::array(rows)
  let got = @jsonpath.query_paths("$..wanted", doc)
  let expected : Array[String] = []
  for i = 0; i < count; i = i + 1000 {
    expected.push("$[\{i}]['wanted']")
  }
  assert_eq(got, expected)
}

///|
test "deep mixed selector order and path copies survive a descent" {
  let branch = nested_leaf(1200, 23)
  let data = Json::array([
    Json::object({ "wanted": Json::number(10), "branch": branch }),
    Json::object({ "wanted": Json::number(99) }),
  ])
  let deep_path = "$[0]['branch']" + path_to_leaf(1200)[1:].to_owned()
  assert_eq(@jsonpath.query_paths("$..wanted", data), [
    "$[0]['wanted']", deep_path, "$[1]['wanted']",
  ])
}

///|
test "descendant self, empty containers, reverse slices and mixed union" {
  let data = @json.parse("[[1,2],[],[3,4],{},null]")
  assert_eq(@jsonpath.query_paths("$..[0,::-1]", data), [
    "$[0]", "$[4]", "$[3]", "$[2]", "$[1]", "$[0]", "$[0][0]", "$[0][1]", "$[0][0]",
    "$[2][0]", "$[2][1]", "$[2][0]",
  ])
  assert_eq(@jsonpath.query_paths("$..missing", data), [])
}

///|
test "nested equality preserves object keys, array order and Nothing semantics" {
  let data = @json.parse(
    (
      #|[{"a":{"one":[1,2],"two":null},"b":{"two":null,"one":[1,2]}},{"a":{"one":1},"b":{"two":1}},{"a":[1,2],"b":[2,1]},{"a":null,"b":null},{"a":null},{}]
    ),
  )
  assert_eq(@jsonpath.query_paths("$[?@.a == @.b]", data), [
    "$[0]", "$[3]", "$[5]",
  ])
  assert_eq(@jsonpath.query_paths("$[?@.a != @.b]", data), [
    "$[1]", "$[2]", "$[4]",
  ])
}

///|
test "multiple descendant segments keep distinct returned paths" {
  let doc = @json.parse(
    "[{\"ok\":true,\"child\":[{\"ok\":false},{\"ok\":true}]},{\"ok\":true}]",
  )
  let paths = @jsonpath.query_paths("$..child..ok", doc)
  assert_eq(paths, ["$[0]['child'][0]['ok']", "$[0]['child'][1]['ok']"])
  assert_eq(@jsonpath.query_paths("$..[?@.ok == true]", doc), [
    "$[0]", "$[1]", "$[0]['child'][1]",
  ])
}
