///|
test "filter reduction admits only unobservable paths and no reachable filter" {
  let doc = Json::object({ "a": Json::array([Json::null()]) })
  let single : FilterQuery = {
    relative: true,
    segments: [
      Segment::Child([Selector::Name("a")]),
      Segment::Child([Selector::Index(-1)]),
    ],
  }
  assert_eq(
    try_reduce_filter_query(single, doc, doc, FuncType::ValueType),
    Some(FuncValue::Value(Some(Json::null()))),
  )
  assert_eq(
    try_reduce_filter_query(single, doc, doc, FuncType::LogicalType),
    Some(FuncValue::Logical(true)),
  )
  assert_eq(
    try_reduce_filter_query(single, doc, doc, FuncType::NodesType),
    None,
  )
  let duplicate : FilterQuery = {
    relative: true,
    segments: [
      Segment::Child([Selector::Name("a")]),
      Segment::Child([Selector::Index(0), Selector::Index(0)]),
    ],
  }
  assert_eq(
    try_reduce_filter_query(duplicate, doc, doc, FuncType::ValueType),
    Some(FuncValue::Value(None)),
  )
  let predicate = Selector::Filter(
    LogicalExpr::Test(TestExpr::FilterQuery({ relative: true, segments: [], })),
  )
  let reachable : FilterQuery = {
    relative: true,
    segments: [
      Segment::Child([Selector::Name("a")]),
      Segment::Child([predicate]),
    ],
  }
  assert_eq(
    try_reduce_filter_query(reachable, doc, doc, FuncType::LogicalType),
    None,
  )
  assert_eq(
    try_reduce_filter_query(reachable, doc, doc, FuncType::ValueType),
    None,
  )
  let dead : FilterQuery = {
    relative: true,
    segments: [
      Segment::Child([Selector::Name("missing")]),
      Segment::Child([predicate]),
    ],
  }
  assert_eq(
    try_reduce_filter_query(dead, doc, doc, FuncType::LogicalType),
    Some(FuncValue::Logical(false)),
  )
  assert_eq(
    try_reduce_filter_query(dead, doc, doc, FuncType::ValueType),
    Some(FuncValue::Value(None)),
  )
}
