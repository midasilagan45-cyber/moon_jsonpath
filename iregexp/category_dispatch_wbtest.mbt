///|
test "category names are exact RFC spellings and masks" {
  let expected : Map[String, Int32] = {
    "L": 0x1f,
    "M": 0xe0,
    "N": 0x700,
    "P": 0x3f800,
    "Z": 0x1c0000,
    "S": 0x1e00000,
    "C": 0x3e000000,
    "Lu": 1 << 0,
    "Ll": 1 << 1,
    "Lt": 1 << 2,
    "Lm": 1 << 3,
    "Lo": 1 << 4,
    "Mn": 1 << 5,
    "Mc": 1 << 6,
    "Me": 1 << 7,
    "Nd": 1 << 8,
    "Nl": 1 << 9,
    "No": 1 << 10,
    "Pc": 1 << 11,
    "Pd": 1 << 12,
    "Ps": 1 << 13,
    "Pe": 1 << 14,
    "Pi": 1 << 15,
    "Pf": 1 << 16,
    "Po": 1 << 17,
    "Zs": 1 << 18,
    "Zl": 1 << 19,
    "Zp": 1 << 20,
    "Sm": 1 << 21,
    "Sc": 1 << 22,
    "Sk": 1 << 23,
    "So": 1 << 24,
    "Cc": 1 << 25,
    "Cf": 1 << 26,
    "Co": 1 << 27,
    "Cn": 1 << 28,
  }
  assert_eq(expected.length(), 36)
  expected.each((k, v) => assert_eq(unicode_category_mask(k), v))
  for a in 0..<128 {
    let first = a.unsafe_to_char()
    let n = String::from_array([first])
    assert_eq(unicode_category_mask(n), expected.get(n).unwrap_or(0))
    for b in 0..<128 {
      let n = String::from_array([first, b.unsafe_to_char()])
      assert_eq(unicode_category_mask(n), expected.get(n).unwrap_or(0))
    }
  }
  for
    name in [
      "", "LC", "L&", "Cs", "Luu", "Lu\u{0}", "字", "L字", "𐐀", "L🙂", "Ｌｕ",
      "Lé",
    ] {
    assert_eq(unicode_category_mask(name), 0)
  }
  let high = String::from_array([(0xD83D).unsafe_to_char()])
  let low = String::from_array([(0xDE42).unsafe_to_char()])
  for name in [high, low, "L" + high, "L" + low, high + "u", low + "u"] {
    assert_eq(unicode_category_mask(name), 0)
  }
}
