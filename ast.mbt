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
// RFC 9535 §2.7 prescribes exactly one spelling for every C0 control.
let normalized_control_escapes : FixedArray[String] = [
  "\\u0000", "\\u0001", "\\u0002", "\\u0003", "\\u0004", "\\u0005", "\\u0006", "\\u0007",
  "\\b", "\\t", "\\n", "\\u000b", "\\f", "\\r", "\\u000e", "\\u000f", "\\u0010",
  "\\u0011", "\\u0012", "\\u0013", "\\u0014", "\\u0015", "\\u0016", "\\u0017", "\\u0018",
  "\\u0019", "\\u001a", "\\u001b", "\\u001c", "\\u001d", "\\u001e", "\\u001f",
]

///|
// Only ASCII control, apostrophe and backslash units need escaping. A UTF-16
// delimiter cannot split a surrogate pair; unchanged runs can be copied as-is.
fn write_normalized_name(buf : StringBuilder, name : String) -> Unit {
  let len = name.length()
  let mut begin = 0
  let mut i = 0
  while i < len {
    let c = name[i].to_int()
    if c >= 32 && c != 39 && c != 92 {
      i += 1
      continue
    }
    if i > begin {
      buf.write_view(name[begin:i])
    }
    let escaped = match c {
      39 => "\\'"
      92 => "\\\\"
      _ => normalized_control_escapes[c]
    }
    // Repeated escape units need no scalar decoding. Coalesce a run of
    // identical units so a heavily escaped member does not append once per unit.
    let start = i
    i += 1
    while i < len && name[i].to_int() == c {
      i += 1
    }
    if i == start + 1 {
      buf.write_string(escaped)
    } else {
      // The SDK's String::repeat writes once per repetition and allocates the
      // entire result. Instead double a block at most six times (<=384
      // code units), then reuse that bounded block for the rest of the run.
      let mut count = i - start
      let mut block = escaped
      let mut size = 1
      while count > 1 && size < 64 {
        if (count & 1) == 1 {
          buf.write_string(block)
        }
        count = count >> 1
        block = block + block
        size = size * 2
      }
      for _ in 0..<count {
        buf.write_string(block)
      }
    }
    begin = i
  }
  if begin == 0 {
    buf.write_string(name)
  } else if begin < len {
    buf.write_view(name[begin:len])
  }
}

///|
// Common array positions can be emitted as a complete segment without
// a temporary decimal string or three separate builder operations.
let single_digit_index_segments : FixedArray[String] = [
  "[0]", "[1]", "[2]", "[3]", "[4]", "[5]", "[6]", "[7]", "[8]", "[9]",
]

///|
/// Format a NormalizedPath according to RFC 9535 §2.7 canonical single-quoted form.
pub fn NormalizedPath::to_string(self : NormalizedPath) -> String {
  let buf = StringBuilder()
  buf.write_char('$')
  for seg in self.segments {
    match seg {
      PathSegment::Index(i) =>
        if i.reinterpret_as_uint() < 10U {
          buf.write_string(single_digit_index_segments[i])
        } else {
          buf.write_char('[')
          buf.write_string(i.to_string())
          buf.write_char(']')
        }
      PathSegment::Name(name) => {
        buf.write_string("['")
        write_normalized_name(buf, name)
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
  Index(Int64)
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
  Index(Int64)
  Slice(Int64?, Int64?, Int64?) // (start, end, step)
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
