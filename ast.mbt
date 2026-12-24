///|
/// A single segment in an RFC 9535 Normalized Path (§2.7).
#derive(Eq, Debug)
pub(all) enum PathSegment {
  Name(String)
  Index(Int32)
}

///|
/// An RFC 9535 §2.7 Normalized Path identifying a node's exact location in a JSON document,
/// e.g. `$['store']['book'][0]['title']`.
#derive(Eq, Debug)
pub struct NormalizedPath {
  segments : Array[PathSegment]
}

///|
pub fn NormalizedPath::root() -> NormalizedPath {
  { segments: [], }
}

///|
pub fn NormalizedPath::push_name(
  self : NormalizedPath,
  name : String,
) -> NormalizedPath {
  let next = self.segments.copy()
  next.push(PathSegment::Name(name))
  { segments: next, }
}

///|
pub fn NormalizedPath::push_index(
  self : NormalizedPath,
  idx : Int32,
) -> NormalizedPath {
  let next = self.segments.copy()
  next.push(PathSegment::Index(idx))
  { segments: next, }
}

///|
fn write_hex4(buf : StringBuilder, code : Int32) -> Unit {
  let hex = "0123456789abcdef"
  let digits : Array[Char] = []
  for c in hex {
    digits.push(c)
  }
  buf.write_char(digits[(code >> 12) & 0xF])
  buf.write_char(digits[(code >> 8) & 0xF])
  buf.write_char(digits[(code >> 4) & 0xF])
  buf.write_char(digits[code & 0xF])
}

///|
/// Format a NormalizedPath according to RFC 9535 §2.7 canonical single-quoted form.
pub fn NormalizedPath::to_string(self : NormalizedPath) -> String {
  let buf = StringBuilder()
  buf.write_char('$')
  for seg in self.segments {
    match seg {
      PathSegment::Index(i) => {
        buf.write_char('[')
        buf.write_string(i.to_string())
        buf.write_char(']')
      }
      PathSegment::Name(name) => {
        buf.write_string("['")
        for c in name {
          let cp = c.to_int()
          match c {
            '\b' => buf.write_string("\\b")
            '\f' => buf.write_string("\\f")
            '\n' => buf.write_string("\\n")
            '\r' => buf.write_string("\\r")
            '\t' => buf.write_string("\\t")
            '\'' => buf.write_string("\\'")
            '\\' => buf.write_string("\\\\")
            _ if cp >= 0x00 && cp <= 0x1F => {
              buf.write_string("\\u")
              write_hex4(buf, cp)
            }
            _ => buf.write_char(c)
          }
        }
        buf.write_string("']")
      }
    }
  }
  buf.to_string()
}

///|
pub impl Show for NormalizedPath with fn output(self, logger) {
  logger.write_string(self.to_string())
}

///|
/// A matched node in a JSONPath nodelist: its JSON value paired with its RFC 9535 Normalized Path.
#derive(Eq, Debug)
pub struct Node {
  value : Json
  path : NormalizedPath
}

///|
/// Comparison operators in RFC 9535 filter expressions.
#derive(Eq, Debug)
pub(all) enum CmpOp {
  Eq // ==
  Ne // !=
  Lt // <
  Le // <=
  Gt // >
  Ge // >=
}

///|
/// A segment in a singular query (RFC 9535 §2.3.5.1): only name or single index.
#derive(Eq, Debug)
pub(all) enum SingularSegment {
  Name(String)
  Index(Int32)
}

///|
/// A singular query (returns at most one node), valid as a Comparable in filter expressions.
#derive(Eq, Debug)
pub struct SingularQuery {
  relative : Bool // true for '@', false for '$'
  segments : Array[SingularSegment]
}

///|
/// A general query used inside a filter expression (relative '@' or absolute '$').
#derive(Eq, Debug)
pub struct FilterQuery {
  relative : Bool
  segments : Array[Segment]
}

///|
/// Argument to an RFC 9535 function extension call.
#derive(Eq, Debug)
pub(all) enum FunctionArg {
  Literal(Json)
  FilterQuery(FilterQuery)
  LogicalExpr(LogicalExpr)
  FunctionCall(String, Array[FunctionArg])
}

///|
/// Comparable operand in a comparison expression (`==`, `!=`, `<`, `<=`, `>`, `>=`).
#derive(Eq, Debug)
pub(all) enum Comparable {
  Literal(Json)
  SingularQuery(SingularQuery)
  FunctionCall(String, Array[FunctionArg])
}

///|
/// Test expression in a filter (existence test or LogicalType/NodesType function call).
#derive(Eq, Debug)
pub(all) enum TestExpr {
  FilterQuery(FilterQuery)
  FunctionCall(String, Array[FunctionArg])
}

///|
/// Logical expression in a filter selector `[? ...]`.
#derive(Eq, Debug)
pub(all) enum LogicalExpr {
  Or(Array[LogicalExpr])
  And(Array[LogicalExpr])
  Not(LogicalExpr)
  Test(TestExpr)
  Cmp(Comparable, CmpOp, Comparable)
}

///|
/// Individual selector inside a JSONPath segment.
#derive(Eq, Debug)
pub(all) enum Selector {
  Name(String)
  Wildcard
  Index(Int32)
  Slice(Int32?, Int32?, Int32?) // (start, end, step)
  Filter(LogicalExpr)
}

///|
/// A child or descendant segment in a JSONPath query.
#derive(Eq, Debug)
pub(all) enum Segment {
  Child(Array[Selector])
  Descendant(Array[Selector])
}

///|
/// A compiled RFC 9535 JSONPath query.
#derive(Eq, Debug)
pub struct Query {
  segments : Array[Segment]
}
