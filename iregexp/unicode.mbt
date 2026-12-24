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
/// Check whether a Unicode scalar value belongs to the given RFC 9485 general category.
pub fn matches_category(c : Char, cat : String) -> Bool {
  let cp = c.to_int()
  match cat {
    "Lu" =>
      (cp >= 0x0041 && cp <= 0x005A) ||
      (cp >= 0x00C0 && cp <= 0x00D6) ||
      (cp >= 0x00D8 && cp <= 0x00DE) ||
      (cp >= 0x0391 && cp <= 0x03A9) ||
      (cp >= 0x0410 && cp <= 0x042F)
    "Ll" =>
      (cp >= 0x0061 && cp <= 0x007A) ||
      (cp >= 0x00DF && cp <= 0x00F6) ||
      (cp >= 0x00F8 && cp <= 0x00FF) ||
      (cp >= 0x03B1 && cp <= 0x03C9) ||
      (cp >= 0x0430 && cp <= 0x044F)
    "Lt" => cp == 0x01C5 || cp == 0x01C8 || cp == 0x01CB || cp == 0x01F2
    "Lm" => (cp >= 0x02B0 && cp <= 0x02C1) || (cp >= 0x02C6 && cp <= 0x02D1)
    "Lo" =>
      (cp >= 0x4E00 && cp <= 0x9FFF) || // CJK Unified Ideographs
      (cp >= 0x3400 && cp <= 0x4DBF) || // CJK Extension A
      (cp >= 0x3041 && cp <= 0x3096) || // Hiragana
      (cp >= 0x30A1 && cp <= 0x30FA) || // Katakana
      (cp >= 0xAC00 && cp <= 0xD7A3) || // Hangul Syllables
      (cp >= 0x0620 && cp <= 0x064A) // Arabic letters
    "L" =>
      matches_category(c, "Lu") ||
      matches_category(c, "Ll") ||
      matches_category(c, "Lt") ||
      matches_category(c, "Lm") ||
      matches_category(c, "Lo")
    "Nd" =>
      (cp >= 0x0030 && cp <= 0x0039) ||
      (cp >= 0x0660 && cp <= 0x0669) ||
      (cp >= 0xFF10 && cp <= 0xFF19)
    "Nl" => cp >= 0x2160 && cp <= 0x2182
    "No" =>
      cp == 0x00B2 ||
      cp == 0x00B3 ||
      cp == 0x00B9 ||
      (cp >= 0x00BC && cp <= 0x00BE)
    "N" =>
      matches_category(c, "Nd") ||
      matches_category(c, "Nl") ||
      matches_category(c, "No")
    "Mn" => cp >= 0x0300 && cp <= 0x036F
    "Mc" => cp >= 0x0903 && cp <= 0x0903
    "Me" => cp >= 0x20DD && cp <= 0x20E0
    "M" =>
      matches_category(c, "Mn") ||
      matches_category(c, "Mc") ||
      matches_category(c, "Me")
    "Pc" => cp == 0x005F // '_'
    "Pd" => cp == 0x002D || cp == 0x2013 || cp == 0x2014
    "Ps" => cp == 0x0028 || cp == 0x005B || cp == 0x007B || cp == 0xFF08
    "Pe" => cp == 0x0029 || cp == 0x005D || cp == 0x007D || cp == 0xFF09
    "Pi" => cp == 0x00AB || cp == 0x2018 || cp == 0x201C
    "Pf" => cp == 0x00BB || cp == 0x2019 || cp == 0x201D
    "Po" =>
      cp == 0x0021 ||
      cp == 0x0022 ||
      cp == 0x0023 ||
      cp == 0x0025 ||
      cp == 0x0026 ||
      cp == 0x0027 ||
      cp == 0x002A ||
      cp == 0x002C ||
      cp == 0x002E ||
      cp == 0x002F ||
      cp == 0x003A ||
      cp == 0x003B ||
      cp == 0x003F ||
      cp == 0x0040 ||
      cp == 0x005C ||
      cp == 0x3001 ||
      cp == 0x3002 ||
      cp == 0xFF0C
    "P" =>
      matches_category(c, "Pc") ||
      matches_category(c, "Pd") ||
      matches_category(c, "Ps") ||
      matches_category(c, "Pe") ||
      matches_category(c, "Pi") ||
      matches_category(c, "Pf") ||
      matches_category(c, "Po")
    "Zs" => cp == 0x0020 || cp == 0x00A0 || cp == 0x3000
    "Zl" => cp == 0x2028
    "Zp" => cp == 0x2029
    "Z" =>
      matches_category(c, "Zs") ||
      matches_category(c, "Zl") ||
      matches_category(c, "Zp")
    "Sm" =>
      cp == 0x002B ||
      (cp >= 0x003C && cp <= 0x003E) ||
      cp == 0x007C ||
      cp == 0x007E ||
      cp == 0x00AC ||
      cp == 0x00B1 ||
      cp == 0x00D7 ||
      cp == 0x00F7
    "Sc" =>
      cp == 0x0024 ||
      cp == 0x00A2 ||
      cp == 0x00A3 ||
      cp == 0x00A5 ||
      cp == 0x20AC
    "Sk" => cp == 0x005E || cp == 0x0060 || cp == 0x00A8 || cp == 0x00AF
    "So" =>
      cp == 0x00A6 ||
      cp == 0x00A9 ||
      cp == 0x00AE ||
      cp == 0x00B0 ||
      (cp >= 0x2600 && cp <= 0x27BF) ||
      (cp >= 0x1F300 && cp <= 0x1FAFF)
    "S" =>
      matches_category(c, "Sm") ||
      matches_category(c, "Sc") ||
      matches_category(c, "Sk") ||
      matches_category(c, "So")
    "Cc" => (cp >= 0x0000 && cp <= 0x001F) || (cp >= 0x007F && cp <= 0x009F)
    "Cf" =>
      cp == 0x00AD ||
      cp == 0x200B ||
      cp == 0x200C ||
      cp == 0x200D ||
      cp == 0xFEFF
    "Co" => cp >= 0xE000 && cp <= 0xF8FF
    "Cn" => false
    "C" =>
      matches_category(c, "Cc") ||
      matches_category(c, "Cf") ||
      matches_category(c, "Co")
    _ => false
  }
}
