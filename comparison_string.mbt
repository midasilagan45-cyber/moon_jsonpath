///|
// A whole-prefix check has dedicated value equality on JS; a temporary
// StringView-to-owned uses the host substring there. Native/Wasm use the
// SDK's range comparison without copying a UTF-16 prefix.
#cfg(target="js")
fn whole_short_prefix_equal(shorter : String, longer : String) -> Bool {
  let len = shorter.length()
  match longer.get_view(start=0, end=len) {
    Some(view) => view.to_owned() == shorter
    // A shorter string can end at a code-unit offset inside the longer
    // string's surrogate pair. Compare units without constructing a view.
    None => longer.range_equal(shorter, start=0, other_start=0, len~)
  }
}

///|
#cfg(not(target="js"))
fn whole_short_prefix_equal(shorter : String, longer : String) -> Bool {
  longer.range_equal(shorter, start=0, other_start=0, len=shorter.length())
}

///|
// JS whole-string equality can compare short substring views in the host
// instead of a code-unit-at-a-time MoonBit loop. These views are bounded to
// a single block; native/Wasm use the non-copying SDK range comparison.
#cfg(target="js")
fn comparison_block_equal(left : String, right : String, at : Int32) -> Bool {
  match
    (
      left.get_view(start=at, end=at + 512),
      right.get_view(start=at, end=at + 512),
    ) {
    (Some(a), Some(b)) => a.to_owned() == b.to_owned()
    // UTF-16 equality itself can cross a pair boundary; safe StringViews
    // cannot. Never ask the view constructor to split a surrogate pair.
    _ => left.range_equal(right, start=at, other_start=at, len=512)
  }
}

///|
#cfg(not(target="js"))
fn comparison_block_equal(left : String, right : String, at : Int32) -> Bool {
  left.range_equal(right, start=at, other_start=at, len=512)
}

///|
fn unequal_scalar_units(
  left : String,
  right : String,
  i : Int32,
  x : UInt16,
  y : UInt16,
) -> Int32 {
  let raw = if x < y { -1 } else { 1 }
  if !x.is_leading_surrogate() && !y.is_leading_surrogate() {
    return raw
  }
  // For well-formed UTF-16, the first distinct units are either both
  // ordinary BMP units, both high surrogates, or both low surrogates
  // following an identical high surrogate; raw order suffices there.
  // A valid high surrogate opposed to a BMP unit represents a scalar
  // >= U+10000, which is greater than every BMP scalar, even U+E000..FFFF.
  // Check the pair rather than assuming malformed host strings are scalars.
  let x_pair = x.is_leading_surrogate() &&
    i + 1 < left.length() &&
    left[i + 1].is_trailing_surrogate()
  let y_pair = y.is_leading_surrogate() &&
    i + 1 < right.length() &&
    right[i + 1].is_trailing_surrogate()
  if x_pair != y_pair {
    return if x_pair { 1 } else { -1 }
  }
  raw
}

///|
// MoonBit's Compare for String is UTF-16 shortlex (length first), and
// lexical_compare still orders UTF-16 code units. RFC 9535 orders strings
// lexicographically by Unicode scalar values instead.
fn scalar_string_compare(left : String, right : String) -> Int32 {
  let ln = left.length()
  let rn = right.length()
  let end = if ln < rn { ln } else { rn }
  let mut i = 0
  // Small ordinary strings and early differences avoid range calls and
  // read each mismatching unit only once.
  let initial = if end < 8 { end } else { 8 }
  while i < initial {
    let x = left[i]
    let y = right[i]
    if x != y {
      return unequal_scalar_units(left, right, i, x, y)
    }
    i += 1
  }
  if end >= 128 && ln != rn {
    if ln < rn && whole_short_prefix_equal(left, right) {
      return -1
    }
    if rn < ln && whole_short_prefix_equal(right, left) {
      return 1
    }
  }
  // Skip equal blocks of code units, including boundaries inside valid
  // surrogate pairs. On a mismatching block, inspect its first difference.
  while end - i >= 512 && comparison_block_equal(left, right, i) {
    i += 512
  }
  while i < end {
    let x = left[i]
    let y = right[i]
    if x != y {
      return unequal_scalar_units(left, right, i, x, y)
    }
    i += 1
  }
  // A prefix of a valid scalar sequence ends at a scalar boundary.
  if ln < rn {
    -1
  } else if ln > rn {
    1
  } else {
    0
  }
}
