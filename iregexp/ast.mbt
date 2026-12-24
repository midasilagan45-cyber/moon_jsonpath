///|
/// Errors raised while parsing or compiling an RFC 9485 I-Regexp pattern.
#derive(Eq, Debug)
pub(all) suberror RegexError {
  UnexpectedEof(Int32)
  UnexpectedChar(Int32, Char)
  InvalidEscape(Int32, String)
  InvalidRange(Int32, Char, Char)
  InvalidQuantifier(Int32, String)
  UnknownCategory(Int32, String)
  UnclosedGroup(Int32)
  UnclosedClass(Int32)
}

///|
/// Item inside a character class `[...]`.
#derive(Eq, Debug)
pub(all) enum ClassItem {
  Single(Char)
  Range(Char, Char)
  Category(String, Bool) // (category_name, negated)
}

///|
/// Abstract syntax tree for RFC 9485 I-Regexp.
#derive(Eq, Debug)
pub(all) enum Expr {
  Empty
  Literal(Char)
  Dot // Any char except '\n' and '\r' (RFC 9485 §3.2)
  CharClass(Bool, Array[ClassItem]) // (negated, items)
  UnicodeCat(String, Bool) // (category_name, negated)
  Seq(Array[Expr])
  Alt(Array[Expr])
  Repeat(Expr, Int32, Int32?) // (inner, min, max: None means unbounded)
}
