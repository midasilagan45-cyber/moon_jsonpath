///|
fn nested_filter_body(
  depth : Int32,
  left : String,
  leaf : String,
  right : String,
) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_string(left)
  }
  b.write_string(leaf)
  for _ in 0..<depth {
    b.write_string(right)
  }
  b.to_string()
}

///|
fn nested_filter_document(depth : Int32) -> Json {
  let mut good = Json::object({ "score": Json::number(3) })
  let mut bad = Json::object({ "score": Json::number(9) })
  for _ in 0..<depth {
    good = Json::array([good])
    bad = Json::array([bad])
  }
  Json::object({ "limit": Json::number(7), "items": Json::array([good, bad]) })
}

///|
test "2000 nested actual filters preserve @ and root context" {
  let depth = 2000
  let query = "$.items[?" +
    nested_filter_body(depth, "@[?", "@.score < $.limit", "]") +
    "]"
  let compiled = @jsonpath.parse(query)
  assert_eq(compiled.eval_paths(nested_filter_document(depth)), [
    "$['items'][0]",
  ])
}

///|
test "1200 nested filter queries inside NodesType count arguments" {
  let depth = 1200
  let query = "$.items[?" +
    nested_filter_body(depth, "count(@[?", "@.score < $.limit", "]) > 0") +
    "]"
  assert_eq(@jsonpath.query_paths(query, nested_filter_document(depth)), [
    "$['items'][0]",
  ])
}

///|
test "deep nested invalid selector preserves innermost static diagnostic" {
  let depth = 2000
  let query = "$[?" + nested_filter_body(depth, "@[?", "length(@)", "]") + "]"
  let err : @jsonpath.JsonPathError? = try {
    ignore(@jsonpath.parse(query))
    None
  } catch {
    e => Some(e)
  }
  assert_eq(
    err,
    Some(
      @jsonpath.JsonPathError::TypeError(
        3 + 3 * depth,
        "function 'length' returns ValueType and cannot be used directly as a test expression",
      ),
    ),
  )
}
