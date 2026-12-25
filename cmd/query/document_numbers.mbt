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
// A validated JSON number has at most three contiguous digit runs
// (integer, fraction, exponent) separated by at most four non-digits.
// Any token of LONG_NUMBER_TOKEN length therefore has a run longer
// than NUMBER_SAMPLE_STRIDE. Sampling at that interval must hit it.
// The bounded local run check avoids a second full lexical scan of
// ordinary large files. A long digit string can cause a harmless false
// positive; only actual parsed Number variants are repaired.
fn source_may_need_number_repair(source : StringView) -> Bool {
  let len = source.length()
  if len < LONG_NUMBER_TOKEN {
    return false
  }
  for anchor = 0; anchor < len; anchor = anchor + NUMBER_SAMPLE_STRIDE {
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
        return true
      }
    }
  }
  false
}

///|
fn number_has_clipped_exponent(text : String) -> Bool {
  if text.length() < LONG_NUMBER_TOKEN {
    return false
  }
  let marker = match text.find("e") {
    Some(offset) => Some(offset)
    None => text.find("E")
  }
  guard marker is Some(mark) else { return false }
  let mut pos = mark + 1
  if text[pos] == '+' || text[pos] == '-' {
    pos += 1
  }
  let mut magnitude = 0
  // Source token grammar was checked by @json.parse; count only until
  // the observed SDK cap is exceeded, before any possible Int32 overflow.
  for i in pos..<text.length() {
    magnitude = magnitude * 10 + text[i].to_int() - 48
    if magnitude > 100000 {
      return true
    }
  }
  false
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
