///|
// A private class predicate, separate from the public, source-ordered AST.
// All 29 scalar categories plus the reserved surrogate table code fit in
// an Int32 mask; a Char never denotes a surrogate scalar.
let class_category_universe : Int32 = 0x3fffffff

///|
let class_scalar_categories : Int32 = 0x1fffffff

///|
priv enum ClassPlan {
  Raw(Array[ClassItem])
  Indexed(Int32, Array[(Int32, Int32)], Int32)
  Bits(Int32, Int32, Array[UInt32], Int32)
}

///|
fn ClassPlan::length(self : ClassPlan) -> Int32 {
  match self {
    Raw(items) => items.length()
    Indexed(count, _, _) | Bits(count, _, _, _) => count
  }
}

///|
fn fill_class_bits(words : Array[UInt32], first : Int32, last : Int32) -> Unit {
  let a = first >> 5
  let b = last >> 5
  let left = 0xFFFFFFFFU << (first & 31)
  let right = 0xFFFFFFFFU >> (31 - (last & 31))
  if a == b {
    words[a] = words[a] | (left & right)
  } else {
    words[a] = words[a] | left
    for i in (a + 1)..<b {
      words[i] = 0xFFFFFFFFU
    }
    words[b] = words[b] | right
  }
}

///|
fn ClassPlan::prepare(items : Array[ClassItem]) -> ClassPlan {
  let mut categories = 0
  let mut low = 0x110000
  let mut high = -1
  let mut word_work = 0L
  for item in items {
    match item {
      ClassItem::Category(cat, negated) => {
        let mask = unicode_category_mask(cat)
        categories = categories |
          (if negated { class_category_universe ^ mask } else { mask })
      }
      ClassItem::Single(c) => {
        let cp = c.to_int()
        if cp < low {
          low = cp
        }
        if cp > high {
          high = cp
        }
        word_work += 1L
      }
      ClassItem::Range(first, last) => {
        let a = first.to_int()
        let b = last.to_int()
        if a < low {
          low = a
        }
        if b > high {
          high = b
        }
        // Upper bound on words touched, even with arbitrary alignment.
        word_work += ((b - a) / 32 + 2).to_int64()
      }
    }
  }
  if (categories & class_scalar_categories) == class_scalar_categories ||
    high < low {
    return Indexed(items.length(), [], categories)
  }
  let span = high - low + 1
  let words = (span + 31) / 32
  // For dense/narrow sets, bypass sorting and tuple allocation entirely.
  // Both allocated words (<=2 per source item) and fill work are bounded.
  if span <= 65536 &&
    words.to_int64() <= items.length().to_int64() * 2L &&
    word_work <= items.length().to_int64() * 8L + words.to_int64() {
    let bits = Array::make(words, 0U)
    for item in items {
      match item {
        ClassItem::Single(c) => {
          let offset = c.to_int() - low
          let word = offset >> 5
          bits[word] = bits[word] | (1U << (offset & 31))
        }
        ClassItem::Range(first, last) =>
          fill_class_bits(bits, first.to_int() - low, last.to_int() - low)
        ClassItem::Category(_, _) => ()
      }
    }
    return Bits(items.length(), low, bits, categories)
  }
  let ranges : Array[(Int32, Int32)] = []
  let mut sorted = true
  let mut previous = -1
  for item in items {
    let interval = match item {
      ClassItem::Single(c) => Some((c.to_int(), c.to_int()))
      ClassItem::Range(first, last) => Some((first.to_int(), last.to_int()))
      ClassItem::Category(_, _) => None
    }
    if interval is Some(range) {
      if range.0 < previous {
        sorted = false
      }
      previous = range.0
      ranges.push(range)
    }
  }
  if !sorted {
    ranges.sort_by_key(fn(range) { range.0 })
  }
  let merged : Array[(Int32, Int32)] = []
  for range in ranges {
    match merged.last() {
      Some((first, last)) if range.0 <= last + 1 => {
        let end = if range.1 > last { range.1 } else { last }
        merged[merged.length() - 1] = (first, end)
      }
      _ => merged.push(range)
    }
  }
  Indexed(items.length(), merged, categories)
}

///|
fn Builder::class_plan(self : Builder, items : Array[ClassItem]) -> ClassPlan {
  // Tiny character classes are cheaper to retain and scan. Wider repeated
  // AST atoms share a prepared predicate by physical array identity. The
  // bounded cache is only needed during compilation; matching is read-only.
  if items.length() < 8 {
    return Raw(items)
  }
  match self.class_cache {
    Some(cache) =>
      for pair in cache {
        if physical_equal(pair.0, items) {
          return pair.1
        }
      }
    None => ()
  }
  // Avoid multiplying preparation memory for adversarial repeated classes.
  // Falling back to the original predicate is semantic-preserving, not a
  // syntax rejection and not a change to the NFA state budget.
  if items.length() > self.class_budget {
    return Raw(items)
  }
  let plan = ClassPlan::prepare(items)
  self.class_budget -= plan.length()
  match self.class_cache {
    None => self.class_cache = Some([(items, plan)])
    Some(cache) =>
      if cache.length() < 32 {
        cache.push((items, plan))
      } else {
        cache[self.class_cursor] = (items, plan)
        self.class_cursor = (self.class_cursor + 1) % 32
      }
  }
  plan
}

///|
fn ClassPlan::matches(
  self : ClassPlan,
  c : Char,
  scratch : MatchScratch,
) -> Bool {
  let cp = c.to_int()
  match self {
    Raw(items) => {
      for item in items {
        match item {
          ClassItem::Single(target) => if c == target { return true }
          ClassItem::Range(lo, hi) =>
            if cp >= lo.to_int() && cp <= hi.to_int() {
              return true
            }
          ClassItem::Category(cat, negated) => {
            let hit = (unicode_category_mask(cat) & (1 << scratch.category(c))) !=
              0
            if hit != negated {
              return true
            }
          }
        }
      }
      false
    }
    Indexed(_, ranges, categories) => {
      if (categories & class_scalar_categories) == class_scalar_categories {
        return true
      }
      let mut lo = 0
      let mut hi = ranges.length()
      while lo < hi {
        let mid = lo + (hi - lo) / 2
        let (first, last) = ranges[mid]
        if cp < first {
          hi = mid
        } else if cp > last {
          lo = mid + 1
        } else {
          return true
        }
      }
      categories != 0 && (categories & (1 << scratch.category(c))) != 0
    }
    Bits(_, low, words, categories) => {
      let offset = cp - low
      if offset >= 0 &&
        offset >> 5 < words.length() &&
        (words[offset >> 5] & (1U << (offset & 31))) != 0 {
        return true
      }
      categories != 0 && (categories & (1 << scratch.category(c))) != 0
    }
  }
}
