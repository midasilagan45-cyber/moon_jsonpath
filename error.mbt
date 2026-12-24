///|
/// Structured errors produced while lexing, parsing, type-checking, or evaluating a JSONPath query.
#derive(Eq, Debug)
pub(all) suberror JsonPathError {
  LexError(Int32, String)
  ParseError(Int32, String)
  TypeError(Int32, String)
  UnknownFunction(Int32, String)
}

///|
pub impl Show for JsonPathError with fn output(self, logger) {
  match self {
    LexError(pos, msg) => logger.write_string("LexError at \{pos}: \{msg}")
    ParseError(pos, msg) => logger.write_string("ParseError at \{pos}: \{msg}")
    TypeError(pos, msg) => logger.write_string("TypeError at \{pos}: \{msg}")
    UnknownFunction(pos, name) =>
      logger.write_string("UnknownFunction at \{pos}: '\{name}'")
  }
}
