///|
priv enum PreparedAtom {
  Member(String)
  At(Int32)
  FromEnd(Int32)
  Never
}

///|
priv struct PreparedChildProgram {
  stages : FixedArray[FixedArray[PreparedAtom]]
  prefix_end : Int32
  tail_start : Int32
}

///|
priv enum PreparedValuePlan {
  Singular(FixedArray[PreparedAtom])
  ShallowChild(PreparedChildProgram)
  ExpandingChild(PreparedExpandingProgram)
  Fields(FieldFilter, RegexCache, Query)
  Fallback(Query, FuncRegistry)
}

///|
/// An opaque prepared value query. It owns a private AST or preclassified
/// value plan; it does not cache input documents or results.
struct PreparedValueQuery {
  plan : PreparedValuePlan
}

///|
fn prepared_index(index : Int64) -> PreparedAtom {
  if index >= 2147483647L || index < -2147483647L {
    Never
  } else if index >= 0L {
    At(index.to_int())
  } else {
    FromEnd((-index).to_int())
  }
}

///|
fn prepare_atom(selector : Selector) -> PreparedAtom? {
  match selector {
    Selector::Name(name) => Some(Member(name))
    Selector::Index(index) => Some(prepared_index(index))
    _ => None
  }
}

///|
// A short top-level path with only child names and indices can build its
// value plan directly. A prior filter probe may have consumed a
// prefix. Never accept such a suffix as an independent query.
fn Parser::short_value_path(p : Parser) -> PreparedValuePlan? {
  if p.pos != 0 || p.tokens.length() >= 64 {
    return None
  }
  let root = p.next()
  guard !root.after_blank && root.kind is TokenKind::Dollar else { return None }
  let mut count = 0
  let mut multiple = false
  while !(p.peek().kind is TokenKind::Eof) {
    match p.next().kind {
      TokenKind::Dot => {
        let field = p.next()
        guard !field.after_blank && field.kind is TokenKind::Ident(_) else {
          return None
        }
      }
      TokenKind::LBracket =>
        // The lexer has already decoded escapes and distinguished integer
        // selectors from fractions, exponents, negative zero and large numbers.
        while true {
          match p.next().kind {
            TokenKind::StringLit(_) | TokenKind::IntLit(_) => ()
            _ => return None
          }
          match p.next().kind {
            TokenKind::RBracket => break
            TokenKind::Comma => multiple = true
            _ => return None
          }
        }
      _ => return None
    }
    count += 1
  }
  guard !p.peek().after_blank else { return None }
  // Defer plan allocation until the complete query has been validated.
  if multiple {
    return short_child_choices(p.tokens)
  }
  // Each remaining segment contributes exactly one payload token.
  let steps = FixedArray::make(count, PreparedAtom::Never)
  let mut i = 0
  for t in p.tokens {
    let step : PreparedAtom = match t.kind {
      TokenKind::Ident(name) | TokenKind::StringLit(name) => Member(name)
      TokenKind::IntLit(n) => prepared_index(n)
      _ => continue
    }
    steps[i] = step
    i += 1
  }
  Some(Singular(steps))
}

///|
// For a validated union, bracketed selectors stay in their original order,
// including duplicate names and repeated or negative indices.
fn short_child_choices(tokens : Array[Token]) -> PreparedValuePlan? {
  let stages : Array[FixedArray[PreparedAtom]] = []
  let mut bracket : Array[PreparedAtom] = []
  for t in tokens {
    match t.kind {
      TokenKind::Ident(name) => stages.push(FixedArray::make(1, Member(name)))
      TokenKind::StringLit(name) => bracket.push(Member(name))
      TokenKind::IntLit(n) => bracket.push(prepared_index(n))
      TokenKind::RBracket => {
        stages.push(FixedArray::from_array(bracket))
        bracket = []
      }
      _ => ()
    }
  }
  prepare_shallow_choices(stages)
}

///|
#inline
fn select_prepared_atom(atom : PreparedAtom, value : Json) -> Json? {
  match atom {
    Member(name) =>
      match value {
        Json::Object(obj) => obj.get(name)
        _ => None
      }
    At(index) =>
      match value {
        Json::Array(items) if index < items.length() => Some(items[index])
        _ => None
      }
    FromEnd(distance) =>
      match value {
        Json::Array(items) if distance <= items.length() =>
          Some(items[items.length() - distance])
        _ => None
      }
    Never => None
  }
}

///|
fn prepare_pure_value_plan(segments : Array[Segment]) -> PreparedValuePlan? {
  let stages : Array[FixedArray[PreparedAtom]] = []
  let mut is_singular = true
  for segment in segments {
    guard segment is Segment::Child(selectors) else { return None }
    let atoms : Array[PreparedAtom] = []
    for sel in selectors {
      guard prepare_atom(sel) is Some(atom) else { return None }
      atoms.push(atom)
    }
    if atoms.length() != 1 {
      is_singular = false
    }
    stages.push(FixedArray::from_array(atoms))
  }
  if is_singular {
    return Some(Singular(FixedArray::from_array(stages.map(fn(a) { a[0] }))))
  }
  prepare_shallow_choices(stages)
}

///|
fn prepare_shallow_choices(
  stages : Array[FixedArray[PreparedAtom]],
) -> PreparedValuePlan? {
  // Limit recursion by query depth, never by document depth or result count.
  if stages.length() > 16 {
    return None
  }
  let mut prefix_end = 0
  while prefix_end < stages.length() && stages[prefix_end].length() == 1 {
    prefix_end += 1
  }
  let mut tail_start = stages.length()
  while tail_start > prefix_end && stages[tail_start - 1].length() == 1 {
    tail_start -= 1
  }
  Some(
    ShallowChild({
      stages: FixedArray::from_array(stages),
      prefix_end,
      tail_start,
    }),
  )
}

///|
priv enum PreparedWideChoice {
  Atom(PreparedAtom)
  AllChildren
  WideSlice(Int64?, Int64?, Int64?)
}

///|
priv enum PreparedWideStage {
  WideSingle(PreparedAtom)
  WideChoices(FixedArray[PreparedWideChoice])
}

///|
priv struct PreparedExpandingProgram {
  prefix : FixedArray[PreparedAtom]
  middle : FixedArray[PreparedWideStage]
  tail : FixedArray[PreparedAtom]
}

///|
fn prepare_expanding_program(segments : Array[Segment]) -> PreparedValuePlan? {
  if segments.length() > 16 {
    return None
  }
  let stages : Array[PreparedWideStage] = []
  let mut expanding = false
  for segment in segments {
    guard segment is Segment::Child(selectors) else { return None }
    let choices : Array[PreparedWideChoice] = []
    for selector in selectors {
      match prepare_atom(selector) {
        Some(atom) => choices.push(Atom(atom))
        None =>
          match selector {
            Selector::Wildcard => {
              choices.push(AllChildren)
              expanding = true
            }
            Selector::Slice(first, last, step) => {
              choices.push(WideSlice(first, last, step))
              expanding = true
            }
            _ => return None
          }
      }
    }
    if choices is [Atom(atom)] {
      stages.push(WideSingle(atom))
    } else {
      stages.push(WideChoices(FixedArray::from_array(choices)))
    }
  }
  if !expanding {
    return None
  }
  let prefix : Array[PreparedAtom] = []
  let mut begin = 0
  while begin < stages.length() {
    match stages[begin] {
      WideSingle(atom) => {
        prefix.push(atom)
        begin += 1
      }
      _ => break
    }
  }
  let mut end = stages.length()
  while end > begin {
    match stages[end - 1] {
      WideSingle(_) => end -= 1
      _ => break
    }
  }
  let tail : Array[PreparedAtom] = []
  for i in end..<stages.length() {
    guard stages[i] is WideSingle(atom) else {
      abort("internal: prepared tail")
    }
    tail.push(atom)
  }
  Some(
    ExpandingChild({
      prefix: FixedArray::from_array(prefix),
      middle: FixedArray::from_array(stages[begin:end]),
      tail: FixedArray::from_array(tail),
    }),
  )
}

///|
#inline
fn apply_expanding_run(atoms : FixedArray[PreparedAtom], input : Json) -> Json? {
  let mut value = input
  for atom in atoms {
    match select_prepared_atom(atom, value) {
      Some(child) => value = child
      None => return None
    }
  }
  Some(value)
}

///|
#inline
fn append_expanding_selection(
  program : PreparedExpandingProgram,
  next : Int32,
  child : Json,
  out : Array[Json],
) -> Unit {
  if next == program.middle.length() {
    if apply_expanding_run(program.tail, child) is Some(result) {
      out.push(result)
    }
  } else {
    collect_expanding_children(program, next, child, out)
  }
}

///|
fn collect_expanding_children(
  program : PreparedExpandingProgram,
  start : Int32,
  input : Json,
  out : Array[Json],
) -> Unit {
  for value = input, i = start {
    if i == program.middle.length() {
      if apply_expanding_run(program.tail, value) is Some(result) {
        out.push(result)
      }
      return
    }
    match program.middle[i] {
      WideSingle(atom) =>
        match select_prepared_atom(atom, value) {
          Some(child) => continue child, i + 1
          None => return
        }
      WideChoices(choices) => {
        for choice in choices {
          match choice {
            Atom(atom) =>
              if select_prepared_atom(atom, value) is Some(child) {
                append_expanding_selection(program, i + 1, child, out)
              }
            AllChildren =>
              match value {
                Json::Array(items) =>
                  for child in items {
                    append_expanding_selection(program, i + 1, child, out)
                  }
                Json::Object(obj) =>
                  for _, child in obj {
                    append_expanding_selection(program, i + 1, child, out)
                  }
                _ => ()
              }
            WideSlice(first, last, step) =>
              if value is Json::Array(items) {
                if slice_plan(items.length().to_int64(), first, last, step)
                  is Some(plan) {
                  for at = plan.start; plan.contains(at); at = at + plan.step {
                    append_expanding_selection(
                      program,
                      i + 1,
                      items[at.to_int()],
                      out,
                    )
                  }
                }
              }
          }
        }
        return
      }
    }
  }
}

///|
// Reconstruct the public tree for runtime function overrides without keeping
// the input text or parsing a second time. Only the already typed subset
// accepted by field_filter is eligible for this translation.
fn FieldFilter::as_query(self : FieldFilter) -> Query? {
  fn add_chain(out : Array[Segment], chain : SingularQuery) -> Unit {
    for step in chain.segments {
      match step {
        Name(key) => out.push(Child([Name(key)]))
        Index(index) => out.push(Child([Index(index)]))
      }
    }
  }

  fn current(sel : Selector) -> FilterQuery {
    { relative: true, segments: [Child([sel])], }
  }

  let tests : Array[LogicalExpr] = []
  for predicate in self.tests {
    match predicate {
      Present(sel) => tests.push(Test(FilterQuery(current(sel))))
      Compare(Name(key), op, rhs) => {
        let lhs : SingularQuery = { relative: true, segments: [Name(key)], }
        tests.push(Cmp(SingularQuery(lhs), op, Literal(rhs)))
      }
      Compare(_, _, _) => return None
      Pattern(sel, pattern, full) => {
        let name = if full { "match" } else { "search" }
        tests.push(
          Test(
            FunctionCall(name, [
              FilterQuery(current(sel)),
              Literal(Json::string(pattern)),
            ]),
          ),
        )
      }
    }
  }
  let expr = match tests {
    [] => return None
    [test_] => test_
    _ => LogicalExpr::And(tests)
  }
  let segments : Array[Segment] = []
  add_chain(segments, self.input)
  if self.descendant is Some(key) {
    segments.push(Descendant([Name(key)]))
  }
  segments.push(Child([Filter(expr)]))
  add_chain(segments, self.output)
  Some({ segments, })
}

///|
/// Prepare a query for repeated value-only evaluation. Supported pure
/// Child plans (name, index, wildcard and slice) never invoke functions
/// and need no retained registry.
/// Short default field filters own a bounded pattern cache and keep the
/// validated query for runtime overrides. Other fallback plans retain a
/// per-instance default registry or the caller's registry by reference.
/// A runtime registry may override it. Retained mutable registries and their
/// bounded regex caches are reused across calls; callers must manage their
/// ownership rather than concurrently mutate a shared registry.
pub fn prepare_values(
  path : String,
  registry? : FuncRegistry,
) -> PreparedValueQuery raise JsonPathError {
  let parser = Parser::new(tokenize(path), registry)
  if registry is None &&
    parser.field_filter() is Some(fields) &&
    fields.as_query() is Some(query) {
    return { plan: Fields(fields, RegexCache::new(), query), }
  }
  if registry is None && parser.short_value_path() is Some(plan) {
    return { plan, }
  }
  // A miss touched only the token cursor. Reparse from the original root
  // to retain the same type checks, whitespace diagnostics and offsets.
  parser.pos = 0
  let q = parser.parse_query()
  let optimized = if filter_free_segments(q.segments) {
    match prepare_pure_value_plan(q.segments) {
      Some(plan) => Some(plan)
      None => prepare_expanding_program(q.segments)
    }
  } else {
    None
  }
  let plan = match optimized {
    Some(plan) => plan
    None => {
      let retained = match registry {
        Some(r) => r
        None => FuncRegistry::default()
      }
      Fallback(q, retained)
    }
  }
  { plan, }
}

///|
#inline
fn prepared_singular(
  atoms : FixedArray[PreparedAtom],
  root : Json,
) -> Array[Json] {
  let mut value = root
  for atom in atoms {
    match select_prepared_atom(atom, value) {
      Some(child) => value = child
      None => return []
    }
  }
  [value]
}

///|
#inline
fn apply_prepared_run(
  program : PreparedChildProgram,
  begin : Int32,
  end : Int32,
  input : Json,
) -> Json? {
  let mut value = input
  for i in begin..<end {
    match select_prepared_atom(program.stages[i][0], value) {
      Some(child) => value = child
      None => return None
    }
  }
  Some(value)
}

///|
#inline
fn append_prepared_selection(
  program : PreparedChildProgram,
  start : Int32,
  value : Json,
  out : Array[Json],
) -> Unit {
  if start >= program.tail_start {
    if apply_prepared_run(program, start, program.stages.length(), value)
      is Some(result) {
      out.push(result)
    }
  } else {
    collect_prepared_children(program, start, value, out)
  }
}

///|
fn collect_prepared_children(
  program : PreparedChildProgram,
  start : Int32,
  input : Json,
  out : Array[Json],
) -> Unit {
  for value = input, i = start {
    if i >= program.tail_start {
      if apply_prepared_run(program, i, program.stages.length(), value)
        is Some(result) {
        out.push(result)
      }
      return
    }
    let stage = program.stages[i]
    if stage.length() == 1 {
      match select_prepared_atom(stage[0], value) {
        Some(child) => continue child, i + 1
        None => return
      }
    }
    for atom in stage {
      if select_prepared_atom(atom, value) is Some(child) {
        append_prepared_selection(program, i + 1, child, out)
      }
    }
    return
  }
}

///|
/// Evaluate against a new document. A caller-supplied runtime registry
/// overrides the retained registry for this call; changes to a caller-owned
/// registry remain visible. Results retain ordinary Json alias semantics.
pub fn PreparedValueQuery::eval_values(
  self : PreparedValueQuery,
  root : Json,
  registry? : FuncRegistry,
) -> Array[Json] {
  match self.plan {
    Singular(atoms) => prepared_singular(atoms, root)
    ShallowChild(program) => {
      guard apply_prepared_run(program, 0, program.prefix_end, root)
        is Some(value) else {
        return []
      }
      let out : Array[Json] = []
      collect_prepared_children(program, program.prefix_end, value, out)
      out
    }
    ExpandingChild(program) => {
      guard apply_expanding_run(program.prefix, root) is Some(value) else {
        return []
      }
      let out : Array[Json] = []
      collect_expanding_children(program, 0, value, out)
      out
    }
    Fields(fields, cache, query) =>
      match registry {
        Some(r) => query.eval_values(root, registry=r)
        None => fields.values(root, cache)
      }
    Fallback(query, retained) => {
      let r = match registry {
        Some(runtime_registry) => runtime_registry
        None => retained
      }
      // Unsupported shapes and caller callbacks use the retained registry.
      query.eval_values(root, registry=r)
    }
  }
}
