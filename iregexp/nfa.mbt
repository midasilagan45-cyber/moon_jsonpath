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
/// Guarantees O(M * N) worst-case matching time (immune to ReDoS).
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
/// Compile an Expr into an NFA fragment returning (start_state, end_state).
/// The end_state is initialized to Accept and patched when linked.
fn Builder::compile_expr(self : Builder, expr : Expr) -> (Int32, Int32) {
  match expr {
    Expr::Empty => {
      let s = self.add(Transition::Accept)
      (s, s)
    }
    Expr::Literal(c) => {
      let end = self.add(Transition::Accept)
      let start = self.add(Transition::Char(c, end))
      (start, end)
    }
    Expr::Dot => {
      let end = self.add(Transition::Accept)
      let start = self.add(Transition::Dot(end))
      (start, end)
    }
    Expr::CharClass(neg, items) => {
      let end = self.add(Transition::Accept)
      let start = self.add(Transition::Class(neg, items, end))
      (start, end)
    }
    Expr::UnicodeCat(cat, neg) => {
      let end = self.add(Transition::Accept)
      let start = self.add(Transition::Category(cat, neg, end))
      (start, end)
    }
    Expr::Seq(items) => {
      if items.length() == 0 {
        let s = self.add(Transition::Accept)
        return (s, s)
      }
      let (first_start, first_end) = self.compile_expr(items[0])
      let mut prev_end = first_end
      for i = 1; i < items.length(); i = i + 1 {
        let (next_start, next_end) = self.compile_expr(items[i])
        self.states[prev_end] = Transition::Epsilon(next_start)
        prev_end = next_end
      }
      (first_start, prev_end)
    }
    Expr::Alt(branches) => {
      if branches.length() == 0 {
        let s = self.add(Transition::Accept)
        return (s, s)
      }
      let join = self.add(Transition::Accept)
      let (first_start, first_end) = self.compile_expr(branches[0])
      let mut acc_start = first_start
      self.states[first_end] = Transition::Epsilon(join)
      for i = 1; i < branches.length(); i = i + 1 {
        let (b_start, b_end) = self.compile_expr(branches[i])
        self.states[b_end] = Transition::Epsilon(join)
        acc_start = self.add(Transition::Split(acc_start, b_start))
      }
      (acc_start, join)
    }
    Expr::Repeat(inner, min_count, max_opt) => {
      let mut head : Int32? = None
      let mut tail : Int32 = -1
      // Required min_count copies
      for _i = 0; _i < min_count; _i = _i + 1 {
        let (s, e) = self.compile_expr(inner)
        match head {
          None => {
            head = Some(s)
            tail = e
          }
          Some(_) => {
            self.states[tail] = Transition::Epsilon(s)
            tail = e
          }
        }
      }
      match max_opt {
        None => {
          // Unbounded tail: inner*
          let loop_end = self.add(Transition::Accept)
          let (s, e) = self.compile_expr(inner)
          let split = self.add(Transition::Split(s, loop_end))
          self.states[e] = Transition::Epsilon(split)
          match head {
            None => (split, loop_end)
            Some(h) => {
              self.states[tail] = Transition::Epsilon(split)
              (h, loop_end)
            }
          }
        }
        Some(max_count) => {
          let extra = max_count - min_count
          for _i = 0; _i < extra; _i = _i + 1 {
            let opt_end = self.add(Transition::Accept)
            let (s, e) = self.compile_expr(inner)
            self.states[e] = Transition::Epsilon(opt_end)
            let split = self.add(Transition::Split(s, opt_end))
            match head {
              None => {
                head = Some(split)
                tail = opt_end
              }
              Some(_) => {
                self.states[tail] = Transition::Epsilon(split)
                tail = opt_end
              }
            }
          }
          match head {
            None => {
              let empty = self.add(Transition::Accept)
              (empty, empty)
            }
            Some(h) => (h, tail)
          }
        }
      }
    }
  }
}

///|
/// Compile an RFC 9485 I-Regexp pattern string into a reusable Regex.
pub fn compile(pattern : String) -> Regex raise RegexError {
  let ast = parse(pattern)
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
fn Regex::add_state(
  self : Regex,
  list : Array[Int32],
  visited : Array[Bool],
  state : Int32,
) -> Unit {
  if visited[state] {
    return
  }
  visited[state] = true
  match self.states[state] {
    Transition::Epsilon(next) => self.add_state(list, visited, next)
    Transition::Split(a, b) => {
      self.add_state(list, visited, a)
      self.add_state(list, visited, b)
    }
    _ => list.push(state)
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
fn Regex::step(self : Regex, current : Array[Int32], c : Char) -> Array[Int32] {
  let next_list : Array[Int32] = []
  let visited = Array::make(self.states.length(), false)
  for s in current {
    match self.states[s] {
      Transition::Char(expected, target) =>
        if c == expected {
          self.add_state(next_list, visited, target)
        }
      Transition::Dot(target) =>
        // RFC 9485 §3.2: '.' matches any char except '\n' (U+000A) and '\r' (U+000D)
        if c != '\n' && c != '\r' {
          self.add_state(next_list, visited, target)
        }
      Transition::Class(negated, items, target) => {
        let matched = match_class_items(c, items)
        if (matched && !negated) || (!matched && negated) {
          self.add_state(next_list, visited, target)
        }
      }
      Transition::Category(cat, negated, target) => {
        let matched = matches_category(c, cat)
        if (matched && !negated) || (!matched && negated) {
          self.add_state(next_list, visited, target)
        }
      }
      _ => ()
    }
  }
  next_list
}

///|
/// Return true if the entire input string matches this I-Regexp (RFC 9535 `match()`).
pub fn Regex::full_match(self : Regex, input : String) -> Bool {
  let mut current : Array[Int32] = []
  let visited = Array::make(self.states.length(), false)
  self.add_state(current, visited, self.start)
  for c in input {
    current = self.step(current, c)
    if current.length() == 0 {
      return false
    }
  }
  self.has_accept(current)
}

///|
/// Return true if any substring of input matches this I-Regexp (RFC 9535 `search()`).
pub fn Regex::search(self : Regex, input : String) -> Bool {
  let chars : Array[Char] = []
  for c in input {
    chars.push(c)
  }
  for start_idx = 0; start_idx <= chars.length(); start_idx = start_idx + 1 {
    let mut current : Array[Int32] = []
    let visited = Array::make(self.states.length(), false)
    self.add_state(current, visited, self.start)
    if self.has_accept(current) {
      return true
    }
    for i = start_idx; i < chars.length(); i = i + 1 {
      current = self.step(current, chars[i])
      if current.length() == 0 {
        break
      }
      if self.has_accept(current) {
        return true
      }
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
