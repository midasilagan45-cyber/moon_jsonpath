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
/// Deep structural equality of JSON values per RFC 9535 §2.3.5.2.2.
fn json_equal(a : Json, b : Json) -> Bool {
  match (a, b) {
    (Json::Null, Json::Null) => true
    (Json::True, Json::True) => true
    (Json::False, Json::False) => true
    (Json::Number(x, ..), Json::Number(y, ..)) => x == y
    (Json::String(x), Json::String(y)) => x == y
    (Json::Array(xs), Json::Array(ys)) => {
      if xs.length() != ys.length() {
        return false
      }
      for i = 0; i < xs.length(); i = i + 1 {
        if !json_equal(xs[i], ys[i]) {
          return false
        }
      }
      true
    }
    (Json::Object(xm), Json::Object(ym)) => {
      if xm.length() != ym.length() {
        return false
      }
      for k, xv in xm {
        match ym.get(k) {
          Some(yv) => if !json_equal(xv, yv) { return false }
          None => return false
        }
      }
      true
    }
    _ => false
  }
}

///|
/// RFC 9535 §2.3.5.2.2 value-level equality (including `Nothing == Nothing`).
fn cmp_eq(lhs : Json?, rhs : Json?) -> Bool {
  match (lhs, rhs) {
    (None, None) => true
    (Some(a), Some(b)) => json_equal(a, b)
    _ => false
  }
}

///|
/// RFC 9535 §2.3.5.2.2 less-than comparison (defined only on numbers and strings).
fn cmp_lt(lhs : Json?, rhs : Json?) -> Bool {
  match (lhs, rhs) {
    (Some(Json::Number(a, ..)), Some(Json::Number(b, ..))) => a < b
    (Some(Json::String(a)), Some(Json::String(b))) => a < b
    _ => false
  }
}

///|
fn eval_cmp(lhs : Json?, op : CmpOp, rhs : Json?) -> Bool {
  match op {
    CmpOp::Eq => cmp_eq(lhs, rhs)
    CmpOp::Ne => !cmp_eq(lhs, rhs)
    CmpOp::Lt => cmp_lt(lhs, rhs)
    CmpOp::Le => cmp_lt(lhs, rhs) || cmp_eq(lhs, rhs)
    CmpOp::Gt => cmp_lt(rhs, lhs)
    CmpOp::Ge => cmp_lt(rhs, lhs) || cmp_eq(lhs, rhs)
  }
}

///|
fn collect_descendants(node : Node, out : Array[Node]) -> Unit {
  out.push(node)
  match node.value {
    Json::Array(arr) =>
      for i = 0; i < arr.length(); i = i + 1 {
        collect_descendants(
          { value: arr[i], path: node.path.push_index(i), },
          out,
        )
      }
    Json::Object(obj) =>
      for k, v in obj {
        collect_descendants({ value: v, path: node.path.push_name(k), }, out)
      }
    _ => ()
  }
}

///|
fn eval_selector(
  sel : Selector,
  node : Node,
  root : Json,
  registry : FuncRegistry,
  out : Array[Node],
) -> Unit {
  match sel {
    Selector::Name(key) =>
      match node.value {
        Json::Object(obj) =>
          match obj.get(key) {
            Some(v) => out.push({ value: v, path: node.path.push_name(key), })
            None => ()
          }
        _ => ()
      }
    Selector::Wildcard =>
      match node.value {
        Json::Object(obj) =>
          for k, v in obj {
            out.push({ value: v, path: node.path.push_name(k), })
          }
        Json::Array(arr) =>
          for i = 0; i < arr.length(); i = i + 1 {
            out.push({ value: arr[i], path: node.path.push_index(i), })
          }
        _ => ()
      }
    Selector::Index(idx) =>
      match node.value {
        Json::Array(arr) => {
          let norm = normalize_index(idx, arr.length().to_int64())
          if norm >= 0 && norm < arr.length().to_int64() {
            let norm = norm.to_int()
            out.push({ value: arr[norm], path: node.path.push_index(norm), })
          }
        }
        _ => ()
      }
    Selector::Slice(start_opt, end_opt, step_opt) =>
      match node.value {
        Json::Array(arr) => {
          let step = step_opt.unwrap_or(1)
          if step == 0 {
            return
          }
          let len = arr.length().to_int64()
          let default_start : Int64 = if step >= 0 { 0 } else { len - 1 }
          let default_end = if step >= 0 { len } else { -len - 1 }
          let n_start = normalize_index(start_opt.unwrap_or(default_start), len)
          let n_end = normalize_index(end_opt.unwrap_or(default_end), len)
          if step > 0 {
            let lower = clamp(n_start, 0, len)
            let upper = clamp(n_end, 0, len)
            let mut i = lower
            while i < upper {
              let index = i.to_int()
              out.push({ value: arr[index], path: node.path.push_index(index), })
              i += step
            }
          } else {
            let upper = clamp(n_start, -1, len - 1)
            let lower = clamp(n_end, -1, len - 1)
            let mut i = upper
            while i > lower {
              let index = i.to_int()
              out.push({ value: arr[index], path: node.path.push_index(index), })
              i += step
            }
          }
        }
        _ => ()
      }
    Selector::Filter(expr) =>
      match node.value {
        Json::Array(arr) =>
          for i = 0; i < arr.length(); i = i + 1 {
            if eval_logical(expr, root, arr[i], registry) {
              out.push({ value: arr[i], path: node.path.push_index(i), })
            }
          }
        Json::Object(obj) =>
          for k, v in obj {
            if eval_logical(expr, root, v, registry) {
              out.push({ value: v, path: node.path.push_name(k), })
            }
          }
        _ => ()
      }
  }
}

///|
fn eval_segments(
  segments : Array[Segment],
  start_node : Node,
  root : Json,
  registry : FuncRegistry,
) -> Array[Node] {
  let mut current : Array[Node] = [start_node]
  for seg in segments {
    let next : Array[Node] = []
    match seg {
      Segment::Child(selectors) =>
        for node in current {
          for sel in selectors {
            eval_selector(sel, node, root, registry, next)
          }
        }
      Segment::Descendant(selectors) =>
        for node in current {
          let visited : Array[Node] = []
          collect_descendants(node, visited)
          for vnode in visited {
            for sel in selectors {
              eval_selector(sel, vnode, root, registry, next)
            }
          }
        }
    }
    current = next
    if current.length() == 0 {
      break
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
) -> Array[Node] {
  let base = if fq.relative { current } else { root }
  eval_segments(
    fq.segments,
    { value: base, path: NormalizedPath::root(), },
    root,
    registry,
  )
}

///|
fn eval_function_call(
  name : String,
  args : Array[FunctionArg],
  root : Json,
  current : Json,
  registry : FuncRegistry,
) -> FuncValue {
  let spec = match registry.get(name) {
    Some(s) => s
    None => return FuncValue::Value(None)
  }
  let evaluated : Array[FuncValue] = []
  for i = 0; i < args.length(); i = i + 1 {
    let expected = spec.param_types[i]
    let arg_val = match args[i] {
      FunctionArg::Literal(j) => FuncValue::Value(Some(j))
      FunctionArg::LogicalExpr(expr) =>
        FuncValue::Logical(eval_logical(expr, root, current, registry))
      FunctionArg::FilterQuery(fq) => {
        let nodes = eval_filter_query(fq, root, current, registry)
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
      FunctionArg::FunctionCall(fname, fargs) =>
        eval_function_call(fname, fargs, root, current, registry)
    }
    evaluated.push(arg_val)
  }
  (spec.invoke)(evaluated)
}

///|
fn eval_comparable(
  c : Comparable,
  root : Json,
  current : Json,
  registry : FuncRegistry,
) -> Json? {
  match c {
    Comparable::Literal(j) => Some(j)
    Comparable::SingularQuery(sq) => eval_singular(sq, root, current)
    Comparable::FunctionCall(fname, fargs) =>
      match eval_function_call(fname, fargs, root, current, registry) {
        FuncValue::Value(v) => v
        _ => None
      }
  }
}

///|
fn eval_logical(
  expr : LogicalExpr,
  root : Json,
  current : Json,
  registry : FuncRegistry,
) -> Bool {
  match expr {
    LogicalExpr::Or(branches) => {
      for b in branches {
        if eval_logical(b, root, current, registry) {
          return true
        }
      }
      false
    }
    LogicalExpr::And(branches) => {
      for b in branches {
        if !eval_logical(b, root, current, registry) {
          return false
        }
      }
      true
    }
    LogicalExpr::Not(inner) => !eval_logical(inner, root, current, registry)
    LogicalExpr::Test(test_expr) =>
      match test_expr {
        TestExpr::FilterQuery(fq) =>
          eval_filter_query(fq, root, current, registry).length() > 0
        TestExpr::FunctionCall(fname, fargs) =>
          match eval_function_call(fname, fargs, root, current, registry) {
            FuncValue::Logical(b) => b
            FuncValue::Nodes(nodes) => nodes.length() > 0
            FuncValue::Value(_) => false
          }
      }
    LogicalExpr::Cmp(lhs, op, rhs) => {
      let lv = eval_comparable(lhs, root, current, registry)
      let rv = eval_comparable(rhs, root, current, registry)
      eval_cmp(lv, op, rv)
    }
  }
}

///|
/// Evaluate this compiled JSONPath query against a root JSON value, returning matched nodes
/// (each containing its JSON value and RFC 9535 §2.7 Normalized Path).
pub fn Query::eval(
  self : Query,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Array[Node] {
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
  self.eval(root, registry~).map(fn(n) { n.value })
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
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Array[Json] raise JsonPathError {
  parse(path, registry~).eval_values(root, registry~)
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
/// Return the first matched JSON value, or `None` if the query matches no nodes.
pub fn query_first(
  path : String,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Json? raise JsonPathError {
  let nodes = parse(path, registry~).eval(root, registry~)
  if nodes.length() > 0 {
    Some(nodes[0].value)
  } else {
    None
  }
}

///|
/// Return `true` if the JSONPath query matches at least one node in `root`.
pub fn exists(
  path : String,
  root : Json,
  registry~ : FuncRegistry = FuncRegistry::default(),
) -> Bool raise JsonPathError {
  parse(path, registry~).eval(root, registry~).length() > 0
}
