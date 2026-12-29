///|
// The recognised language is NormalChar* followed, at most, by a single
// repeated dot or category. Other expressions keep the ordinary parser,
// its exact errors and the expanded Thompson state budget.
priv enum Suffix {
  Exact
  Dot
  Category(Int32, Bool)
}

///|
priv struct LiteralTail {
  prefix : StringView
  suffix : Suffix
  required : Bool
}

///|
// A JS String may itself be a slice of a large document. A retained
// Regex must not keep that document alive, even for a whole-string view.
// The prefix has already passed scalar validation and is at most 64 units.
#cfg(target="js")
fn LiteralTail::retained(self : LiteralTail) -> LiteralTail {
  let mut copy = ""
  for c in self.prefix {
    copy += c.to_string()
  }
  { ..self, prefix: copy[:], }
}

///|
#cfg(not(target="js"))
#inline
fn LiteralTail::retained(self : LiteralTail) -> LiteralTail {
  self
}

///|
fn literal_tail(pattern : String) -> LiteralTail? {
  let n = pattern.length()
  // The recogniser and any overlapping prefix retries have bounded cost.
  // At most 64 literal atoms plus a repeated atom also fits the NFA budget.
  if n > 64 {
    return None
  }
  for i in 0..<n {
    let unit = pattern[i]
    match unit.to_int() {
      46 | 92 => { // . or \
        let required = pattern[n - 1].to_int() == '+'.to_int()
        guard required || pattern[n - 1].to_int() == '*'.to_int() else {
          return None
        }
        let suffix = if unit.to_int() == '.'.to_int() {
          guard n - i == 2 else { return None }
          Suffix::Dot
        } else {
          // \p{X}, \p{Xy}, and their negations. The shared category
          // table rejects unknown names instead of treating them as empty.
          guard (n - i == 6 || n - i == 7) &&
            pattern[i + 2].to_int() == '{'.to_int() &&
            pattern[n - 2].to_int() == '}'.to_int() else {
            return None
          }
          let negated = pattern[i + 1].to_int() == 'P'.to_int()
          guard negated || pattern[i + 1].to_int() == 'p'.to_int() else {
            return None
          }
          let mask = unicode_category_mask(pattern[i + 3:n - 2].to_owned())
          guard mask != 0 else { return None }
          Suffix::Category(mask, negated)
        }
        return Some({ prefix: pattern[:i], suffix, required, })
      }
      // ( ) * + ? [ ] { | } are never unescaped literals. ^ and $ are.
      40 | 41 | 42 | 43 | 63 | 91 | 93 | 123 | 124 | 125 => return None
      _ =>
        if unit.is_leading_surrogate() {
          guard i + 1 < n && pattern[i + 1].is_trailing_surrogate() else {
            return None
          }
        } else if unit.is_trailing_surrogate() {
          guard i > 0 && pattern[i - 1].is_leading_surrogate() else {
            return None
          }
        }
    }
  }
  Some({ prefix: pattern[:], suffix: Exact, required: false, })
}

///|
fn Suffix::accepts(self : Suffix, c : Char) -> Bool {
  match self {
    Exact => false
    Dot => c != '\r' && c != '\n'
    Category(mask, negated) =>
      ((mask & (1 << unicode_category_code(c))) != 0) != negated
  }
}

///|
fn LiteralTail::full_match(self : LiteralTail, input : String) -> Bool {
  if self.suffix is Exact {
    return input[:] == self.prefix
  }
  let n = self.prefix.length()
  guard input.has_prefix(self.prefix) else { return false }
  if input.length() == n {
    return !self.required
  }
  for c in input[n:] {
    if !self.suffix.accepts(c) {
      return false
    }
  }
  true
}

///|
fn LiteralTail::search(self : LiteralTail, input : String) -> Bool {
  // Exact and zero-or-more both accept the prefix by itself.
  if !self.required {
    return self.prefix.is_empty() || input.contains(self.prefix)
  }
  if self.prefix.is_empty() {
    for c in input {
      if self.suffix.accepts(c) {
        return true
      }
    }
    return false
  }
  // One accepted scalar is sufficient for '+'. If that scalar fails,
  // advance only one scalar after the start, retaining overlapping hits.
  let step = if self.prefix[0].is_leading_surrogate() { 2 } else { 1 }
  let mut offset = 0
  while input.length() - offset > self.prefix.length() {
    guard input[offset:].find(self.prefix) is Some(relative) else {
      return false
    }
    let start = offset + relative
    let end = start + self.prefix.length()
    for c in input[end:] {
      if self.suffix.accepts(c) {
        return true
      }
      break
    }
    offset = start + step
  }
  false
}
