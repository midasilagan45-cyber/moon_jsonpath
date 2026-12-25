///|
fn path_is_single_child(selectors : Array[Selector]) -> Bool {
  selectors.length() == 1 &&
  (selectors[0] is Selector::Name(_) || selectors[0] is Selector::Index(_))
}

///|
// Single segments already take only the final path snapshots. For shallow
// child-only queries ending in fan-out, the final output dominates and the
// direct loops avoid per-selection continuation overhead. A descendant is
// not necessarily shallow even when there are few query segments.
fn path_span_eligible(
  segments : Array[Segment],
  start : Int32,
  end : Int32,
) -> Bool {
  if end - start <= 1 {
    return false
  }
  if end - start <= 8 &&
    segments[end - 1] is Segment::Child(selectors) &&
    !path_is_single_child(selectors) {
    for i in start..<end {
      if segments[i] is Segment::Descendant(_) {
        return true
      }
    }
    return false
  }
  true
}

///|
fn path_stream_eligible(segments : Array[Segment]) -> Bool {
  path_span_eligible(segments, 0, segments.length()) &&
  filter_free_segments(segments)
}

///|
// The callback/continuation boundary is hot for common short child-only
// relative arguments. Keep their direct evaluation; a descendant stage or
// a longer chain can avoid much larger transient paths.
fn path_stream_argument_eligible(segments : Array[Segment]) -> Bool {
  if segments.length() >= 4 {
    return path_stream_eligible(segments)
  }
  if segments.length() <= 1 {
    return false
  }
  for segment in segments {
    if segment is Segment::Descendant(_) {
      return path_stream_eligible(segments)
    }
  }
  false
}

///|
// Filter-free path production uses one private mutable trail. A stage cursor
// records the length of its current visit prefix, never a public Path array.
// Returning to a stage truncates the trail to that prefix before taking its
// next selection. Only final results become independent NormalizedPaths.
priv struct PathSliceCursor {
  values : Array[Json]
  plan : SlicePlan
  mut index : Int64
}

///|
priv enum PathSelectionCursor {
  Children(DescentFrame)
  SliceItems(PathSliceCursor)
}

///|
fn PathSelectionCursor::next(
  self : PathSelectionCursor,
) -> (PathSegment, Json)? {
  match self {
    Children(cursor) => cursor.next()
    SliceItems(cursor) => {
      let i = cursor.index
      if cursor.plan.contains(i) {
        cursor.index = i + cursor.plan.step
        Some((PathSegment::Index(i.to_int()), cursor.values[i.to_int()]))
      } else {
        None
      }
    }
  }
}

///|
fn select_single_step(
  selector : Selector,
  value : Json,
  trail : Array[PathSegment],
) -> Json? {
  match selector {
    Selector::Name(name) =>
      match value {
        Json::Object(obj) =>
          match obj.get(name) {
            Some(found) => {
              trail.push(PathSegment::Name(name))
              Some(found)
            }
            None => None
          }
        _ => None
      }
    Selector::Index(index) =>
      match value {
        Json::Array(values) => {
          let i = normalize_index(index, values.length().to_int64())
          if i >= 0 && i < values.length().to_int64() {
            let at = i.to_int()
            trail.push(PathSegment::Index(at))
            Some(values[at])
          } else {
            None
          }
        }
        _ => None
      }
    _ => abort("internal: expected path-producing single selector")
  }
}

///|
priv struct PathStageCursor {
  selectors : Array[Selector]
  base_depth : Int32
  mut visit_depth : Int32
  mut visit : Json?
  mut next_selector : Int32
  mut selected : PathSelectionCursor?
  descendants : Array[DescentFrame]?
}

///|
fn PathStageCursor::new(
  segment : Segment,
  value : Json,
  depth : Int32,
) -> PathStageCursor {
  let selectors = match segment {
    Segment::Child(selectors) | Segment::Descendant(selectors) => selectors
  }
  {
    selectors,
    base_depth: depth,
    visit_depth: depth,
    visit: Some(value),
    next_selector: 0,
    selected: None,
    descendants: match segment {
      Segment::Child(_) => None
      Segment::Descendant(_) => Some([])
    },
  }
}

///|
fn PathStageCursor::advance_visit(
  self : PathStageCursor,
  value : Json,
  trail : Array[PathSegment],
) -> Unit {
  self.visit = None
  self.next_selector = 0
  if self.descendants is Some(frames) {
    match descent_cursor(value) {
      Some(children) => frames.push(children)
      None => if trail.length() > self.base_depth { ignore(trail.pop()) }
    }
    while frames.last() is Some(cursor) {
      match cursor.next() {
        Some((step, child)) => {
          trail.push(step)
          self.visit = Some(child)
          self.visit_depth = trail.length()
          return
        }
        None => {
          ignore(frames.pop())
          if trail.length() > self.base_depth {
            ignore(trail.pop())
          }
        }
      }
    }
  }
}

///|
fn PathStageCursor::next(
  self : PathStageCursor,
  trail : Array[PathSegment],
) -> Json? {
  // Deeper stages can extend this prefix, but cannot alter it. The sibling
  // selection starts from precisely the saved visit, including descent.
  trail.truncate(self.visit_depth)
  while self.visit is Some(value) {
    if self.selected is Some(cursor) {
      match cursor.next() {
        Some((step, child)) => {
          trail.push(step)
          return Some(child)
        }
        None => self.selected = None
      }
    }
    if self.next_selector == self.selectors.length() {
      self.advance_visit(value, trail)
    } else {
      let selector = self.selectors[self.next_selector]
      self.next_selector += 1
      match selector {
        Selector::Name(_) | Selector::Index(_) =>
          if select_single_step(selector, value, trail) is Some(child) {
            return Some(child)
          }
        Selector::Wildcard =>
          if descent_cursor(value) is Some(cursor) {
            self.selected = Some(Children(cursor))
          }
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
          abort("internal: filter passed to pure path cursor")
      }
    }
  }
  None
}

///|
priv struct ResumePathStage {
  index : Int32
  cursor : PathStageCursor
}

///|
fn start_path_stage(
  segment : Segment,
  value : Json,
  index : Int32,
  trail : Array[PathSegment],
  pending : Array[ResumePathStage],
) -> Json? {
  let cursor = PathStageCursor::new(segment, value, trail.length())
  match cursor.next(trail) {
    Some(child) => {
      pending.push({ index, cursor, })
      Some(child)
    }
    None => None
  }
}

///|
fn collect_path_span(
  segments : Array[Segment],
  start : Int32,
  end : Int32,
  root : Json,
  trail : Array[PathSegment],
  out : Array[Node],
) -> Unit {
  let pending : Array[ResumePathStage] = []
  for value = root, index = start {
    if index == end {
      // No suspended stages means this is the last result. In this case
      // ownership of the otherwise-private trail can be transferred safely.
      if pending.is_empty() {
        out.push({ value, path: { segments: trail, }, })
        break
      }
      out.push({ value, path: { segments: trail.copy(), }, })
    } else {
      let segment = segments[index]
      let next = match segment {
        Segment::Child(selectors) if selectors.length() == 1 =>
          match selectors[0] {
            Selector::Name(_) | Selector::Index(_) =>
              select_single_step(selectors[0], value, trail)
            _ => start_path_stage(segment, value, index, trail, pending)
          }
        _ => start_path_stage(segment, value, index, trail, pending)
      }
      if next is Some(child) {
        continue child, index + 1
      }
    }
    let mut resumed : (Json, Int32)? = None
    while pending.last() is Some(frame) {
      match frame.cursor.next(trail) {
        Some(child) => {
          resumed = Some((child, frame.index + 1))
          break
        }
        None => ignore(pending.pop())
      }
    }
    match resumed {
      Some((child, at)) => continue child, at
      None => break
    }
  }
}

///|
fn collect_path_stream(segments : Array[Segment], root : Json) -> Array[Node] {
  let out : Array[Node] = []
  collect_path_span(segments, 0, segments.length(), root, [], out)
  out
}
