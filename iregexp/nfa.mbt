///|
priv enum Transition {
  Epsilon(Int32)
  Split(Int32, Int32)
  Char(Char, Int32)
  Dot(Int32)
  Class(Bool, Array[ClassItem], Int32)
  Category(String, Bool, Int32)
  Accept
}

///|
/// Compiled Thompson NFA for RFC 9485 I-Regexp.
/// Matching keeps one active frontier of compiled NFA states.
struct Regex {
  states : Array[Transition]
  start : Int32
}

///|
priv struct Builder {
  states : Array[Transition]
}

///|
fn Builder::new() -> Builder {
  { states: [], }
}

///|
fn Builder::add(self : Builder, t : Transition) -> Int32 {
  let id = self.states.length()
  self.states.push(t)
  id
}

///|
priv enum CompileFrame {
  Sequence(Array[Expr], Int32, (Int32, Int32)?)
  Alternative(Array[Expr], Int32, Int32, Int32?)
  Repetition(Expr, Int32, Int32?, Int32, (Int32, Int32)?, Int32?)
}

///|
fn Builder::append_fragment(
  self : Builder,
  prefix : (Int32, Int32)?,
  fragment : (Int32, Int32),
) -> (Int32, Int32) {
  match prefix {
    None => fragment
    Some((start, end)) => {
      self.states[end] = Transition::Epsilon(fragment.0)
      (start, fragment.1)
    }
  }
}

///|
fn Builder::prepare_repeat(
  self : Builder,
  frames : Array[CompileFrame],
  inner : Expr,
  lower : Int32,
  upper : Int32?,
  index : Int32,
  prefix : (Int32, Int32)?,
) -> Unit {
  // As in the recursive builder, allocate the optional/unbounded endpoint
  // before building the corresponding child.
  let end = if index >= lower {
    Some(self.add(Transition::Accept))
  } else {
    None
  }
  frames.push(Repetition(inner, lower, upper, index, prefix, end))
}

///|
/// Compile an Expr into an NFA fragment returning (start_state, end_state).
/// The end_state is initialized to Accept and patched when linked.
fn Builder::compile_expr(self : Builder, expr : Expr) -> (Int32, Int32) {
  let frames : Array[CompileFrame] = []
  // The inner descent loop visits one child at a time. A second loop
  // resumes the suspended parents after a fragment is complete. This
  // uses no host recursion, and allocates no per-visit action objects.
  for item = expr {
    let mut fragment = for node = item {
      match node {
        Expr::Empty => {
          let state = self.add(Transition::Accept)
          break (state, state)
        }
        Expr::Literal(c) => {
          let end = self.add(Transition::Accept)
          let start = self.add(Transition::Char(c, end))
          break (start, end)
        }
        Expr::Dot => {
          let end = self.add(Transition::Accept)
          let start = self.add(Transition::Dot(end))
          break (start, end)
        }
        Expr::CharClass(neg, items) => {
          let end = self.add(Transition::Accept)
          let start = self.add(Transition::Class(neg, items, end))
          break (start, end)
        }
        Expr::UnicodeCat(cat, neg) => {
          let end = self.add(Transition::Accept)
          let start = self.add(Transition::Category(cat, neg, end))
          break (start, end)
        }
        Expr::Seq(items) =>
          match items.length() {
            0 => {
              let state = self.add(Transition::Accept)
              break (state, state)
            }
            1 => continue items[0]
            _ => {
              frames.push(Sequence(items, 0, None))
              continue items[0]
            }
          }
        Expr::Alt(branches) => {
          if branches.is_empty() {
            let state = self.add(Transition::Accept)
            break (state, state)
          }
          let join = self.add(Transition::Accept)
          frames.push(Alternative(branches, 0, join, None))
          continue branches[0]
        }
        Expr::Repeat(inner, lower, upper) => {
          if upper == Some(0) {
            let state = self.add(Transition::Accept)
            break (state, state)
          }
          if lower == 1 && upper == Some(1) {
            // A sole mandatory copy needs neither suspended siblings
            // nor additional NFA states.
            continue inner
          }
          self.prepare_repeat(frames, inner, lower, upper, 0, None)
          continue inner
        }
      }
    }
    let mut next_item : Expr? = None
    while frames.pop() is Some(frame) {
      match frame {
        Sequence(items, index, prefix) => {
          fragment = self.append_fragment(prefix, fragment)
          let next = index + 1
          if next < items.length() {
            frames.push(Sequence(items, next, Some(fragment)))
            next_item = Some(items[next])
            break
          }
        }
        Alternative(branches, index, join, prefix) => {
          self.states[fragment.1] = Transition::Epsilon(join)
          let head = match prefix {
            None => fragment.0
            Some(old) => self.add(Transition::Split(old, fragment.0))
          }
          let next = index + 1
          if next < branches.length() {
            frames.push(Alternative(branches, next, join, Some(head)))
            next_item = Some(branches[next])
            break
          }
          fragment = (head, join)
        }
        Repetition(inner, lower, upper, index, prefix, end) => {
          let part = match end {
            None => fragment
            Some(exit) => {
              let split = self.add(Transition::Split(fragment.0, exit))
              // For a finite extra copy, continue at its opt endpoint;
              // for the final unbounded copy, repeat through the split.
              self.states[fragment.1] = Transition::Epsilon(
                if upper is None {
                  split
                } else {
                  exit
                },
              )
              (split, exit)
            }
          }
          fragment = self.append_fragment(prefix, part)
          let next = index + 1
          let count = upper.unwrap_or(lower + 1)
          if next < count {
            self.prepare_repeat(
              frames,
              inner,
              lower,
              upper,
              next,
              Some(fragment),
            )
            next_item = Some(inner)
            break
          }
        }
      }
    }
    match next_item {
      Some(child) => continue child
      None => break fragment
    }
  }
}

///|
// Total expanded NFA states, not just each individual range bound. RFC 9485
// section 8 allows rejecting excessive range-quantifier resource consumption.
let nfa_state_limit : Int64 = 200_000L

///|
fn state_budget_error() -> RegexError {
  RegexError::InvalidQuantifier(
    0,
    "implementation resource limit: expanded NFA exceeds \{nfa_state_limit} states",
  )
}

///|
fn check_state_budget(expr : Expr) -> Unit raise RegexError {
  // A weighted AST walk counts actual Builder allocations before any state
  // array is constructed. Repeated subtrees are not themselves duplicated.
  let jobs : Array[(Expr, Int64)] = [(expr, 1L)]
  let mut total : Int64 = 0L
  while jobs.pop() is Some((item, copies)) {
    if copies > nfa_state_limit - total {
      raise state_budget_error()
    }
    match item {
      Expr::Empty => total += copies
      Expr::Literal(_)
      | Expr::Dot
      | Expr::CharClass(_, _)
      | Expr::UnicodeCat(_, _) => total += 2L * copies
      Expr::Seq(items) => {
        if items.is_empty() {
          total += copies
        }
        if copies * items.length().to_int64() > nfa_state_limit - total {
          raise state_budget_error()
        }
        for child in items {
          jobs.push((child, copies))
        }
      }
      Expr::Alt(branches) => {
        // One join plus (branches - 1) splits, or one empty state.
        total += copies *
          (if branches.is_empty() { 1L } else { branches.length().to_int64() })
        if copies * branches.length().to_int64() > nfa_state_limit - total {
          raise state_budget_error()
        }
        for child in branches {
          jobs.push((child, copies))
        }
      }
      Expr::Repeat(child, lower, upper) =>
        match upper {
          None => {
            total += 2L * copies
            jobs.push((child, copies * (lower.to_int64() + 1L)))
          }
          Some(0) => total += copies
          Some(high) => {
            total += 2L * copies * (high - lower).to_int64()
            jobs.push((child, copies * high.to_int64()))
          }
        }
    }
    if total > nfa_state_limit {
      raise state_budget_error()
    }
  }
}

///|
/// Compile an RFC 9485 I-Regexp pattern string into a reusable Regex.
pub fn compile(pattern : String) -> Regex raise RegexError {
  let ast = parse(pattern)
  check_state_budget(ast)
  let builder = Builder::new()
  let (start, _end) = builder.compile_expr(ast)
  { states: builder.states, start, }
}

///|
fn match_class_items(c : Char, items : Array[ClassItem]) -> Bool {
  for item in items {
    match item {
      ClassItem::Single(target) => if c == target { return true }
      ClassItem::Range(lo, hi) =>
        if c.to_int() >= lo.to_int() && c.to_int() <= hi.to_int() {
          return true
        }
      ClassItem::Category(cat, neg) => {
        let hit = matches_category(c, cat)
        if (hit && !neg) || (!hit && neg) {
          return true
        }
      }
    }
  }
  false
}

///|
priv struct MatchScratch {
  seen_epoch : Array[Int32]
  mut epoch : Int32
  pending : Array[Int32]
}

///|
fn MatchScratch::new(size : Int32) -> MatchScratch {
  { seen_epoch: Array::make(size, 0), epoch: 1, pending: [], }
}

///|
fn MatchScratch::advance(self : MatchScratch) -> Unit {
  // Even on extremely long inputs, avoid wraparound and stale marks.
  if self.epoch == 0x7fffffff {
    for i in 0..<self.seen_epoch.length() {
      self.seen_epoch[i] = 0
    }
    self.epoch = 1
  } else {
    self.epoch += 1
  }
}

///|
fn Regex::add_state(
  self : Regex,
  list : Array[Int32],
  scratch : MatchScratch,
  start : Int32,
) -> Unit {
  // Traverse the epsilon closure iteratively, keeping suspended branches
  // in an explicit worklist rather than the host's call stack.
  for state = start {
    if scratch.seen_epoch[state] != scratch.epoch {
      scratch.seen_epoch[state] = scratch.epoch
      match self.states[state] {
        Transition::Epsilon(next) => continue next
        Transition::Split(a, b) => {
          scratch.pending.push(b)
          continue a
        }
        _ => list.push(state)
      }
    }
    match scratch.pending.pop() {
      Some(next) => continue next
      None => break
    }
  }
}

///|
fn Regex::has_accept(self : Regex, list : Array[Int32]) -> Bool {
  for s in list {
    if self.states[s] is Transition::Accept {
      return true
    }
  }
  false
}

///|
fn Regex::step(
  self : Regex,
  current : Array[Int32],
  next_list : Array[Int32],
  scratch : MatchScratch,
  c : Char,
  restart~ : Bool = false,
) -> Unit {
  next_list.clear()
  scratch.advance()
  for s in current {
    match self.states[s] {
      Transition::Char(expected, target) =>
        if c == expected {
          self.add_state(next_list, scratch, target)
        }
      Transition::Dot(target) =>
        // RFC 9485 §3.2: '.' matches any char except '\n' (U+000A) and '\r' (U+000D)
        if c != '\n' && c != '\r' {
          self.add_state(next_list, scratch, target)
        }
      Transition::Class(negated, items, target) => {
        let matched = match_class_items(c, items)
        if (matched && !negated) || (!matched && negated) {
          self.add_state(next_list, scratch, target)
        }
      }
      Transition::Category(cat, negated, target) => {
        let matched = matches_category(c, cat)
        if (matched && !negated) || (!matched && negated) {
          self.add_state(next_list, scratch, target)
        }
      }
      _ => ()
    }
  }
  // Start a fresh candidate at this boundary, deduplicating states shared
  // with candidates carried forward from earlier positions.
  if restart {
    self.add_state(next_list, scratch, self.start)
  }
}

///|
/// Return true if the entire input string matches this I-Regexp (RFC 9535 `match()`).
pub fn Regex::full_match(self : Regex, input : String) -> Bool {
  let mut current : Array[Int32] = []
  let mut next : Array[Int32] = []
  let scratch = MatchScratch::new(self.states.length())
  self.add_state(current, scratch, self.start)
  for c in input {
    self.step(current, next, scratch, c)
    let previous = current
    current = next
    next = previous
    if current.length() == 0 {
      return false
    }
  }
  self.has_accept(current)
}

///|
/// Return true if any substring of input matches this I-Regexp (RFC 9535 `search()`).
pub fn Regex::search(self : Regex, input : String) -> Bool {
  let mut current : Array[Int32] = []
  let mut next : Array[Int32] = []
  let scratch = MatchScratch::new(self.states.length())
  self.add_state(current, scratch, self.start)
  if self.has_accept(current) {
    return true
  }
  for c in input {
    self.step(current, next, scratch, c, restart=true)
    let previous = current
    current = next
    next = previous
    if self.has_accept(current) {
      return true
    }
  }
  false
}

///|
/// Convenience: compile and check full-string match.
pub fn full_match(pattern : String, input : String) -> Bool raise RegexError {
  compile(pattern).full_match(input)
}

///|
/// Convenience: compile and check substring match.
pub fn search(pattern : String, input : String) -> Bool raise RegexError {
  compile(pattern).search(input)
}
