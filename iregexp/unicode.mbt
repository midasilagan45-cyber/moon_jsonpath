///|
/// Valid RFC 9485 §3.1 Unicode general category names.
pub fn is_valid_category(name : String) -> Bool {
  match name {
    "L"
    | "Lu"
    | "Ll"
    | "Lt"
    | "Lm"
    | "Lo"
    | "M"
    | "Mn"
    | "Mc"
    | "Me"
    | "N"
    | "Nd"
    | "Nl"
    | "No"
    | "P"
    | "Pc"
    | "Pd"
    | "Ps"
    | "Pe"
    | "Pi"
    | "Pf"
    | "Po"
    | "Z"
    | "Zs"
    | "Zl"
    | "Zp"
    | "S"
    | "Sm"
    | "Sc"
    | "Sk"
    | "So"
    | "C"
    | "Cc"
    | "Cf"
    | "Co"
    | "Cn" => true
    _ => false
  }
}

///|
/// Check whether a scalar has a Unicode 17.0.0 general category (RFC 9485).
pub fn matches_category(c : Char, cat : String) -> Bool {
  let target = (c.to_int() << 5) | 31
  let mut lo = 0
  let mut hi = category_count
  // Upper bound of packed (code point, category) keys.
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if category_word(mid) <= target {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let n = category_word(lo - 1) & 31
  match cat {
    "L" => n >= 0 && n <= 4
    "M" => n >= 5 && n <= 7
    "N" => n >= 8 && n <= 10
    "P" => n >= 11 && n <= 17
    "Z" => n >= 18 && n <= 20
    "S" => n >= 21 && n <= 24
    "C" => n >= 25 && n <= 29
    "Lu" => n == 0
    "Ll" => n == 1
    "Lt" => n == 2
    "Lm" => n == 3
    "Lo" => n == 4
    "Mn" => n == 5
    "Mc" => n == 6
    "Me" => n == 7
    "Nd" => n == 8
    "Nl" => n == 9
    "No" => n == 10
    "Pc" => n == 11
    "Pd" => n == 12
    "Ps" => n == 13
    "Pe" => n == 14
    "Pi" => n == 15
    "Pf" => n == 16
    "Po" => n == 17
    "Zs" => n == 18
    "Zl" => n == 19
    "Zp" => n == 20
    "Sm" => n == 21
    "Sc" => n == 22
    "Sk" => n == 23
    "So" => n == 24
    "Cc" => n == 25
    "Cf" => n == 26
    "Co" => n == 27
    "Cn" => n == 28
    _ => false
  }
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
