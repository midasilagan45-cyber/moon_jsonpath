///|
// The SDK's decimal scanner currently caps the explicit exponent at
// 100000 before subtracting the fractional digit count. Its fast Double
// path can therefore misread a long, valid decimal whose exponent
// cancels that displacement (e.g. a mathematical 1 as a JSON value).
// CLI owns its parsed documents and retains validated lexical number
// reprs; repair only the narrow susceptible class, never reinterpret
// Json values supplied directly to the public library.
const LONG_NUMBER_TOKEN : Int32 = 32768

///|
const NUMBER_SAMPLE_STRIDE : Int32 = 4096

///|
fn decimal_unit(c : UInt16) -> Bool {
  let n = c.to_int()
  n >= 48 && n <= 57
}

///|
fn exponent_marker(c : UInt16) -> Bool {
  let n = c.to_int()
  n == 69 || n == 101
}

///|
fn numberish_unit(c : UInt16) -> Bool {
  let n = c.to_int()
  decimal_unit(c) || exponent_marker(c) || n == 46 || n == 43 || n == 45
}

///|
// The span is only a conservative lexical hint, not a parser. If this
// were a validated JSON number with an exponent, its final digit run is
// exactly the exponent, possibly preceded by a sign and then e/E.
fn span_may_have_clipped_exponent(
  source : StringView,
  lo : Int32,
  hi : Int32,
) -> Bool {
  if hi - lo < LONG_NUMBER_TOKEN {
    return false
  }
  let mut digits = hi
  while digits > lo && decimal_unit(source[digits - 1]) {
    digits -= 1
  }
  if digits == hi {
    return false
  }
  let mut marker = digits
  if marker > lo && (source[marker - 1] == '+' || source[marker - 1] == '-') {
    marker -= 1
  }
  if marker <= lo || !exponent_marker(source[marker - 1]) {
    return false
  }
  let mut magnitude = 0
  for i in digits..<hi {
    magnitude = magnitude * 10 + source[i].to_int() - 48
    if magnitude > 100000 {
      return true
    }
  }
  false
}

///|
// A validated JSON number has at most three contiguous digit runs
// (integer, fraction, exponent) separated by at most four non-digits.
// Any token of LONG_NUMBER_TOKEN length therefore has a run longer
// than NUMBER_SAMPLE_STRIDE; a stride sample must hit it. When a long
// run is found, expand its maximal number-like span. A valid numeric
// token is delimited by JSON whitespace/structure, so its complete
// spelling and exponent are included. A plain long digit string can
// now be excluded without walking the parsed tree. Number-like quoted
// strings with a clipped exponent can still be harmless false positives.
fn source_may_need_number_repair(source : StringView) -> Bool {
  let len = source.length()
  if len < LONG_NUMBER_TOKEN {
    return false
  }
  let mut anchor = 0
  while anchor < len {
    let next = anchor + NUMBER_SAMPLE_STRIDE
    if decimal_unit(source[anchor]) {
      let mut lo = anchor
      let mut count = 1
      while lo > 0 &&
            count < NUMBER_SAMPLE_STRIDE &&
            decimal_unit(source[lo - 1]) {
        lo -= 1
        count += 1
      }
      let mut hi = anchor + 1
      while hi < len && count < NUMBER_SAMPLE_STRIDE && decimal_unit(source[hi]) {
        hi += 1
        count += 1
      }
      if count == NUMBER_SAMPLE_STRIDE {
        // Initial lo..hi contains digits only. Extend over the few
        // other possible number-token characters, noting any e/E.
        let mut saw_exp = false
        while lo > 0 && numberish_unit(source[lo - 1]) {
          lo -= 1
          saw_exp = saw_exp || exponent_marker(source[lo])
        }
        while hi < len && numberish_unit(source[hi]) {
          saw_exp = saw_exp || exponent_marker(source[hi])
          hi += 1
        }
        if saw_exp && span_may_have_clipped_exponent(source, lo, hi) {
          return true
        }
        // Skip this whole rejected span, not the remainder of the
        // document. Distinct valid numeric tokens cannot share it.
        // Outside tested spans the sampling gap is still at most stride.
        // This prevents resampling huge rejected runs/punctuation chains.
        anchor = if hi > next { hi } else { next }
        continue
      }
    }
    anchor = next
  }
  false
}

///|
fn number_has_clipped_exponent(text : String) -> Bool {
  // The original Number repr is already lexically validated by the SDK.
  // Reuse exactly the same conservative exponent predicate over its
  // complete token, so preflight and repair cannot drift apart.
  span_may_have_clipped_exponent(text[:], 0, text.length())
}

///|
fn repair_long_number(value : Json) -> Result[Json?, CliError] {
  match value {
    Json::Number(_, repr~) =>
      match repr {
        Some(raw) if number_has_clipped_exponent(raw) => {
          let normalized = @decimal.normalize_valid_long_number(raw)
          let parsed = @json.parse(normalized) catch {
            _ =>
              return Err(
                make_error(
                  4, "invalid_json", "could not convert JSON document number",
                ),
              )
          }
          guard parsed is Json::Number(corrected, ..) else {
            return Err(
              make_error(
                4, "invalid_json", "could not convert JSON document number",
              ),
            )
          }
          // Retain the verified original spelling for nodes/values/first
          // output, but use the corrected binary64 value in comparisons.
          Ok(Some(Json::number(corrected, repr=raw)))
        }
        _ => Ok(None)
      }
    _ => Ok(None)
  }
}

///|
priv struct NumberArrayCursor {
  values : Array[Json]
  mut index : Int32
}

///|
priv enum NumberRepairFrame {
  ArrayFrame(NumberArrayCursor)
  ObjectFrame(Map[String, Json], Iter[(String, Json)])
}

///|
fn push_number_container(
  stack : Array[NumberRepairFrame],
  value : Json,
) -> Unit {
  match value {
    Json::Array(xs) if !xs.is_empty() =>
      stack.push(ArrayFrame({ values: xs, index: 0, }))
    Json::Object(m) if !m.is_empty() => stack.push(ObjectFrame(m, m.iter()))
    _ => ()
  }
}

///|
fn repair_document_numbers(doc : Json) -> Result[Json, CliError] {
  let root = match repair_long_number(doc) {
    Err(e) => return Err(e)
    Ok(Some(corrected)) => corrected
    Ok(None) => doc
  }
  // The freshly parsed CLI doc has no outside observers. Visit with
  // cursors, using only nesting-depth stack storage, replacing numerical
  // leaves in the original containers. Existing-key map updates preserve
  // member order and are not structural changes (no insert/remove).
  let stack : Array[NumberRepairFrame] = []
  push_number_container(stack, root)
  while stack.last() is Some(frame) {
    match frame {
      ArrayFrame(cursor) =>
        if cursor.index >= cursor.values.length() {
          ignore(stack.pop())
        } else {
          let at = cursor.index
          cursor.index += 1
          let child = cursor.values[at]
          match repair_long_number(child) {
            Err(e) => return Err(e)
            Ok(Some(corrected)) => cursor.values[at] = corrected
            Ok(None) => push_number_container(stack, child)
          }
        }
      ObjectFrame(m, iter) =>
        match iter.next() {
          None => ignore(stack.pop())
          Some((key, child)) =>
            match repair_long_number(child) {
              Err(e) => return Err(e)
              Ok(Some(corrected)) => m[key] = corrected
              Ok(None) => push_number_container(stack, child)
            }
        }
    }
  }
  Ok(root)
}

///|
fn parse_cli_document(source : StringView) -> Result[Json, CliError] {
  // The SDK still performs the complete original grammar check, duplicate
  // rejection, number-repr extraction and error-location reporting first.
  let doc = @json.parse(
    source,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    e => return Err(json_data_error(e))
  }
  if source_may_need_number_repair(source) {
    repair_document_numbers(doc)
  } else {
    Ok(doc)
  }
}
