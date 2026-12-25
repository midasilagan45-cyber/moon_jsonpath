///|
// Recognize only the measured direct relative member/literal comparison.
// This shape cannot invoke a registry extension. Delegate comparison to
// the common evaluator so Nothing, null, numeric and Unicode semantics stay
// identical, including when the literal is on the left.
priv struct FirstMemberComparison {
  name : String
  op : CmpOp
  literal : Json
  reversed : Bool
}

///|
fn first_member_comparison(expr : LogicalExpr) -> FirstMemberComparison? {
  match expr {
    LogicalExpr::Cmp(
      Comparable::SingularQuery(q),
      op,
      Comparable::Literal(literal),
    ) =>
      if q.relative && q.segments is [SingularSegment::Name(name)] {
        Some({ name, op, literal, reversed: false, })
      } else {
        None
      }
    LogicalExpr::Cmp(
      Comparable::Literal(literal),
      op,
      Comparable::SingularQuery(q),
    ) =>
      if q.relative && q.segments is [SingularSegment::Name(name)] {
        Some({ name, op, literal, reversed: true, })
      } else {
        None
      }
    _ => None
  }
}

///|
fn FirstMemberComparison::accepts(
  self : FirstMemberComparison,
  child : Json,
) -> Bool {
  let actual = match child {
    Json::Object(obj) => obj.get(self.name)
    _ => None
  }
  if self.reversed {
    eval_cmp(Some(self.literal), self.op, actual)
  } else {
    eval_cmp(actual, self.op, Some(self.literal))
  }
}

///|
fn first_deterministic_suffix(
  segments : Array[Segment],
  begin : Int32,
  value : Json,
) -> Json? {
  let mut current = value
  for i in begin..<segments.length() {
    guard segments[i] is Segment::Child([selector]) else {
      abort("internal: expected deterministic child suffix")
    }
    match select_single_value(selector, current) {
      Some(child) => current = child
      None => return None
    }
  }
  Some(current)
}

///|
fn first_comparison_children(
  parent : Json,
  predicate : FirstMemberComparison,
  segments : Array[Segment],
  suffix_start : Int32,
) -> Json? {
  match parent {
    Json::Array(items) =>
      for child in items {
        if predicate.accepts(child) {
          if first_deterministic_suffix(segments, suffix_start, child)
            is Some(found) {
            return Some(found)
          }
        }
      }
    Json::Object(items) =>
      for _, child in items {
        if predicate.accepts(child) {
          if first_deterministic_suffix(segments, suffix_start, child)
            is Some(found) {
            return Some(found)
          }
        }
      }
    _ => ()
  }
  None
}

///|
// Some(None) is a valid no-match result. None requests the unchanged
// full-filter evaluator. The sole filter must be a child with one direct
// comparison and a deterministic name/index suffix. No function call is
// possible in it, and no earlier segment can contain a filter: therefore
// no user callback can mutate the document, registry or public AST while
// this optimization streams the prefix or evaluates subsequent children.
// Recheck the live query on every invocation rather than caching the proof.
fn first_single_callback_free_filter(
  segments : Array[Segment],
  filter_index : Int32,
  root : Json,
) -> Json?? {
  guard segments[filter_index] is Segment::Child([Selector::Filter(expr)]) else {
    return None
  }
  guard first_member_comparison(expr) is Some(predicate) else { return None }
  for i in 0..<filter_index {
    if segment_has_filter(segments[i]) {
      return None
    }
  }
  let begin = filter_index + 1
  for i in begin..<segments.length() {
    match segments[i] {
      Segment::Child([Selector::Name(_)])
      | Segment::Child([Selector::Index(_)]) => ()
      _ => return None
    }
  }
  if filter_index == 0 {
    return Some(first_comparison_children(root, predicate, segments, begin))
  }
  let prefix = ValueQueryCursor::new(segments[:filter_index].to_owned(), root)
  while prefix.next() is Some(parent) {
    if first_comparison_children(parent, predicate, segments, begin)
      is Some(found) {
      return Some(Some(found))
    }
  }
  Some(None)
}
