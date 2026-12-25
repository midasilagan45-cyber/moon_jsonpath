///|
// Filters are the only selectors that can evaluate a logical expression or
// invoke a user registry extension. Pure streams never contain a filter;
// mixed queries materialize every filter barrier in breadth-by-segment order.
fn filter_free_segments(segments : Array[Segment]) -> Bool {
  for segment in segments {
    if segment_has_filter(segment) {
      return false
    }
  }
  true
}

///|
priv struct ValueArrayCursor {
  values : Array[Json]
  mut index : Int32
}

///|
priv struct ValueSliceCursor {
  values : Array[Json]
  plan : SlicePlan
  mut index : Int64
}

///|
priv enum ValueChildCursor {
  ArrayItems(ValueArrayCursor)
  ObjectItems(Iter[(String, Json)])
  SliceItems(ValueSliceCursor)
}

///|
fn ValueChildCursor::next(self : ValueChildCursor) -> Json? {
  match self {
    ArrayItems(cursor) => {
      let i = cursor.index
      if i < cursor.values.length() {
        cursor.index = i + 1
        Some(cursor.values[i])
      } else {
        None
      }
    }
    ObjectItems(cursor) =>
      match cursor.next() {
        Some((_, value)) => Some(value)
        None => None
      }
    SliceItems(cursor) => {
      let i = cursor.index
      if cursor.plan.contains(i) {
        cursor.index = i + cursor.plan.step
        Some(cursor.values[i.to_int()])
      } else {
        None
      }
    }
  }
}

///|
fn value_children(value : Json) -> ValueChildCursor? {
  match value {
    Json::Array(values) if !values.is_empty() =>
      Some(ArrayItems({ values, index: 0, }))
    Json::Object(obj) if !obj.is_empty() => Some(ObjectItems(obj.iter()))
    _ => None
  }
}

///|
fn select_single_value(sel : Selector, value : Json) -> Json? {
  match sel {
    Selector::Name(key) =>
      match value {
        Json::Object(obj) => obj.get(key)
        _ => None
      }
    Selector::Index(index) =>
      match value {
        Json::Array(values) => {
          let i = normalize_index(index, values.length().to_int64())
          if i >= 0 && i < values.length().to_int64() {
            Some(values[i.to_int()])
          } else {
            None
          }
        }
        _ => None
      }
    _ => abort("internal: expected a single name or index selector")
  }
}

///|
priv struct ValueStageCursor {
  selectors : Array[Selector]
  mut visit : Json?
  mut next_selector : Int32
  mut selected : ValueChildCursor?
  // Descendant stages walk pre-order. Child stages have no descent stack.
  descendants : Array[ValueChildCursor]?
}

///|
fn ValueStageCursor::new(segment : Segment, value : Json) -> ValueStageCursor {
  match segment {
    Segment::Child(selectors) =>
      {
        selectors,
        visit: Some(value),
        next_selector: 0,
        selected: None,
        descendants: None,
      }
    Segment::Descendant(selectors) =>
      {
        selectors,
        visit: Some(value),
        next_selector: 0,
        selected: None,
        descendants: Some([]),
      }
  }
}

///|
fn ValueStageCursor::advance_visit(
  self : ValueStageCursor,
  value : Json,
) -> Unit {
  self.visit = None
  self.next_selector = 0
  if self.descendants is Some(frames) {
    if value_children(value) is Some(children) {
      frames.push(children)
    }
    while frames.last() is Some(cursor) {
      match cursor.next() {
        Some(child) => {
          self.visit = Some(child)
          return
        }
        None => ignore(frames.pop())
      }
    }
  }
}

///|
fn ValueStageCursor::next(self : ValueStageCursor) -> Json? {
  while self.visit is Some(value) {
    if self.selected is Some(cursor) {
      match cursor.next() {
        Some(child) => return Some(child)
        None => self.selected = None
      }
    }
    if self.next_selector == self.selectors.length() {
      self.advance_visit(value)
    } else {
      let sel = self.selectors[self.next_selector]
      self.next_selector += 1
      match sel {
        Selector::Name(_) | Selector::Index(_) =>
          if select_single_value(sel, value) is Some(child) {
            return Some(child)
          }
        Selector::Wildcard => self.selected = value_children(value)
        Selector::Slice(start, end, step) =>
          if value is Json::Array(values) {
            if slice_plan(values.length().to_int64(), start, end, step)
              is Some(plan) {
              self.selected = Some(
                SliceItems({ values, plan, index: plan.start, }),
              )
            }
          }
        Selector::Filter(_) =>
          abort("internal: filter passed to pure value cursor")
      }
    }
  }
  None
}

///|
priv struct ResumeValueStage {
  segment_index : Int32
  cursor : ValueStageCursor
}

///|
priv struct ValueQueryCursor {
  segments : Array[Segment]
  mut root_pending : Json?
  pending : Array[ResumeValueStage]
}

///|
fn ValueQueryCursor::new(
  segments : Array[Segment],
  root : Json,
) -> ValueQueryCursor {
  { segments, root_pending: Some(root), pending: [], }
}

///|
fn ValueQueryCursor::next_input(self : ValueQueryCursor) -> (Json, Int32)? {
  if self.root_pending is Some(root) {
    self.root_pending = None
    return Some((root, 0))
  }
  while self.pending.last() is Some(frame) {
    match frame.cursor.next() {
      Some(value) => return Some((value, frame.segment_index + 1))
      None => ignore(self.pending.pop())
    }
  }
  None
}

///|
fn ValueQueryCursor::start_stage(
  self : ValueQueryCursor,
  segment : Segment,
  index : Int32,
  value : Json,
) -> Json? {
  let cursor = ValueStageCursor::new(segment, value)
  match cursor.next() {
    Some(child) => {
      self.pending.push({ segment_index: index, cursor, })
      Some(child)
    }
    None => None
  }
}

///|
fn ValueQueryCursor::next(self : ValueQueryCursor) -> Json? {
  match self.next_input() {
    None => None
    Some((start, start_index)) =>
      // Each stage is the same ordered concatenation as the full evaluator.
      // Lazy nested iteration composes these pure lists in the same order.
      // Singular child selectors can tail-walk without allocating a cursor.
      for value = start, index = start_index {
        if index == self.segments.length() {
          break Some(value)
        }
        let segment = self.segments[index]
        let next = match segment {
          Segment::Child(selectors) if selectors.length() == 1 =>
            match selectors[0] {
              Selector::Name(_) | Selector::Index(_) =>
                select_single_value(selectors[0], value)
              _ => self.start_stage(segment, index, value)
            }
          _ => self.start_stage(segment, index, value)
        }
        match next {
          Some(child) => continue child, index + 1
          None =>
            match self.next_input() {
              Some((resumed, at)) => continue resumed, at
              None => break None
            }
        }
      }
  }
}

///|
fn collect_value_stream(segments : Array[Segment], root : Json) -> Array[Json] {
  let stream = ValueQueryCursor::new(segments, root)
  let values : Array[Json] = []
  while stream.next() is Some(value) {
    values.push(value)
  }
  values
}
