///|
fn reduced_query_result(
  expected : FuncType,
  value : Json?,
  stock_count : Bool,
) -> FuncValue {
  if stock_count {
    return count_result(if value is Some(_) { 1 } else { 0 })
  }
  match expected {
    FuncType::LogicalType => FuncValue::Logical(value is Some(_))
    FuncType::ValueType => FuncValue::Value(value)
    FuncType::NodesType => abort("internal: NodesType needs actual nodes")
  }
}

///|
// A filter test or a runtime ValueType/LogicalType argument cannot observe a
// normalized path. Pure selectors cannot invoke a user function, so an
// existence result needs only the first match, and ValueType only the first
// two (duplicate matches count separately). Do not infer purity from function
// names or the parse-time signature: callers can replace registry specs.
fn try_reduce_filter_query(
  fq : FilterQuery,
  root : Json,
  current : Json,
  expected : FuncType,
  stock_count~ : Bool = false,
) -> FuncValue? {
  if expected is FuncType::NodesType && !stock_count {
    return None
  }
  let base = if fq.relative { current } else { root }
  let mut value = base
  // Most relative tests and scalar function arguments are singular. Walk
  // that prefix directly, without a path array or a general cursor.
  for i in 0..<fq.segments.length() {
    match fq.segments[i] {
      Segment::Child(selectors) if selectors.length() == 1 =>
        match selectors[0] {
          Selector::Name(_) | Selector::Index(_) => {
            match select_single_value(selectors[0], value) {
              Some(found) => value = found
              None =>
                // No later selector (even a filter) has an input to visit.
                return Some(reduced_query_result(expected, None, stock_count))
            }
            continue
          }
          Selector::Wildcard if stock_count && i + 1 == fq.segments.length() =>
            return Some(
              count_result(
                match value {
                  Json::Array(a) => a.length()
                  Json::Object(o) => o.length()
                  _ => 0
                },
              ),
            )
          _ => ()
        }
      _ => ()
    }
    if stock_count {
      return None
    }
    // A filter can execute callbacks on later matches or mutate subsequent
    // inputs. Retain the full breadth-by-segment evaluator whenever there's
    // a potentially reachable filter, even after a first/second match.
    // The prefix is already proven singular and has been selected once.
    // Check only the unvisited suffix. For a long prefix, copy the shorter
    // suffix of AST references and continue from its input. Otherwise
    // replay the shorter pure prefix; this avoids copying a long query for
    // each row and keeps the existing value cursor implementation unchanged.
    for j in i..<fq.segments.length() {
      if segment_has_filter(fq.segments[j]) {
        return None
      }
    }
    let stream = if i > 0 && fq.segments.length() - i <= i {
      ValueQueryCursor::new(fq.segments[i:].to_owned(), value)
    } else {
      ValueQueryCursor::new(fq.segments, base)
    }
    let first = stream.next()
    if expected is FuncType::ValueType &&
      first is Some(_) &&
      stream.next() is Some(_) {
      return Some(FuncValue::Value(None))
    }
    return Some(reduced_query_result(expected, first, stock_count))
  }
  // Includes the zero-segment relative/absolute root, even JSON null.
  Some(reduced_query_result(expected, Some(value), stock_count))
}

///|
fn count_result(n : Int32) -> FuncValue {
  FuncValue::Value(Some(Json::number(n.to_double())))
}

///|
// The actual immutable built-in spec alone may observe cardinality instead
// of a Nodes result. Reuse the same callback-free singular prefix scanner.
fn try_stock_count(
  spec : FuncSpec,
  args : Array[FunctionArg],
  root : Json,
  current : Json,
) -> FuncValue? {
  if !spec.standard_count ||
    spec.return_type != FuncType::ValueType ||
    spec.param_types.length() != 1 ||
    spec.param_types[0] != FuncType::NodesType ||
    args.length() != 1 {
    return None
  }
  match args[0] {
    FunctionArg::FilterQuery(fq) =>
      try_reduce_filter_query(
        fq,
        root,
        current,
        FuncType::NodesType,
        stock_count=true,
      )
    _ => None
  }
}
