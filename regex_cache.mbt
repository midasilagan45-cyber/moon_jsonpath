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
  slots[self.recent_cursor] = Some({ pattern, bypass: false, })
  self.recent_cursor = (self.recent_cursor + 1) % regex_cache_recent_limit
}

///|
fn RegexCache::admit(
  self : RegexCache,
  pattern : String,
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
  entries[pattern] = { compiled, state_bound, }
  self.reserved_states += state_bound
  if self.recent is Some(slots) {
    slots[recent_index] = None
  }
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
        None => self.admit(pattern, None, 0, index)
        Some(_) =>
          match regex_cache_state_bound(pattern) {
            Some(bound) => self.admit(pattern, compiled, bound, index)
            None =>
              // A valid oversized automaton is used for this invocation,
              // not retained. Avoid re-estimating it within this window.
              if self.recent is Some(slots) {
                slots[index] = Some({ pattern, bypass: true, })
              }
          }
      }
  }
  compiled
}
