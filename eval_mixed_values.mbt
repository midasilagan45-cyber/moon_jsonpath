///|
// Top-level value-only evaluation must retain every callback and each
// selected occurrence, but needs no outer NormalizedPath. Function argument
// evaluation still produces real Node paths when its runtime type requires it.
fn eval_value_selector(
  sel : Selector,
  value : Json,
  root : Json,
  registry : FuncRegistry,
  out : Array[Json],
) -> Unit {
  match sel {
    Selector::Name(_) | Selector::Index(_) =>
      if select_single_value(sel, value) is Some(child) {
        out.push(child)
      }
    Selector::Wildcard =>
      match value {
        Json::Array(arr) =>
          for child in arr {
            out.push(child)
          }
        Json::Object(obj) =>
          for _, child in obj {
            out.push(child)
          }
        _ => ()
      }
    Selector::Slice(start, end, step) =>
      if value is Json::Array(arr) {
        if slice_plan(arr.length().to_int64(), start, end, step) is Some(plan) {
          let mut i = plan.start
          while plan.contains(i) {
            out.push(arr[i.to_int()])
            i += plan.step
          }
        }
      }
    Selector::Filter(expr) =>
      match value {
        Json::Array(arr) =>
          for i = 0; i < arr.length(); i = i + 1 {
            if eval_logical(expr, root, arr[i], registry) && i < arr.length() {
              // Like path-producing selection, read the actual slot after
              // invocation, even if a host callback replaced its contents.
              out.push(arr[i])
            }
          }
        Json::Object(obj) =>
          for _, child in obj {
            if eval_logical(expr, root, child, registry) {
              out.push(child)
            }
          }
        _ => ()
      }
  }
}

///|
fn eval_value_descendant(
  selectors : Array[Selector],
  start : Json,
  root : Json,
  registry : FuncRegistry,
  out : Array[Json],
) -> Unit {
  let frames : Array[ValueChildCursor] = []
  for sel in selectors {
    eval_value_selector(sel, start, root, registry, out)
  }
  if value_children(start) is Some(children) {
    frames.push(children)
  }
  while frames.last() is Some(cursor) {
    match cursor.next() {
      Some(child) => {
        for sel in selectors {
          eval_value_selector(sel, child, root, registry, out)
        }
        if value_children(child) is Some(children) {
          frames.push(children)
        }
      }
      None => ignore(frames.pop())
    }
  }
}

///|
fn eval_mixed_values(
  segments : Array[Segment],
  root : Json,
  registry : FuncRegistry,
  stop : Int32,
) -> Array[Json] {
  let mut current = [root]
  // A filter callback can truncate the public segment array. Finish the
  // active stage, but never resume past either the barrier or the live end.
  for i = 0; i < stop && i < segments.length(); i = i + 1 {
    let next : Array[Json] = []
    match segments[i] {
      Segment::Child(selectors) =>
        for value in current {
          for sel in selectors {
            eval_value_selector(sel, value, root, registry, next)
          }
        }
      Segment::Descendant(selectors) =>
        for value in current {
          eval_value_descendant(selectors, value, root, registry, next)
        }
    }
    current = next
    if current.is_empty() {
      break
    }
  }
  current
}

///|
fn first_after_filters(
  segments : Array[Segment],
  root : Json,
  registry : FuncRegistry,
) -> Json? {
  // The caller already found at least one filter. Carry out every stage
  // through the last filter (and any sibling selectors) first. Only the
  // callback-free suffix may stop at the first complete result.
  let mut end = segments.length()
  while end > 0 && !segment_has_filter(segments[end - 1]) {
    end -= 1
  }
  if first_single_callback_free_filter(segments, end - 1, root) is Some(result) {
    return result
  }
  let values = eval_mixed_values(segments, root, registry, end)
  if end >= segments.length() {
    return values.get(0)
  }
  let suffix = segments[end:].to_owned()
  for value in values {
    if ValueQueryCursor::new(suffix, value).next() is Some(found) {
      return Some(found)
    }
  }
  None
}
