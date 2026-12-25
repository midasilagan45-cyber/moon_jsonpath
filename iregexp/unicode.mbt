///|
// The category codes are the fixed order in make_unicode_table.py. Mask
// construction is independent of the scalar lookup, so one classification
// can answer any number of positive/negative predicates.
fn unicode_category_mask(name : String) -> Int32 {
  match name {
    "L" => 0x1f
    "M" => 0xe0
    "N" => 0x700
    "P" => 0x3f800
    "Z" => 0x1c0000
    "S" => 0x1e00000
    "C" => 0x3e000000
    "Lu" => 1 << 0
    "Ll" => 1 << 1
    "Lt" => 1 << 2
    "Lm" => 1 << 3
    "Lo" => 1 << 4
    "Mn" => 1 << 5
    "Mc" => 1 << 6
    "Me" => 1 << 7
    "Nd" => 1 << 8
    "Nl" => 1 << 9
    "No" => 1 << 10
    "Pc" => 1 << 11
    "Pd" => 1 << 12
    "Ps" => 1 << 13
    "Pe" => 1 << 14
    "Pi" => 1 << 15
    "Pf" => 1 << 16
    "Po" => 1 << 17
    "Zs" => 1 << 18
    "Zl" => 1 << 19
    "Zp" => 1 << 20
    "Sm" => 1 << 21
    "Sc" => 1 << 22
    "Sk" => 1 << 23
    "So" => 1 << 24
    "Cc" => 1 << 25
    "Cf" => 1 << 26
    "Co" => 1 << 27
    "Cn" => 1 << 28
    // General-category Cs is deliberately not an I-Regexp category name.
    _ => 0
  }
}

///|
/// Valid RFC 9485 §3.1 Unicode general category names.
pub fn is_valid_category(name : String) -> Bool {
  unicode_category_mask(name) != 0
}

///|
fn category_page_word(index : Int32) -> Int32 {
  let row = category_page_chunks[index >> 6]
  let offset = (index & 63) << 1
  (row[offset].to_int() << 8) | row[offset + 1].to_int()
}

///|
fn unicode_category_code(c : Char) -> Int32 {
  let cp = c.to_int()
  if cp < 128 {
    return category_ascii[cp].to_int()
  }
  let page = cp >> 8
  let target = (cp << 5) | 31
  let mut lo = category_page_word(page)
  let mut hi = if page == 0x10ff {
    category_count
  } else {
    category_page_word(page + 1) + 1
  }
  // Upper bound in the page's actual category runs, not the entire table.
  // lo already contains the page start and cannot exceed the target.
  while lo + 1 < hi {
    let mid = lo + (hi - lo) / 2
    if category_word(mid) <= target {
      lo = mid
    } else {
      hi = mid
    }
  }
  category_word(lo) & 31
}

///|
/// Check whether a scalar has a Unicode 17.0.0 general category (RFC 9485).
pub fn matches_category(c : Char, cat : String) -> Bool {
  let mask = unicode_category_mask(cat)
  mask != 0 && (mask & (1 << unicode_category_code(c))) != 0
}

///|
fn category_word(index : Int32) -> Int32 {
  let row = category_chunks[index >> 5]
  let offset = (index & 31) << 2
  (row[offset].to_int() << 24) |
  (row[offset + 1].to_int() << 16) |
  (row[offset + 2].to_int() << 8) |
  row[offset + 3].to_int()
}
