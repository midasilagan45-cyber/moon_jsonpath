///|
fn wide_items() -> Array[ClassItem] {
  [
    ClassItem::Range('q', 's'),
    ClassItem::Range('b', 'd'),
    ClassItem::Single('a'),
    ClassItem::Range('d', 'g'),
    ClassItem::Single('t'),
    ClassItem::Category("Nd", false),
    ClassItem::Category("So", false),
    ClassItem::Single('🦆'),
  ]
}

///|
test "prepared class keeps source count and coalesces intervals without changing category bits" {
  let b = Builder::new()
  let items = wide_items()
  let p = b.class_plan(items)
  match p {
    Indexed(count, ranges, categories) => {
      assert_eq(count, 8)
      assert_eq(ranges, [
        ('a'.to_int(), 'g'.to_int()),
        ('q'.to_int(), 't'.to_int()),
        ('🦆'.to_int(), '🦆'.to_int()),
      ])
      assert_eq(
        categories,
        unicode_category_mask("Nd") | unicode_category_mask("So"),
      )
      match b.class_plan(items) {
        Indexed(_, again, _) => assert_true(physical_equal(ranges, again))
        _ => abort("expected a shared prepared predicate")
      }
      assert_eq(b.class_budget, 200000 - 8)
    }
    _ => abort("expected indexed class")
  }
}

///|
test "class preparation cache and memory budget are bounded, with valid raw fallback" {
  let b = Builder::new()
  for _ in 0..<33 {
    ignore(b.class_plan(wide_items()))
  }
  assert_eq(b.class_cache.unwrap().length(), 32)
  assert_eq(b.class_budget, 200000 - 33 * 8)
  b.class_budget = 7
  let items = wide_items()
  match b.class_plan(items) {
    Raw(original) => assert_true(physical_equal(items, original))
    _ => abort("expected semantic fallback")
  }
  assert_eq(b.class_budget, 7)
  let raw = Raw(items)
  let prepared = ClassPlan::prepare(items)
  for c in ['a', 'd', 'g', 't', 'z', '🙂', '𝟎', '黑'] {
    assert_eq(
      raw.matches(c, MatchScratch::new(1)),
      prepared.matches(c, MatchScratch::new(1)),
    )
  }
}

///|
test "expanded repeated character classes share prepared bits and retain the old NFA state count" {
  let re = require_automaton("[q-sb-dad-gt\\p{Nd}\\p{So}\\p{Nd}]{1000}")
  assert_eq(re.states.length(), 2000)
  let mut shared : Array[UInt32]? = None
  let mut classes = 0
  for state in re.states {
    if state is Transition::Class(_, Bits(_, _, ranges, _), _) {
      match shared {
        Some(first) => assert_true(physical_equal(first, ranges))
        None => shared = Some(ranges)
      }
      classes += 1
    }
  }
  assert_eq(classes, 1000)
}

///|
test "Unicode two-level page index and page-local runs are structurally valid" {
  let page_count = category_page_directory.length() / 2 - 1
  let run_count = category_page_offset(page_count)
  assert_eq(category_page_top.length(), 272)
  assert_eq(category_page_level.length() % 16, 0)
  assert_eq(category_page_directory.length() % 2, 0)
  assert_eq(category_page_offset(0), 0)
  assert_true(page_count > 0 && page_count <= 256)
  let mut counted = 0
  for row in category_positions {
    counted += row.length()
  }
  assert_eq(counted, run_count)
  counted = 0
  for row in category_codes {
    counted += row.length()
  }
  assert_eq(counted, run_count)
  for page in 0..<4352 {
    let block = category_page_top[page >> 4].to_int()
    assert_true(block * 16 + 15 < category_page_level.length())
    let id = category_page_level[(block << 4) + (page & 15)].to_int()
    assert_true(id < page_count)
  }
  for id in 0..<page_count {
    let lo = category_page_offset(id)
    let hi = category_page_offset(id + 1)
    assert_true(lo < hi && hi <= run_count)
    assert_eq(category_lookup_position(lo), 0)
    let mut previous = -1
    let mut previous_code = -1
    for k in lo..<hi {
      let at = category_lookup_position(k)
      let code = category_codes[k >> 7][k & 127].to_int()
      assert_true(at > previous && at <= 255)
      assert_true(code >= 0 && code <= 29 && code != previous_code)
      previous = at
      previous_code = code
    }
  }
}

///|
test "dense bitset plan spans word boundaries and does not accept padding bits" {
  let items = [
    ClassItem::Range('a', 'z'),
    ClassItem::Range('w', '\u{90}'),
    ClassItem::Single('a'),
    ClassItem::Range('q', 's'),
    ClassItem::Single('b'),
    ClassItem::Single('f'),
    ClassItem::Category("Nd", false),
    ClassItem::Single('f'),
  ]
  let plan = ClassPlan::prepare(items)
  assert_true(plan is Bits(_, _, _, _))
  let raw = ClassPlan::Raw(items)
  for cp in 0..<0x100 {
    let c = cp.to_char().unwrap()
    assert_eq(
      plan.matches(c, MatchScratch::new(1)),
      raw.matches(c, MatchScratch::new(1)),
    )
  }
}
