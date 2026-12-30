///|
// A one-way scan suffices for a short sequence of positive ASCII ranges
// and literals if each variable run has an unambiguous end. The general
// parser owns all diagnostics. This recognizer declines everything else.
priv struct AsciiRun {
  low : Int32
  high : Int32
  lower : Int32
  upper : Int32 // -1 only for a final unbounded run
}

///|
priv struct RunPlan {
  words : Array[FixedArray[UInt16]]?
  runs : Array[AsciiRun]
  minimum : Int32
}

///|
fn ascii_literal(unit : Int32) -> Bool {
  match unit {
    // ( ) * + . ? [ \ ] { | }
    40 | 41 | 42 | 43 | 46 | 63 | 91 | 92 | 93 | 123 | 124 | 125 => false
    _ => unit < 128
  }
}

///|
fn range_endpoint(unit : Int32) -> Bool {
  match unit {
    // Leave dashes, delimiters, escapes and negation to the parser.
    45 | 91 | 92 | 93 | 94 => false
    _ => unit < 128
  }
}

///|
// Validate a bounded plan before allocating arrays for its atoms. Trying
// to optimize an ineligible expression should not build a second AST.
fn scan_runs(pattern : String, output : RunPlan?) -> Int32 {
  let n = pattern.length()
  let mut minimum = 0
  let mut pos = 0
  if pattern[0].to_int() == '('.to_int() {
    // Only nonempty literal alternatives, no nested groups. Copy the
    // accepted words to avoid retaining slices of a large JS string.
    let mut count = 0
    let mut begin = 1
    minimum = n
    for i in 1..<n {
      let unit = pattern[i].to_int()
      if unit == '|'.to_int() || unit == ')'.to_int() {
        count += 1
        guard i > begin && count <= 8 else { return -1 }
        let size = i - begin
        if output is Some(plan) && plan.words is Some(words) {
          let offset = begin
          words.push(FixedArray::makei(size, j => pattern[offset + j]))
        }
        minimum = minimum.min(size)
        if unit == ')'.to_int() {
          pos = i + 1
          break
        }
        begin = i + 1
      } else if !ascii_literal(unit) {
        return -1
      }
    }
    guard count >= 2 && pos != 0 else { return -1 }
  }
  let mut work = 0
  let mut variable = false
  let mut prev_low = 0
  let mut prev_high = 0
  while pos < n {
    let unit = pattern[pos].to_int()
    let mut low = unit
    let mut high = unit
    if unit == '['.to_int() {
      guard pos + 4 < n &&
        pattern[pos + 2].to_int() == '-'.to_int() &&
        pattern[pos + 4].to_int() == ']'.to_int() else {
        return -1
      }
      low = pattern[pos + 1].to_int()
      high = pattern[pos + 3].to_int()
      guard range_endpoint(low) && range_endpoint(high) && low <= high else {
        return -1
      }
      pos += 5
    } else {
      guard ascii_literal(unit) else { return -1 }
      pos += 1
    }
    let mut lower = 1
    let mut upper = 1
    if pos < n {
      match pattern[pos].to_int() {
        63 => { // ?
          lower = 0
          pos += 1
        }
        42 | 43 => { // * or +
          lower = if pattern[pos].to_int() == '*'.to_int() { 0 } else { 1 }
          upper = -1
          pos += 1
        }
        123 => { // {m}, {m,}, {m,n}
          // Keep both counts in locals so a later rejected atom does
          // not leave temporary bound tuples on the fallback path.
          pos += 1
          let mut begin = pos
          let mut count = 0
          let mut comma = false
          while true {
            guard pos < n else { return -1 }
            let c = pattern[pos].to_int()
            if c == '}'.to_int() {
              if comma {
                guard pos == begin || count >= lower else { return -1 }
                upper = if pos == begin { -1 } else { count }
              } else {
                guard pos > begin else { return -1 }
                lower = count
                upper = count
              }
              pos += 1
              break
            }
            if c == ','.to_int() {
              guard !comma && pos > begin else { return -1 }
              lower = count
              count = 0
              comma = true
              begin = pos + 1
            } else {
              let digit = c - '0'.to_int()
              guard digit >= 0 && digit <= 9 else { return -1 }
              count = 10 * count + digit
              guard count <= 64 else { return -1 }
            }
            pos += 1
          }
        }
        _ => ()
      }
    }
    // Greedy consumption cannot steal the next atom if the next
    // atom is mandatory and its range is disjoint.
    if variable && (lower == 0 || (high >= prev_low && low <= prev_high)) {
      return -1
    }
    variable = lower != upper
    prev_low = low
    prev_high = high
    // No zero-width placeholders. A search only needs the minimum
    // repetition of the final atom, even with an unbounded tail.
    guard upper != 0 && (upper > 0 || pos == n) else { return -1 }
    minimum += lower
    work += if pos == n { lower } else { upper }
    if work > 64 {
      return -1
    }
    if output is Some(plan) {
      plan.runs.push({ low, high, lower, upper, })
    }
  }
  minimum
}

///|
fn run_plan(pattern : String) -> RunPlan? {
  guard pattern.length() > 0 && pattern.length() <= 64 else { return None }
  let minimum = scan_runs(pattern, None)
  guard minimum >= 0 else { return None }
  let words = if pattern[0].to_int() == '('.to_int() { Some([]) } else { None }
  let plan : RunPlan = { words, runs: [], minimum, }
  guard scan_runs(pattern, Some(plan)) == minimum else { return None }
  Some(plan)
}

///|
fn RunPlan::at(
  self : RunPlan,
  input : String,
  start : Int32,
  full~ : Bool,
) -> Bool {
  let mut pos = start
  for index, run in self.runs {
    let before = pos
    let limit = if !full && index == self.runs.length() - 1 {
      run.lower
    } else if run.upper < 0 {
      input.length()
    } else {
      run.upper
    }
    while pos < input.length() && pos - before < limit {
      let c = input[pos].to_int()
      if c < run.low || c > run.high {
        break
      }
      pos += 1
    }
    if pos - before < run.lower {
      return false
    }
  }
  !full || pos == input.length()
}

///|
fn RunPlan::matches(
  self : RunPlan,
  input : String,
  start : Int32,
  full~ : Bool,
) -> Bool {
  guard self.words is Some(words) else { return self.at(input, start, full~) }
  // Try every matching prefix; a shorter word may fail at the shared
  // suffix while a longer word starting at the same position succeeds.
  for word in words {
    if word.length() > input.length() - start {
      continue
    }
    let mut i = 0
    while i < word.length() && input[start + i] == word[i] {
      i += 1
    }
    if i == word.length() && self.at(input, start + i, full~) {
      return true
    }
  }
  false
}

///|
fn RunPlan::search(self : RunPlan, input : String) -> Bool {
  if self.minimum == 0 {
    return true
  }
  // Only ASCII units can match, so neither half of a surrogate pair
  // can begin a match. Each start checks at most 64 prefix units
  // in all. Each of up to eight suffix attempts consumes at most 64
  // units (a disjoint boundary may inspect a unit again).
  for pos in 0..<(input.length() - self.minimum + 1) {
    if self.matches(input, pos, full=false) {
      return true
    }
  }
  false
}
