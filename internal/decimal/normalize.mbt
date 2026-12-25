///|
// The input is an ASCII number whose full RFC grammar is already checked.
// Preserve its exact decimal value while eliminating insignificant zeros and
// absorbing the decimal-point position into the explicit exponent before
// asking the SDK to round it to Double. This avoids an SDK exponent cap
// being applied before cancellation by a long fractional prefix.
pub fn normalize_valid_long_number(text : String) -> String {
  let len = text.length()
  let negative = text[0] == '-'
  let start = if negative { 1 } else { 0 }
  let mut i = start
  // These counts cannot exceed the ASCII token length, an Int32.
  let mut integer_digits = 0
  let mut digit_index = 0
  let mut point = -1
  let mut first = -1
  let mut first_digit = 0
  let mut last = -1
  while i < len {
    let c = text[i]
    if c == 'e' || c == 'E' {
      break
    }
    if c == '.' {
      point = i
    } else {
      if point < 0 {
        integer_digits += 1
      }
      if c != '0' {
        if first < 0 {
          first = i
          first_digit = digit_index
        }
        last = i
      }
      digit_index += 1
    }
    i += 1
  }
  if first < 0 {
    return if negative { "-0" } else { "0" }
  }
  let mut exp = 0L
  let mut exp_negative = false
  if i < len {
    i += 1
    if text[i] == '+' || text[i] == '-' {
      exp_negative = text[i] == '-'
      i += 1
    }
    // The point displacement is bounded by the length of the ASCII
    // token. Beyond len+1000, no cancellation could bring the value
    // into the binary64 range. Int64 multiplication is bounded here.
    let cap = len.to_int64() + 1000L
    while i < len {
      let digit = text[i].to_int() - '0'.to_int()
      // Leading exponent zeros do not require boxed Int64 arithmetic.
      if exp < cap && (exp != 0L || digit != 0) {
        let next = exp * 10L + digit.to_int64()
        exp = if next > cap { cap } else { next }
      }
      i += 1
    }
  }
  let e = (if exp_negative { -exp } else { exp }) +
    integer_digits.to_int64() -
    first_digit.to_int64() -
    1L
  // At decimal orders outside these bounds every nonzero significand
  // rounds to infinity or signed zero under the existing Double policy.
  // Delegate even these to the same SDK parser; do not invent a new
  // non-finite-number comparison policy.
  if e > 308L {
    return if negative { "-1e309" } else { "1e309" }
  }
  if e < -324L {
    return if negative { "-1e-325" } else { "1e-325" }
  }
  let buf = StringBuilder()
  if negative {
    buf.write_char('-')
  }
  buf.write_view(text[first:first + 1])
  if last > first {
    buf.write_char('.')
    if point > first && point <= last {
      // Both slices contain only digits. A StringView avoids copying the
      // potentially long significant coefficient before writing it.
      buf.write_view(text[first + 1:point])
      buf.write_view(text[point + 1:last + 1])
    } else {
      buf.write_view(text[first + 1:last + 1])
    }
  }
  buf.write_char('e')
  buf.write_string(e.to_string())
  buf.to_string()
}
