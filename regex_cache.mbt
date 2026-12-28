///|
// Per-default-registry retention, not global. The registry's two built-in
// closures share this private cache. Limits bound *retained* NFAs, not
// temporary compilation or MatchScratch allocations.
let regex_cache_pattern_limit : Int32 = 512

///|
let regex_cache_entry_limit : Int32 = 12

///|
let regex_cache_recent_limit : Int32 = 16

///|
let regex_cache_state_limit : Int32 = 32_768

///|
let regex_cache_entry_state_limit : Int64 = 8_192L

///|
// Regex is opaque in the root package. Use only its existing public AST to
// conservatively account for retained Thompson states, without exposing a
// new API or accessing the compiler's representation. Estimate only after
// successful compilation of a repeated short pattern.
fn regex_cache_state_bound(pattern : String) -> Int32? {
  let expr = @iregexp.parse(pattern) catch { _ => return None }
  let pending : Array[(@iregexp.Expr, Int64)] = [(expr, 1L)]
  let mut total : Int64 = 0L
  while pending.pop() is Some((item, copies)) {
    if copies > regex_cache_entry_state_limit - total {
      return None
    }
    match item {
      @iregexp.Expr::Empty
      | @iregexp.Expr::Literal(_)
      | @iregexp.Expr::Dot
      | @iregexp.Expr::CharClass(_, _)
      | @iregexp.Expr::UnicodeCat(_, _) =>
        // Empty needs one state; a consuming leaf needs two.
        total += 2L * copies
      @iregexp.Expr::Seq(items) => {
        // Reserve an extra state per sequence (including an empty sequence).
        total += copies
        if copies * items.length().to_int64() >
          regex_cache_entry_state_limit - total {
          return None
        }
        for child in items {
          pending.push((child, copies))
        }
      }
      @iregexp.Expr::Alt(branches) => {
        // Join and splits need at most the number of branches plus one.
        total += copies * (branches.length().to_int64() + 1L)
        if copies * branches.length().to_int64() >
          regex_cache_entry_state_limit - total {
          return None
        }
        for child in branches {
          pending.push((child, copies))
        }
      }
      @iregexp.Expr::Repeat(child, lower, upper) => {
        let count = upper.unwrap_or(lower + 1).to_int64()
        if count == 0 {
          // The builder emits one empty state without visiting the child.
          total += copies
        } else {
          let multiplicity = copies * count
          // Reserve two extra states for every copy, even mandatory ones,
          // and another state per wrapper. The real finite/unbounded builder
          // uses no more than this; multiply child cost by all copies.
          total += copies + 2L * multiplicity
          if multiplicity > regex_cache_entry_state_limit - total {
            return None
          }
          pending.push((child, multiplicity))
        }
      }
    }
    if total > regex_cache_entry_state_limit {
      return None
    }
  }
  Some(total.to_int())
}

///|
priv struct CachedRegex {
  compiled : @iregexp.Regex?
  state_bound : Int32
}

///|
priv struct RecentRegexPattern {
  pattern : String
  bypass : Bool
}

///|
priv struct RegexCache {
  // Allocate on demand; registry creation without regex use is cheap.
  mut entries : Map[String, CachedRegex]?
  // Bounded FIFO probation ring. Holes are left by admitted entries and
  // filled on the next rotation. Unique misses need no hash-map mutation.
  mut recent : Array[RecentRegexPattern?]?
  mut recent_cursor : Int32
  mut reserved_states : Int32
}

///|
fn RegexCache::new() -> RegexCache {
  { entries: None, recent: None, recent_cursor: 0, reserved_states: 0, }
}

///|
fn compile_optional_regex(pattern : String) -> @iregexp.Regex? {
  Some(@iregexp.compile(pattern)) catch {
    _ => None
  }
}

///|
fn RegexCache::find_recent(
  self : RegexCache,
  pattern : String,
) -> (Int32, Bool)? {
  if self.recent is Some(slots) {
    for i in 0..<slots.length() {
      if slots[i] is Some(entry) && entry.pattern == pattern {
        return Some((i, entry.bypass))
      }
    }
  }
  None
}

///|
// On JS an ordinary substring may share the backing storage of a much
// larger document. A short retained key must not keep that whole document
// alive. Construct from individual UTF-16 units, not a slice/view (and not
// a Unicode conversion that could replace an isolated host surrogate).
// Only called at the bounded probation retention point, never on a hit.
#cfg(target="js")
fn owned_regex_cache_key(pattern : String) -> String {
  let mut key = ""
  // Every i is in 0..<pattern.length(), so raw code-unit access is in bounds.
  // Build directly from individual unit values: avoid a mutable builder and
  // never append a slice of the source string.
  for i in 0..<pattern.length() {
    key += pattern.unsafe_get(i).unsafe_to_char().to_string()
  }
  key
}

///|
#cfg(not(target="js"))
#inline
fn owned_regex_cache_key(pattern : String) -> String {
  // Other MoonBit backends' strings do not use JS substring views.
  pattern
}

///|
fn RegexCache::note_new_recent(self : RegexCache, pattern : String) -> Unit {
  let slots = match self.recent {
    Some(slots) => slots
    None => {
      let slots : Array[RecentRegexPattern?] = Array::make(
        regex_cache_recent_limit,
        None,
      )
      self.recent = Some(slots)
      slots
    }
  }
  slots[self.recent_cursor] = Some({
    pattern: owned_regex_cache_key(pattern),
    bypass: false,
  })
  self.recent_cursor = (self.recent_cursor + 1) % regex_cache_recent_limit
}

///|
fn RegexCache::admit(
  self : RegexCache,
  compiled : @iregexp.Regex?,
  state_bound : Int32,
  recent_index : Int32,
) -> Unit {
  if state_bound < 0 ||
    state_bound.to_int64() > regex_cache_entry_state_limit ||
    state_bound > regex_cache_state_limit {
    return
  }
  let entries = match self.entries {
    Some(map) => map
    None => {
      let map : Map[String, CachedRegex] = Map([])
      self.entries = Some(map)
      map
    }
  }
  while entries.length() >= regex_cache_entry_limit ||
        self.reserved_states + state_bound > regex_cache_state_limit {
    let (key, entry) = entries.iter().next().unwrap()
    entries.remove(key)
    self.reserved_states -= entry.state_bound
  }
  // find_recent identified this exact key; compilation and state accounting
  // run no extensions. Transfer the already-owned probation key instead of
  // retaining the caller's new, possibly document-backed, equal string.
  let slots = self.recent.unwrap()
  let retained_key = slots[recent_index].unwrap().pattern
  entries[retained_key] = { compiled, state_bound, }
  self.reserved_states += state_bound
  slots[recent_index] = None
}

///|
fn RegexCache::compiled_for(
  self : RegexCache,
  pattern : String,
) -> @iregexp.Regex? {
  // Large keys are never retained, even if malformed.
  if pattern.length() > regex_cache_pattern_limit {
    return compile_optional_regex(pattern)
  }
  if self.entries is Some(entries) {
    if entries.get(pattern) is Some(entry) {
      return entry.compiled
    }
  }
  let prior = self.find_recent(pattern)
  let compiled = compile_optional_regex(pattern)
  match prior {
    None => self.note_new_recent(pattern)
    Some((_, true)) => ()
    Some((index, false)) =>
      match compiled {
        None => self.admit(None, 0, index)
        Some(_) =>
          match regex_cache_state_bound(pattern) {
            Some(bound) => self.admit(compiled, bound, index)
            None =>
              // A valid oversized automaton is used for this invocation,
              // not retained. Avoid re-estimating it within this window.
              if self.recent is Some(slots) {
                // Keep the owned key when marking an oversized entry.
                slots[index] = Some({
                  pattern: slots[index].unwrap().pattern,
                  bypass: true,
                })
              }
          }
      }
  }
  compiled
}

///|
// A short, unescaped sequence of RFC 9485 NormalChar, optionally followed
// by a single dot-star. Check the whole prefix before rejecting any input:
// e.g. the later branch of "foo|bar" can still match "bar". Non-scalar
// pattern text is left to the ordinary parser, as are all other shapes.
fn literal_full_match(pattern : String, text : String) -> Bool? {
  if pattern.length() > 64 {
    return None
  }
  let n = pattern.length()
  let tail = n >= 2 &&
    pattern[n - 2].to_int() == '.'.to_int() &&
    pattern[n - 1].to_int() == '*'.to_int()
  let end = if tail { n - 2 } else { n }
  let mut matches = if tail {
    text.length() >= end
  } else {
    text.length() == end
  }
  for i in 0..<end {
    let unit = pattern[i]
    let c = unit.to_int()
    // A surrogate is literal only as part of a valid pair.
    if unit.is_leading_surrogate() {
      if i + 1 >= end || !pattern[i + 1].is_trailing_surrogate() {
        return None
      }
    } else if unit.is_trailing_surrogate() {
      if i == 0 || !pattern[i - 1].is_leading_surrogate() {
        return None
      }
    } else {
      match c {
        // ( ) * + . ? [ \ ] { | }
        40 | 41 | 42 | 43 | 46 | 63 | 91 | 92 | 93 | 123 | 124 | 125 =>
          return None
        _ => ()
      }
    }
    if matches && text[i] != unit {
      matches = false
    }
  }
  if !matches || !tail {
    return Some(matches)
  }
  // Only the suffix is consumed by dots. CR/LF in the literal are legal.
  for i in end..<text.length() {
    let unit = text[i].to_int()
    if unit == 10 || unit == 13 {
      return Some(false)
    }
  }
  Some(true)
}

///|
// Both the standard functions and the compact AST use the same I-Regexp
// semantics, admission policy and per-query resource limits.
fn RegexCache::test_pattern(
  self : RegexCache,
  text : String,
  pattern : String,
  full : Bool,
) -> Bool {
  if full && literal_full_match(pattern, text) is Some(result) {
    return result
  }
  match self.compiled_for(pattern) {
    Some(regex) =>
      if full {
        regex.full_match(text)
      } else {
        regex.search(text)
      }
    None => false
  }
}
