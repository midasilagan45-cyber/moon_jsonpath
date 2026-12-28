///|
// Trampoline for queries that contain filter selectors. These queries can
// mutually recurse through segments, predicates, and function arguments.
// Every continuation is scheduled, never recursively invoked.
priv struct FilterSession {
  root : Json
  registry : FuncRegistry
  jobs : Array[() -> Unit]
}

///|
fn[T] FilterSession::deliver(
  self : FilterSession,
  value : T,
  done : (T) -> Unit,
) -> Unit {
  self.jobs.push(fn() { done(value) })
}

///|
fn segment_has_filter(seg : Segment) -> Bool {
  let selectors = match seg {
    Segment::Child(items) | Segment::Descendant(items) => items
  }
  for item in selectors {
    if item is Selector::Filter(_) {
      return true
    }
  }
  false
}

///|
fn filter_query_has_filter(fq : FilterQuery) -> Bool {
  for seg in fq.segments {
    if segment_has_filter(seg) {
      return true
    }
  }
  false
}

///|
fn evaluate_nested_filter_query(
  fq : FilterQuery,
  root : Json,
  current : Json,
  registry : FuncRegistry,
) -> Array[Node] {
  let session : FilterSession = { root, registry, jobs: [], }
  let mut result : Array[Node] = []
  session.query(fq, current, fn(nodes) { result = nodes })
  while session.jobs.pop() is Some(job) {
    job()
  }
  result
}

///|
fn function_args_need_session(args : Array[FunctionArg]) -> Bool {
  for arg in args {
    match arg {
      FunctionArg::FunctionCall(_, _) | FunctionArg::LogicalExpr(_) =>
        return true
      FunctionArg::FilterQuery(fq) if filter_query_has_filter(fq) => return true
      _ => ()
    }
  }
  false
}

///|
fn evaluate_nested_function_call(
  name : String,
  args : Array[FunctionArg],
  root : Json,
  current : Json,
  registry : FuncRegistry,
) -> FuncValue {
  let session : FilterSession = { root, registry, jobs: [], }
  let mut result = FuncValue::Value(None)
  session.function_call(name, args, current, fn(value) { result = value })
  while session.jobs.pop() is Some(job) {
    job()
  }
  result
}

///|
fn FilterSession::query(
  self : FilterSession,
  fq : FilterQuery,
  current : Json,
  done : (Array[Node]) -> Unit,
) -> Unit {
  let base = if fq.relative { current } else { self.root }
  if fq.segments.length() > 1 && path_stream_argument_eligible(fq.segments) {
    // Produce the full argument now, then schedule its consumer exactly as
    // an exhausted ordinary query does. No filter or callback runs inside.
    self.deliver(collect_path_stream(fq.segments, base), done)
    return
  }
  self.segments(
    fq.segments,
    0,
    [{ value: base, path: NormalizedPath::root(), }],
    done,
  )
}

///|
fn FilterSession::segments(
  self : FilterSession,
  segments : Array[Segment],
  index : Int32,
  nodes : Array[Node],
  done : (Array[Node]) -> Unit,
) -> Unit {
  self.jobs.push(fn() {
    if index == segments.length() || nodes.is_empty() {
      self.deliver(nodes, done)
      return
    }
    let segment = segments[index]
    if !segment_has_filter(segment) {
      let end = pure_span_end(segments, index)
      let next_nodes = eval_pure_path_span(
        segments,
        index,
        end,
        nodes,
        self.root,
        self.registry,
      )
      self.segments(segments, end, next_nodes, done)
    } else {
      let next_nodes : Array[Node] = []
      self.nodes(segment, nodes, 0, next_nodes, fn() {
        self.segments(segments, index + 1, next_nodes, done)
      })
    }
  })
}

///|
fn FilterSession::nodes(
  self : FilterSession,
  segment : Segment,
  nodes : Array[Node],
  index : Int32,
  out : Array[Node],
  done : () -> Unit,
) -> Unit {
  self.jobs.push(fn() {
    if index == nodes.length() {
      self.jobs.push(done)
      return
    }
    let node = nodes[index]
    let next = fn() { self.nodes(segment, nodes, index + 1, out, done) }
    match segment {
      Segment::Child(selectors) =>
        self.selectors(selectors, 0, node.value, node.path, out, next)
      Segment::Descendant(selectors) =>
        self.descendants(selectors, node, out, next)
    }
  })
}

///|
fn FilterSession::selectors(
  self : FilterSession,
  selectors : Array[Selector],
  index : Int32,
  value : Json,
  path : NormalizedPath,
  out : Array[Node],
  done : () -> Unit,
) -> Unit {
  self.jobs.push(fn() {
    for i = index; i < selectors.length(); i = i + 1 {
      match selectors[i] {
        Selector::Filter(expr) =>
          if descent_cursor(value) is Some(children) {
            self.filter_children(children, expr, path, out, fn() {
              self.selectors(selectors, i + 1, value, path, out, done)
            })
            return
          }
        sel => eval_selector(sel, value, path, self.root, self.registry, out)
      }
    }
    self.jobs.push(done)
  })
}

///|
fn FilterSession::filter_children(
  self : FilterSession,
  children : DescentFrame,
  expr : LogicalExpr,
  path : NormalizedPath,
  out : Array[Node],
  done : () -> Unit,
) -> Unit {
  self.jobs.push(fn() {
    match children.next() {
      None => self.jobs.push(done)
      Some((step, value)) =>
        self.logical(expr, value, fn(accepted) {
          if accepted {
            let saved = match step {
              PathSegment::Index(i) => path.push_index(i)
              PathSegment::Name(name) => path.push_name(name)
            }
            // Match the direct selector's accepted-slot semantics. An
            // extension can replace an array slot while its predicate runs;
            // the scheduled continuation must read that slot again. Object
            // iteration still retains the value supplied by its iterator.
            let selected = match (children, step) {
              (Items(cursor), PathSegment::Index(i)) => {
                // If the callback removed this slot there is no node left.
                guard i < cursor.values.length() else {
                  self.jobs.push(done)
                  return
                }
                cursor.values[i]
              }
              _ => value
            }
            out.push({ value: selected, path: saved, })
          }
          self.filter_children(children, expr, path, out, done)
        })
    }
  })
}

///|
priv struct NestedDescent {
  trail : Array[PathSegment]
  base_depth : Int32
  path : NormalizedPath
  frames : Array[DescentFrame]
}

///|
fn FilterSession::descendants(
  self : FilterSession,
  selectors : Array[Selector],
  start : Node,
  out : Array[Node],
  done : () -> Unit,
) -> Unit {
  let trail = start.path.segments.copy()
  let state : NestedDescent = {
    trail,
    base_depth: trail.length(),
    path: { segments: trail, },
    frames: [],
  }
  self.descendant_node(selectors, start.value, state, out, done)
}

///|
fn FilterSession::descendant_node(
  self : FilterSession,
  selectors : Array[Selector],
  value : Json,
  state : NestedDescent,
  out : Array[Node],
  done : () -> Unit,
) -> Unit {
  // The mutable trail is held at this visit until *all* its selectors
  // finish. Selected paths are snapshotted; the next visit then backtracks.
  self.selectors(selectors, 0, value, state.path, out, fn() {
    match descent_cursor(value) {
      Some(children) => state.frames.push(children)
      None =>
        if state.trail.length() > state.base_depth {
          ignore(state.trail.pop())
        }
    }
    let mut next : Json? = None
    while state.frames.last() is Some(cursor) {
      match cursor.next() {
        Some((step, child)) => {
          state.trail.push(step)
          next = Some(child)
          break
        }
        None => {
          ignore(state.frames.pop())
          if state.trail.length() > state.base_depth {
            ignore(state.trail.pop())
          }
        }
      }
    }
    match next {
      Some(child) => self.descendant_node(selectors, child, state, out, done)
      None => self.jobs.push(done)
    }
  })
}

///|
fn FilterSession::logical(
  self : FilterSession,
  expr : LogicalExpr,
  current : Json,
  done : (Bool) -> Unit,
) -> Unit {
  self.jobs.push(fn() {
    // Tail-walk NOT chains locally, as the ordinary logical evaluator does.
    let mut node = expr
    let mut invert = false
    while node is LogicalExpr::Not(inner) {
      node = inner
      invert = !invert
    }
    let finish = fn(value : Bool) { self.deliver(value != invert, done) }
    match node {
      LogicalExpr::Or(branches) =>
        self.branches(branches, 0, true, current, finish)
      LogicalExpr::And(branches) =>
        self.branches(branches, 0, false, current, finish)
      LogicalExpr::Not(_) => abort("unreachable negation")
      LogicalExpr::Test(TestExpr::FilterQuery(fq)) =>
        match
          try_reduce_filter_query(fq, self.root, current, FuncType::LogicalType) {
          Some(FuncValue::Logical(b)) => finish(b)
          _ => self.query(fq, current, fn(nodes) { finish(!nodes.is_empty()) })
        }
      LogicalExpr::Test(TestExpr::FunctionCall(name, args)) =>
        self.function_call(name, args, current, fn(value) {
          finish(
            match value {
              FuncValue::Logical(b) => b
              FuncValue::Nodes(nodes) => !nodes.is_empty()
              FuncValue::Value(_) => false
            },
          )
        })
      LogicalExpr::Cmp(lhs, op, rhs) =>
        self.comparable(lhs, current, fn(lv) {
          self.comparable(rhs, current, fn(rv) { finish(eval_cmp(lv, op, rv)) })
        })
    }
  })
}

///|
fn FilterSession::branches(
  self : FilterSession,
  branches : Array[LogicalExpr],
  index : Int32,
  stop_on : Bool,
  current : Json,
  done : (Bool) -> Unit,
) -> Unit {
  if index >= branches.length() {
    self.deliver(!stop_on, done)
  } else {
    self.logical(branches[index], current, fn(result) {
      if result == stop_on {
        self.deliver(result, done)
      } else {
        self.branches(branches, index + 1, stop_on, current, done)
      }
    })
  }
}

///|
fn FilterSession::comparable(
  self : FilterSession,
  comparable : Comparable,
  current : Json,
  done : (Json?) -> Unit,
) -> Unit {
  match comparable {
    Comparable::Literal(value) => self.deliver(Some(value), done)
    Comparable::SingularQuery(sq) =>
      self.deliver(eval_singular(sq, self.root, current), done)
    Comparable::FunctionCall(name, args) =>
      self.function_call(name, args, current, fn(value) {
        self.deliver(
          match value {
            FuncValue::Value(v) => v
            _ => None
          },
          done,
        )
      })
  }
}

///|
fn FilterSession::function_call(
  self : FilterSession,
  name : String,
  args : Array[FunctionArg],
  current : Json,
  done : (FuncValue) -> Unit,
) -> Unit {
  self.jobs.push(fn() {
    match self.registry.get(name) {
      None => self.deliver(FuncValue::Value(None), done)
      Some(spec) =>
        match try_stock_count(spec, args, self.root, current) {
          Some(value) => self.deliver(value, done)
          None => self.function_args(spec, args, 0, [], current, done)
        }
    }
  })
}

///|
fn FilterSession::function_args(
  self : FilterSession,
  spec : FuncSpec,
  args : Array[FunctionArg],
  index : Int32,
  evaluated : Array[FuncValue],
  current : Json,
  done : (FuncValue) -> Unit,
) -> Unit {
  self.jobs.push(fn() {
    if spec.param_types.length() != args.length() {
      self.deliver(FuncValue::Value(None), done)
      return
    }
    if index == args.length() {
      self.deliver(invoke_checked(spec, evaluated), done)
      return
    }
    self.function_arg(args[index], spec.param_types[index], current, fn(value) {
      evaluated.push(value)
      self.function_args(spec, args, index + 1, evaluated, current, done)
    })
  })
}

///|
fn FilterSession::function_arg(
  self : FilterSession,
  arg : FunctionArg,
  expected : FuncType,
  current : Json,
  done : (FuncValue) -> Unit,
) -> Unit {
  match arg {
    FunctionArg::Literal(value) =>
      self.deliver(FuncValue::Value(Some(value)), done)
    FunctionArg::LogicalExpr(expr) =>
      self.logical(expr, current, fn(result) {
        self.deliver(FuncValue::Logical(result), done)
      })
    FunctionArg::FilterQuery(fq) => {
      let reduced = if expected is FuncType::NodesType {
        None
      } else {
        try_reduce_filter_query(fq, self.root, current, expected)
      }
      match reduced {
        Some(reduced) => self.deliver(reduced, done)
        None =>
          self.query(fq, current, fn(nodes) {
            let value = match expected {
              FuncType::NodesType => FuncValue::Nodes(nodes)
              FuncType::LogicalType => FuncValue::Logical(!nodes.is_empty())
              FuncType::ValueType =>
                if nodes.length() == 1 {
                  FuncValue::Value(Some(nodes[0].value))
                } else {
                  FuncValue::Value(None)
                }
            }
            self.deliver(value, done)
          })
      }
    }
    FunctionArg::FunctionCall(name, args) =>
      self.function_call(name, args, current, done)
  }
}
