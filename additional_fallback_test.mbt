///|
test "absolute and multi-name singular comparisons use normal evaluation" {
  let d = @json.parse(
    "{\"type\":\"array\",\"items\":[{\"nested\":{\"type\":\"array\"},\"id\":1},{\"nested\":{\"type\":\"other\"},\"id\":2},{\"nested\":{},\"id\":3}]}",
  )
  assert_eq(@jsonpath.query_values("$.items[?$.type=='array' && @.id].id", d), [
    Json::number(1),
    Json::number(2),
    Json::number(3),
  ])
  assert_eq(
    @jsonpath.query_values("$.items[?@.nested.type=='array' && @.id].id", d),
    [Json::number(1)],
  )
  let a = @json.parse("[[\"array\",1],[\"other\",2],[],[\"array\",null]]")
  assert_eq(@jsonpath.query_values("$[?@[0]=='array' && @[1]][1]", a), [
    Json::number(1),
    Json::null(),
  ])
}

///|
test "public mutable empty and single branch conjunction" {
  let d = @json.parse(
    "[{\"tag\":\"array\",\"id\":1},{\"tag\":\"other\",\"id\":2}]",
  )
  let q = @jsonpath.parse("$[?@.tag=='array' && @.id].id")
  guard q.segments[0]
    is @jsonpath.Segment::Child(
      [@jsonpath.Selector::Filter(@jsonpath.LogicalExpr::And(branches))],
    ) else {
    abort("shape")
  }
  ignore(branches.pop())
  assert_eq(q.eval_values(d), [Json::number(1)])
  ignore(branches.pop())
  assert_eq(q.eval_values(d), [Json::number(1), Json::number(2)])
}
