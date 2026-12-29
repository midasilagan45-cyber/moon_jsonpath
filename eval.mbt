///|
fn normalize_index(i : Int64, len : Int64) -> Int64 {
  if i >= 0 {
    i
  } else {
    len + i
  }
}

///|
fn clamp(val : Int64, lo : Int64, hi : Int64) -> Int64 {
  if val < lo {
    lo
  } else if val > hi {
    hi
  } else {
    val
  }
}

///|
// Shared RFC 9535 slice arithmetic for path-producing and value-only
// selectors. Keep all normalization/steps in Int64 until indexing.
priv struct SlicePlan {
  start : Int64
  stop : Int64
  step : Int64
}

///|
fn slice_plan(
  len : Int64,
  start_opt : Int64?,
  end_opt : Int64?,
  step_opt : Int64?,
) -> SlicePlan? {
  let step = step_opt.unwrap_or(1)
  if step == 0 {
    return None
  }
  let default_start : Int64 = if step >= 0 { 0 } else { len - 1 }
  let default_end = if step >= 0 { len } else { -len - 1 }
  let n_start = normalize_index(start_opt.unwrap_or(default_start), len)
  let n_end = normalize_index(end_opt.unwrap_or(default_end), len)
  if step > 0 {
    Some({ start: clamp(n_start, 0, len), stop: clamp(n_end, 0, len), step, })
  } else {
    Some({
      start: clamp(n_start, -1, len - 1),
      stop: clamp(n_end, -1, len - 1),
      step,
    })
  }
}

///|
fn SlicePlan::contains(self : SlicePlan, index : Int64) -> Bool {
  if self.step > 0 {
    index < self.stop
  } else {
    index > self.stop
  }
}

///|
priv struct EqualityArrayCursor {
  lhs : Array[Json]
  rhs : Array[Json]
  mut index : Int32
}

///|
priv enum EqualityFrame {
  Arrays(EqualityArrayCursor)
  Objects(Iter[(String, Json)], Map[String, Json])
}

///|
// None asks the iterative structural evaluator to visit a pair of containers.
// Scalars, including mismatched types, can be compared without a frame.
fn scalar_json_equal(a : Json, b : Json) -> Bool? {
  match (a, b) {
    (Json::Null, Json::Null)
    | (Json::True, Json::True)
    | (Json::False, Json::False) => Some(true)
    (Json::Number(x, ..), Json::Number(y, ..)) => Some(x == y)
    (Json::String(x), Json::String(y)) => Some(x == y)
    (Json::Array(_), Json::Array(_)) | (Json::Object(_), Json::Object(_)) =>
      None
    _ => Some(false)
  }
}

///|
/// Deep structural equality of JSON values per RFC 9535 §2.3.5.2.2.
fn json_equal(a : Json, b : Json) -> Bool {
  // Each frame is a cursor over one pair of containers. Unlike pushing all
  // child pairs at once, this uses space proportional to nesting depth.
  let pending : Array[EqualityFrame] = []
  for x = a, y = b {
    match (x, y) {
      (Json::Null, Json::Null)
      | (Json::True, Json::True)
      | (Json::False, Json::False) => ()
      (Json::Number(x, ..), Json::Number(y, ..)) => if x != y { return false }
      (Json::String(x), Json::String(y)) => if x != y { return false }
      (Json::Array(xs), Json::Array(ys)) => {
        if xs.length() != ys.length() {
          return false
        }
        // A singleton has no suspended siblings, so tail-walk without a frame.
        if xs.length() == 1 {
          continue xs[0], ys[0]
        }
        if !xs.is_empty() {
          pending.push(Arrays({ lhs: xs, rhs: ys, index: 0, }))
        }
      }
      (Json::Object(xm), Json::Object(ym)) => {
        if xm.length() != ym.length() {
          return false
        }
        if xm.length() == 1 {
          let (key, value) = xm.iter().next().unwrap()
          match ym.get(key) {
            Some(other) => continue value, other
            None => return false
          }
        }
        if !xm.is_empty() {
          pending.push(Objects(xm.iter(), ym))
        }
      }
      _ => return false
    }
    let mut next : (Json, Json)? = None
    while pending.last() is Some(frame) {
      match frame {
        Arrays(cursor) => {
          // Scan scalar siblings together; only a nested container pair
          // needs to suspend this cursor and return to the outer DFS.
          while cursor.index < cursor.lhs.length() {
            let i = cursor.index
            cursor.index = i + 1
            let x = cursor.lhs[i]
            let y = cursor.rhs[i]
            match scalar_json_equal(x, y) {
              Some(true) => ()
              Some(false) => return false
              None => {
                next = Some((x, y))
                if cursor.index == cursor.lhs.length() {
                  ignore(pending.pop())
                }
                break
              }
            }
          }
          if next is Some(_) {
            break
          }
        }
        Objects(cursor, other) => {
          while cursor.next() is Some((key, x)) {
            match other.get(key) {
              Some(y) =>
                match scalar_json_equal(x, y) {
                  Some(true) => ()
                  Some(false) => return false
                  None => {
                    next = Some((x, y))
                    break
                  }
                }
              None => return false
            }
          }
          if next is Some(_) {
            break
          }
        }
      }
      ignore(pending.pop())
    }
    match next {
      Some((x, y)) => continue x, y
      None => break true
    }
  }
}

///|
/// RFC 9535 §2.3.5.2.2 value-level equality (including `Nothing == Nothing`).
fn cmp_eq(lhs : Json?, rhs : Json?) -> Bool {
  match (lhs, rhs) {
    (None, None) => true
    (Some(Json::Null), Some(Json::Null))
    | (Some(Json::True), Some(Json::True))
    | (Some(Json::False), Some(Json::False)) => true
    (Some(Json::Number(a, ..)), Some(Json::Number(b, ..))) => a == b
    (Some(Json::String(a)), Some(Json::String(b))) => a == b
    (Some(a), Some(b)) => json_equal(a, b)
    _ => false
  }
}

///|
/// RFC 9535 §2.3.5.2.2 less-than comparison (defined only on numbers and strings).
fn cmp_lt(lhs : Json?, rhs : Json?) -> Bool {
  match (lhs, rhs) {
    (Some(Json::Number(a, ..)), Some(Json::Number(b, ..))) => a < b
    (Some(Json::String(a)), Some(Json::String(b))) =>
      scalar_string_compare(a, b) < 0
    _ => false
  }
}

///|
// Use a single scalar comparison for <= / >= rather than first ordering
// and then traversing the same strings again for equality.
fn cmp_le(lhs : Json?, rhs : Json?) -> Bool {
  match (lhs, rhs) {
    (Some(Json::Number(a, ..)), Some(Json::Number(b, ..))) => a <= b
    (Some(Json::String(a)), Some(Json::String(b))) =>
      scalar_string_compare(a, b) <= 0
    _ => cmp_eq(lhs, rhs)
  }
}

///|
fn eval_cmp(lhs : Json?, op : CmpOp, rhs : Json?) -> Bool {
  match op {
    CmpOp::Eq => cmp_eq(lhs, rhs)
    CmpOp::Ne => !cmp_eq(lhs, rhs)
    CmpOp::Lt => cmp_lt(lhs, rhs)
    CmpOp::Le => cmp_le(lhs, rhs)
    CmpOp::Gt => cmp_lt(rhs, lhs)
    CmpOp::Ge => cmp_le(rhs, lhs)
  }
}

///|
priv struct DescentArrayCursor {
  values : Array[Json]
  mut index : Int32
}

///|
priv enum DescentFrame {
  Items(DescentArrayCursor)
  Members(Iter[(String, Json)])
}

///|
fn descent_cursor(value : Json) -> DescentFrame? {
  match value {
    Json::Array(arr) if !arr.is_empty() =>
      Some(Items({ values: arr, index: 0, }))
    Json::Object(obj) if !obj.is_empty() => Some(Members(obj.iter()))
    _ => None
  }
}

///|
fn DescentFrame::next(self : DescentFrame) -> (PathSegment, Json)? {
  match self {
    Items(cursor) => {
      let i = cursor.index
      if i < cursor.values.length() {
        cursor.index = i + 1
        Some((PathSegment::Index(i), cursor.values[i]))
      } else {
        None
      }
    }
    Members(cursor) =>
      match cursor.next() {
        Some((key, value)) => Some((PathSegment::Name(key), value))
        None => None
      }
  }
}

///|
fn eval_descendant(
  selectors : Array[Selector],
  start : Node,
  root : Json,
  registry : FuncRegistry,
  out : Array[Node],
  depth~ : Int32 = 0,
) -> Unit {
  // The mutable cursor path is private to this traversal. Every selector
  // emits a separate path snapshot through push_name/push_index.
  let trail = start.path.segments.copy()
  let base_depth = trail.length()
  let path : NormalizedPath = { segments: trail, }
  let frames : Array[DescentFrame] = []
  // Visit before walking children: RFC 9535 descendant-segment pre-order.
  for sel in selectors {
    eval_selector(sel, start.value, path, root, registry, out, depth~)
  }
  if descent_cursor(start.value) is Some(children) {
    frames.push(children)
  }
  while frames.last() is Some(cursor) {
    match cursor.next() {
      Some((step, value)) => {
        trail.push(step)
        for sel in selectors {
          eval_selector(sel, value, path, root, registry, out, depth~)
        }
        match descent_cursor(value) {
          Some(children) => frames.push(children)
          None => ignore(trail.pop())
        }
      }
      None => {
        ignore(frames.pop())
        if trail.length() > base_depth {
          ignore(trail.pop())
        }
      }
    }
  }
}

///|
fn eval_selector(
  sel : Selector,
  value : Json,
  path : NormalizedPath,
  root : Json,
  registry : FuncRegistry,
  out : Array[Node],
  depth~ : Int32 = 0,
) -> Unit {
  match sel {
    Selector::Name(key) =>
      match value {
        Json::Object(obj) =>
          match obj.get(key) {
            Some(v) => out.push({ value: v, path: path.push_name(key), })
            None => ()
          }
        _ => ()
      }
    Selector::Wildcard =>
      match value {
        Json::Object(obj) =>
          for k, v in obj {
            out.push({ value: v, path: path.push_name(k), })
          }
        Json::Array(arr) =>
          for i = 0; i < arr.length(); i = i + 1 {
            out.push({ value: arr[i], path: path.push_index(i), })
          }
        _ => ()
      }
    Selector::Index(idx) =>
      match value {
        Json::Array(arr) => {
          let norm = normalize_index(idx, arr.length().to_int64())
          if norm >= 0 && norm < arr.length().to_int64() {
            let norm = norm.to_int()
            out.push({ value: arr[norm], path: path.push_index(norm), })
          }
        }
        _ => ()
      }
    Selector::Slice(start_opt, end_opt, step_opt) =>
      match value {
        Json::Array(arr) =>
          if slice_plan(arr.length().to_int64(), start_opt, end_opt, step_opt)
            is Some(plan) {
            let mut i = plan.start
            while plan.contains(i) {
              let index = i.to_int()
              out.push({ value: arr[index], path: path.push_index(index), })
              i += plan.step
            }
          }
        _ => ()
      }
    Selector::Filter(expr) =>
      match value {
        Json::Array(arr) =>
          for i = 0; i < arr.length(); i = i + 1 {
            if eval_logical(expr, root, arr[i], registry, depth~) &&
              i < arr.length() {
              out.push({ value: arr[i], path: path.push_index(i), })
            }
          }
        Json::Object(obj) =>
          for k, v in obj {
            if eval_logical(expr, root, v, registry, depth~) {
              out.push({ value: v, path: path.push_name(k), })
            }
          }
        _ => ()
      }
  }
}

///|
fn eval_path_stage(
  seg : Segment,
  current : Array[Node],
  root : Json,
  registry : FuncRegistry,
  next : Array[Node],
  depth~ : Int32 = 0,
) -> Unit {
  match seg {
    Segment::Child(selectors) =>
      for node in current {
        for sel in selectors {
          eval_selector(
            sel,
            node.value,
            node.path,
            root,
            registry,
            next,
            depth~,
          )
        }
      }
    Segment::Descendant(selectors) =>
      for node in current {
        eval_descendant(selectors, node, root, registry, next, depth~)
      }
  }
}

///|
// A filter-containing segment is a barrier, including all other selectors
// in that segment. Pure spans start only after the preceding barrier has
// completed; never interleave their consumers with callbacks.
fn pure_span_end(segments : Array[Segment], start : Int32) -> Int32 {
  let mut i = start
  while i < segments.length() && !segment_has_filter(segments[i]) {
    i += 1
  }
  i
}

///|
fn eval_pure_path_span(
  segments : Array[Segment],
  start : Int32,
  end : Int32,
  input : Array[Node],
  root : Json,
  registry : FuncRegistry,
) -> Array[Node] {
  if path_span_eligible(segments, start, end) {
    let out : Array[Node] = []
    for node in input {
      collect_path_span(
        segments,
        start,
        end,
        node.value,
        node.path.segments.copy(),
        out,
      )
    }
    return out
  }
  let mut current = input
  for i in start..<end {
    let next : Array[Node] = []
    eval_path_stage(segments[i], current, root, registry, next)
    current = next
    if current.is_empty() {
      break
    }
  }
  current
}

///|
fn eval_segments(
  segments : Array[Segment],
  start_node : Node,
  root : Json,
  registry : FuncRegistry,
  depth~ : Int32 = 0,
) -> Array[Node] {
  let mut current : Array[Node] = [start_node]
  let mut i = 0
  while i < segments.length() && !current.is_empty() {
    let end = if i + 1 < segments.length() {
      pure_span_end(segments, i)
    } else {
      i
    }
    if end > i + 1 {
      current = eval_pure_path_span(segments, i, end, current, root, registry)
      i = end
    } else {
      let next : Array[Node] = []
      eval_path_stage(segments[i], current, root, registry, next, depth~)
      current = next
      i += 1
    }
  }
  current
}

///|
fn eval_singular(sq : SingularQuery, root : Json, current : Json) -> Json? {
  let mut val = if sq.relative { current } else { root }
  for seg in sq.segments {
    match seg {
      SingularSegment::Name(key) =>
        match val {
          Json::Object(obj) =>
            match obj.get(key) {
              Some(v) => val = v
              None => return None
            }
          _ => return None
        }
      SingularSegment::Index(idx) =>
        match val {
          Json::Array(arr) => {
            let norm = normalize_index(idx, arr.length().to_int64())
            if norm >= 0 && norm < arr.length().to_int64() {
              let norm = norm.to_int()
              val = arr[norm]
            } else {
              return None
            }
          }
          _ => return None
        }
    }
  }
  Some(val)
}

///|
fn eval_filter_query(
  fq : FilterQuery,
  root : Json,
  current : Json,
  registry : FuncRegistry,
  depth~ : Int32 = 0,
) -> Array[Node] {
  let base = if fq.relative { current } else { root }
  // A pure argument is fully evaluated before the receiving function runs.
  // No callback occurs inside that argument, so path streaming preserves
  // argument lookup order, path snapshots, and mutations between arguments.
  if fq.segments.length() > 1 && path_stream_argument_eligible(fq.segments) {
    return collect_path_stream(fq.segments, base)
  }
  // A query with a filter selector can mutually recurse into logical
  // evaluation, other queries and function arguments. Use the explicit
  // continuation scheduler after a small bounded direct-call prefix.
  // Shallow/common queries stay fast; deep inputs are never rejected.
  if depth >= 32 && filter_query_has_filter(fq) {
    return evaluate_nested_filter_query(fq, root, current, registry)
  }
  eval_segments(
    fq.segments,
    { value: base, path: NormalizedPath::root(), },
    root,
    registry,
    depth=depth + 1,
  )
}

///|
fn eval_function_call(
  name : String,
  args : Array[FunctionArg],
  root : Json,
  current : Json,
  registry : FuncRegistry,
  depth~ : Int32 = 0,
) -> FuncValue {
  if depth >= 32 && function_args_need_session(args) {
    return evaluate_nested_function_call(name, args, root, current, registry)
  }
  let spec = match registry.get(name) {
    Some(s) => s
    None => return FuncValue::Value(None)
  }
  if spec.param_types.length() != args.length() {
    return FuncValue::Value(None)
  }
  if try_stock_count(spec, args, root, current) is Some(result) {
    return result
  }
  let evaluated : Array[FuncValue] = []
  for i = 0; i < args.length(); i = i + 1 {
    // Registry metadata may be supplied by a different host than the
    // parser's registry, and earlier callbacks can mutate its type array.
    if spec.param_types.length() != args.length() {
      return FuncValue::Value(None)
    }
    let expected = spec.param_types[i]
    let arg_val = match args[i] {
      FunctionArg::Literal(j) => FuncValue::Value(Some(j))
      FunctionArg::LogicalExpr(expr) =>
        FuncValue::Logical(
          eval_logical(expr, root, current, registry, depth=depth + 1),
        )
      FunctionArg::FilterQuery(fq) => {
        // NodesType always preserves the full original path-producing call.
        let reduced = if expected is FuncType::NodesType {
          None
        } else {
          try_reduce_filter_query(fq, root, current, expected)
        }
        match reduced {
          Some(reduced) => reduced
          None => {
            let nodes = eval_filter_query(
              fq,
              root,
              current,
              registry,
              depth=depth + 1,
            )
            match expected {
              FuncType::NodesType => FuncValue::Nodes(nodes)
              FuncType::LogicalType => FuncValue::Logical(nodes.length() > 0)
              FuncType::ValueType =>
                if nodes.length() == 1 {
                  FuncValue::Value(Some(nodes[0].value))
                } else {
                  FuncValue::Value(None)
                }
            }
          }
        }
      }
      FunctionArg::FunctionCall(fname, fargs) =>
        eval_function_call(
          fname,
          fargs,
          root,
          current,
          registry,
          depth=depth + 1,
        )
    }
    evaluated.push(arg_val)
  }
  // A single bare @/$ query is converted to the requested type without
  // evaluating any host callback; its runtime signature cannot have changed
  // between the checked read and invocation.
  if args.length() == 1 &&
    args[0] is FunctionArg::FilterQuery(query) &&
    query.segments.is_empty() {
    invoke_result_checked(spec, evaluated)
  } else {
    invoke_checked(spec, evaluated)
  }
}

///|
fn eval_comparable(
  c : Comparable,
  root : Json,
  current : Json,
  registry : FuncRegistry,
  depth~ : Int32 = 0,
) -> Json? {
  match c {
    Comparable::Literal(j) => Some(j)
    Comparable::SingularQuery(sq) => eval_singular(sq, root, current)
    Comparable::FunctionCall(fname, fargs) =>
      match eval_function_call(fname, fargs, root, current, registry, depth~) {
        FuncValue::Value(v) => v
        _ => None
      }
  }
}

///|
fn eval_test_expr(
  test_expr : TestExpr,
  root : Json,
  current : Json,
  registry : FuncRegistry,
  depth~ : Int32 = 0,
) -> Bool {
  match test_expr {
    TestExpr::FilterQuery(fq) =>
      match try_reduce_filter_query(fq, root, current, FuncType::LogicalType) {
        Some(FuncValue::Logical(b)) => b
        _ => eval_filter_query(fq, root, current, registry, depth~).length() > 0
      }
    TestExpr::FunctionCall(fname, fargs) =>
      match eval_function_call(fname, fargs, root, current, registry, depth~) {
        FuncValue::Logical(b) => b
        FuncValue::Nodes(nodes) => nodes.length() > 0
        FuncValue::Value(_) => false
      }
  }
}

///|
fn eval_comparison_expr(
  lhs : Comparable,
  op : CmpOp,
  rhs : Comparable,
  root : Json,
  current : Json,
  registry : FuncRegistry,
  depth~ : Int32 = 0,
) -> Bool {
  let lv = eval_comparable(lhs, root, current, registry, depth~)
  let rv = eval_comparable(rhs, root, current, registry, depth~)
  eval_cmp(lv, op, rv)
}

///|
priv struct LogicalEvalFrame {
  branches : Array[LogicalExpr]
  mut next_index : Int32
  // True for Or, false for And.
  stop_on : Bool
  invert_result : Bool
}

///|
// JavaScript's generic continuation frames are costly for this pure
// first-leaf shape; the second leaf is still evaluated by the normal
// callback-aware Test implementation. Non-JS backends retain the scheduler.
#cfg(target="js")
#inline
fn try_flat_string_and(
  branches : Array[LogicalExpr],
  root : Json,
  current : Json,
  registry : FuncRegistry,
  depth : Int32,
) -> Bool? {
  guard branches
    is [
      LogicalExpr::Cmp(
        Comparable::SingularQuery(q),
        CmpOp::Eq,
        Comparable::Literal(Json::String(want)),
      ),
      LogicalExpr::Test(atom),
    ] &&
    q.relative &&
    q.segments is [SingularSegment::Name(key)] else {
    return None
  }
  Some(
    match current {
      Json::Object(obj) =>
        match obj.get(key) {
          Some(Json::String(got)) if got == want =>
            eval_test_expr(atom, root, current, registry, depth~)
          _ => false
        }
      _ => false
    },
  )
}

///|
#cfg(not(target="js"))
#inline
fn try_flat_string_and(
  _branches : Array[LogicalExpr],
  _root : Json,
  _current : Json,
  _registry : FuncRegistry,
  _depth : Int32,
) -> Bool? {
  None
}

///|
fn eval_logical(
  expr : LogicalExpr,
  root : Json,
  current : Json,
  registry : FuncRegistry,
  depth~ : Int32 = 0,
) -> Bool {
  // Common simple filters need no continuation array.
  match expr {
    LogicalExpr::Test(atom) =>
      return eval_test_expr(atom, root, current, registry, depth~)
    LogicalExpr::Cmp(lhs, op, rhs) =>
      return eval_comparison_expr(lhs, op, rhs, root, current, registry, depth~)
    _ => ()
  }
  let pending : Array[LogicalEvalFrame] = []
  for item = expr, invert = false {
    let mut negate = invert
    let raw = for node = item {
      match node {
        LogicalExpr::Not(inner) => {
          // A chain of negations needs just one parity bit.
          negate = !negate
          continue inner
        }
        LogicalExpr::Or(branches) =>
          match branches.length() {
            0 => break false
            1 => continue branches[0]
            _ => {
              pending.push({
                branches,
                next_index: 1,
                stop_on: true,
                invert_result: negate,
              })
              negate = false
              continue branches[0]
            }
          }
        LogicalExpr::And(branches) =>
          match branches.length() {
            0 => break true
            1 => continue branches[0]
            _ => {
              if try_flat_string_and(branches, root, current, registry, depth)
                is Some(result) {
                break result
              }
              pending.push({
                branches,
                next_index: 1,
                stop_on: false,
                invert_result: negate,
              })
              negate = false
              continue branches[0]
            }
          }
        LogicalExpr::Test(atom) =>
          break eval_test_expr(atom, root, current, registry, depth~)
        LogicalExpr::Cmp(lhs, op, rhs) =>
          break eval_comparison_expr(
            lhs,
            op,
            rhs,
            root,
            current,
            registry,
            depth~,
          )
      }
    }
    let mut result = raw != negate
    let mut next : (LogicalExpr, Bool)? = None
    while pending.last() is Some(frame) {
      // A registered function can truncate this live public branch array.
      // If the next sibling was removed, the current child is now last.
      if result == frame.stop_on || frame.next_index >= frame.branches.length() {
        ignore(pending.pop())
        // Apply the pending inversion exactly once when finishing this group.
        result = result != frame.invert_result
      } else {
        let child = frame.branches[frame.next_index]
        if frame.next_index + 1 == frame.branches.length() {
          // The final child determines the result; no siblings remain.
          ignore(pending.pop())
          next = Some((child, frame.invert_result))
        } else {
          frame.next_index += 1
          next = Some((child, false))
        }
        break
      }
    }
    match next {
      Some((child, invert_result)) => continue child, invert_result
      None => break result
    }
  }
}

///|
/// Evaluate this compiled JSONPath query against a root JSON value, returning matched nodes
/// (each containing its JSON value and RFC 9535 §2.7 Normalized Path).
/// The runtime registry supplies extensions; a missing name or mismatched
/// argument count or value type yields Nothing instead of invoking an incompatible
/// function. An incompatible callback result likewise yields Nothing.
pub fn Query::eval(
  self : Query,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Array[Node] {
  if self.segments.length() > 1 && path_stream_eligible(self.segments) {
    return collect_path_stream(self.segments, root)
  }
  eval_segments(
    self.segments,
    { value: root, path: NormalizedPath::root(), },
    root,
    registry,
  )
}

///|
/// Evaluate this compiled JSONPath query and return only the matched JSON values.
pub fn Query::eval_values(
  self : Query,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Array[Json] {
  if filter_free_segments(self.segments) {
    collect_value_stream(self.segments, root)
  } else {
    eval_mixed_values(self.segments, root, registry, self.segments.length())
  }
}

///|
/// Evaluate this compiled JSONPath query and return only the RFC 9535 Normalized Path strings.
pub fn Query::eval_paths(
  self : Query,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Array[String] {
  self.eval(root, registry~).map(fn(n) { n.path.to_string() })
}

///|
/// Parse and evaluate a JSONPath query in one call, returning matched `Node`s.
pub fn query(
  path : String,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Array[Node] raise JsonPathError {
  parse(path, registry~).eval(root, registry~)
}

///|
/// Parse and evaluate a JSONPath query, returning only matched JSON values.
pub fn query_values(
  path : String,
  root : Json,
  registry? : FuncRegistry,
) -> Array[Json] raise JsonPathError {
  let p = Parser::new(tokenize(path), registry)
  if registry is None && p.field_filter() is Some(plan) {
    return plan.values(root, RegexCache::new())
  }
  if registry is None && p.short_value_path() is Some(plan) {
    let query : PreparedValueQuery = { plan, }
    return query.eval_values(root)
  }
  // The compact parser only reads tokens and advances the cursor. Restart
  // from the very first token to keep general syntax and diagnostics intact.
  p.pos = 0
  let registry = match registry {
    Some(caller) => caller
    None => FuncRegistry::default()
  }
  p.registry = Some(registry)
  p.parse_query().eval_values(root, registry~)
}

///|
/// Parse and evaluate a JSONPath query, returning RFC 9535 Normalized Path strings.
pub fn query_paths(
  path : String,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Array[String] raise JsonPathError {
  parse(path, registry~).eval_paths(root, registry~)
}

///|
/// Evaluate the compiled query and return its first matched value, or None.
/// As with query_first, potentially observable filter callbacks are not skipped.
pub fn Query::eval_first(
  self : Query,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Json? {
  if filter_free_segments(self.segments) {
    return ValueQueryCursor::new(self.segments, root).next()
  }
  first_after_filters(self.segments, root, registry)
}

///|
/// Return whether the compiled query matches any node, including JSON null.
pub fn Query::eval_exists(
  self : Query,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Bool {
  self.eval_first(root, registry~) is Some(_)
}

///|
/// Return the first matched JSON value, or None if the query matches no nodes.
pub fn query_first(
  path : String,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Json? raise JsonPathError {
  parse(path, registry~).eval_first(root, registry~)
}

///|
/// Return true if the JSONPath query matches at least one node in root.
pub fn exists(
  path : String,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Bool raise JsonPathError {
  parse(path, registry~).eval_exists(root, registry~)
}
