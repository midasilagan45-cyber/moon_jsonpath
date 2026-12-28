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
fn category_page_offset(index : Int32) -> Int32 {
  let offset = index << 1
  (category_page_directory[offset].to_int() << 8) |
  category_page_directory[offset + 1].to_int()
}

///|
fn category_lookup_position(index : Int32) -> Int32 {
  category_positions[index >> 7][index & 127].to_int()
}

///|
fn unicode_category_code(c : Char) -> Int32 {
  let cp = c.to_int()
  if cp < 128 {
    return category_ascii[cp].to_int()
  }
  let page = cp >> 8
  let block = category_page_top[page >> 4].to_int()
  let page_id = category_page_level[(block << 4) + (page & 15)].to_int()
  let low = cp & 255
  let mut lo = category_page_offset(page_id)
  let mut hi = category_page_offset(page_id + 1)
  // Every page's initial run starts at zero; search only that page.
  while lo + 1 < hi {
    let mid = lo + (hi - lo) / 2
    if category_lookup_position(mid) <= low {
      lo = mid
    } else {
      hi = mid
    }
  }
  category_codes[lo >> 7][lo & 127].to_int()
}

///|
/// Check whether a scalar has a Unicode 17.0.0 general category (RFC 9485).
pub fn matches_category(c : Char, cat : String) -> Bool {
  let mask = unicode_category_mask(cat)
  mask != 0 && (mask & (1 << unicode_category_code(c))) != 0
}
