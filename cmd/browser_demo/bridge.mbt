///|
fn failure(kind : String, message : String) -> String {
  Json::object({
    "ok": Json::boolean(false),
    "error": Json::object({
      "kind": Json::string(kind),
      "message": Json::string(message),
    }),
  }).stringify()
}

///|
fn success(
  mode : String,
  result : Json,
  count : Int32,
  as_text : Bool,
) -> String {
  Json::object({
    "ok": Json::boolean(true),
    "mode": Json::string(mode),
    "count": Json::number(count.to_double()),
    "result": if as_text && mode == "matches" && result is Json::Array(values) {
      // One compact JSON fragment per output line, before JS can round numbers.
      Json::array(values.map(value => Json::string(value.stringify())))
    } else if as_text {
      Json::string(result.stringify())
    } else {
      result
    },
  }).stringify()
}

///|
// Demo-only budget. The library itself does not impose this UI policy.
fn document_shape(root : Json) -> (Int32, Int32)? {
  let pending = [root]
  let mut nodes = 0
  let mut width = 0
  while pending.pop() is Some(value) {
    nodes += 1
    if nodes + pending.length() > 5000 {
      return None
    }
    match value {
      Json::Array(children) => {
        if children.length() > width {
          width = children.length()
        }
        if nodes + pending.length() + children.length() > 5000 {
          return None
        }
        for child in children {
          pending.push(child)
        }
      }
      Json::Object(children) => {
        if children.length() > width {
          width = children.length()
        }
        if nodes + pending.length() + children.length() > 5000 {
          return None
        }
        for _, child in children {
          pending.push(child)
        }
      }
      _ => ()
    }
  }
  Some((nodes, width))
}

///|
fn bounded_output(
  q : @jp.Query,
  nodes : Int32,
  width : Int32,
  input_length : Int32,
) -> Bool {
  let mut bound = 1
  // Bound total duplicated document-sized output conservatively before eval.
  let byte_bound = 2097152 / (if input_length > 0 { input_length } else { 1 })
  let limit = if byte_bound < 50000 { byte_bound } else { 50000 }
  for segment in q.segments {
    let (sels, visits) = match segment {
      @jp.Segment::Child(sels) => (sels, 1)
      @jp.Segment::Descendant(sels) => (sels, nodes)
    }
    let mut factor = 0
    for sel in sels {
      let contribution = match sel {
        @jp.Selector::Name(_) | @jp.Selector::Index(_) => 1
        _ => width
      }
      factor += contribution
      if factor > limit {
        return false
      }
    }
    if factor == 0 {
      return true
    }
    if factor > limit / visits {
      return false
    }
    factor *= visits
    if bound > limit / factor {
      return false
    }
    bound *= factor
  }
  true
}

///|
/// Small JSON-in/JSON-out bridge for the browser example. Evaluation uses the
/// public MoonBit library and runs in a dedicated worker in the browser.
#export_name("run_jsonpath")
pub fn run_jsonpath(document : String, text : String, mode : String) -> String {
  run_query(document, text, mode, false)
}

///|
// Keep the original export intact. The preview also needs the serialized
// result so that JS Number conversion cannot silently change selected values.
#export_name("run_jsonpath_text")
pub fn run_jsonpath_text(
  document : String,
  text : String,
  mode : String,
) -> String {
  run_query(document, text, mode, true)
}

///|
fn run_query(
  document : String,
  text : String,
  mode : String,
  as_text : Bool,
) -> String {
  if text.length() > 1024 || document.length() > 65536 {
    return failure("demo_limit", "Input exceeds the browser demo limit.")
  }
  let q = @jp.parse(text) catch {
    e => return failure("query", Show::to_string(e))
  }
  if mode == "check" {
    return success(mode, Json::boolean(true), 1, as_text)
  }
  let root = @json.parse(
    document,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    e => return failure("json", Show::to_string(e))
  }
  guard document_shape(root) is Some((nodes, width)) else {
    return failure("demo_limit", "The demo accepts at most 5000 JSON nodes.")
  }
  if !bounded_output(q, nodes, width, document.length()) {
    return failure(
      "demo_limit", "The estimated output exceeds the demo budget.",
    )
  }
  let (result, count) = match mode {
    "nodes" => {
      let matches = q.eval(root)
      (
        Json::array(
          matches.map(fn(n) {
            Json::object({
              "path": Json::string(n.path.to_string()),
              "value": n.value,
            })
          }),
        ),
        matches.length(),
      )
    }
    "paths" => {
      let paths = q.eval_paths(root)
      (Json::array(paths.map(fn(p) { Json::string(p) })), paths.length())
    }
    "values" | "matches" => {
      let values = q.eval_values(root)
      (Json::array(values), values.length())
    }
    "first" =>
      match q.eval_first(root) {
        Some(v) =>
          (Json::object({ "found": Json::boolean(true), "value": v }), 1)
        None =>
          (
            Json::object({
              "found": Json::boolean(false),
              "value": Json::null(),
            }),
            0,
          )
      }
    "exists" => {
      let found = q.eval_exists(root)
      (Json::boolean(found), if found { 1 } else { 0 })
    }
    _ => return failure("mode", "Unknown result mode.")
  }
  let response = success(mode, result, count, as_text)
  if response.length() > 262144 {
    failure("demo_limit", "The result is too large to display.")
  } else {
    response
  }
}
