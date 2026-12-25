///|
const MAX_INPUT_BYTES : Int32 = 16777216

///|
priv enum Mode {
  Nodes
  Paths
  Values
  First
  Exists
  Check
}

///|
priv enum InputSource {
  Inline(String)
  File(String)
  Stdin
  NoInput
}

///|
priv struct Options {
  query : String
  mode : Mode
  source : InputSource
  pretty : Bool
}

///|
priv enum Command {
  Help
  Run(Options)
}

///|
priv struct CliError {
  code : Int32
  payload : Json
}

///|
fn make_error(
  code : Int32,
  kind : String,
  message : String,
  fields~ : Map[String, Json] = Map([]),
) -> CliError {
  let detail : Map[String, Json] = {
    "kind": Json::string(kind),
    "message": Json::string(message),
    "exit_code": Json::number(code.to_double()),
  }
  for key, value in fields {
    detail[key] = value
  }
  { code, payload: Json::object({ "error": Json::object(detail) }), }
}

///|
fn usage_error(message : String) -> CliError {
  make_error(2, "usage", message)
}

///|
fn input_error(kind : String, message : String) -> CliError {
  make_error(3, kind, message)
}

///|
fn limit_error() -> CliError {
  input_error("input_limit", "JSON input exceeds 16 MiB (16777216 UTF-8 bytes)")
}

///|
fn help_text() -> String {
  (
    #|moon_jsonpath query CLI (RFC 9535)
    #|
    #|Usage: moon run --target native cmd/query -- --query PATH [--mode MODE] INPUT [--pretty]
    #|
    #|Input (choose exactly one except check mode):
    #|  --json TEXT   Inline JSON (all four targets)
    #|  --file PATH   Read a UTF-8 JSON file (native / linear Wasm)
    #|  --stdin      Read UTF-8 JSON to EOF (native / linear Wasm)
    #|
    #|Modes: nodes (default), paths, values, first, exists, check
    #|  nodes: array of {path, value} objects; preserves duplicates
    #|  paths: normalized JSONPath string array
    #|  values: selected JSON values
    #|  first: {found:true,value:...} or {found:false}
    #|  exists: JSON boolean
    #|  check: validate the query without any JSON input
    #|
    #|--pretty   Indent the JSON output
    #|--help     Show this help
    #|
    #|JSON input: up to 16 MiB, no duplicate keys.
    #|Exit: 0 success (including no matches), 2 usage, 3 input, 4 JSON, 5 query.
    #|Errors are JSON on stderr; the Wasm-GC host falls back to stdout.
  )
}

///|
fn parse_mode(value : String) -> Mode? {
  match value {
    "nodes" => Some(Mode::Nodes)
    "paths" => Some(Mode::Paths)
    "values" => Some(Mode::Values)
    "first" => Some(Mode::First)
    "exists" => Some(Mode::Exists)
    "check" => Some(Mode::Check)
    _ => None
  }
}

///|
fn parse_cli(args : ArrayView[String]) -> Result[Command, CliError] {
  if args.length() == 1 && (args[0] == "--help" || args[0] == "-h") {
    return Ok(Help)
  }
  let mut query : String? = None
  let mut mode : Mode? = None
  let mut source : InputSource? = None
  let mut pretty = false
  let mut i = 0
  while i < args.length() {
    match args[i] {
      "--query" => {
        if query is Some(_) {
          return Err(usage_error("--query may be supplied only once"))
        }
        if i + 1 >= args.length() {
          return Err(usage_error("--query requires a value"))
        }
        query = Some(args[i + 1])
        i += 2
      }
      "--mode" => {
        if mode is Some(_) {
          return Err(usage_error("--mode may be supplied only once"))
        }
        if i + 1 >= args.length() {
          return Err(usage_error("--mode requires a value"))
        }
        guard parse_mode(args[i + 1]) is Some(selected) else {
          return Err(
            usage_error(
              "unknown mode; use nodes, paths, values, first, exists, or check",
            ),
          )
        }
        mode = Some(selected)
        i += 2
      }
      "--json" | "--file" as flag => {
        if source is Some(_) {
          return Err(
            usage_error("choose exactly one of --json, --file, or --stdin"),
          )
        }
        if i + 1 >= args.length() {
          return Err(usage_error("\{flag} requires a value"))
        }
        source = Some(
          if flag == "--json" {
            Inline(args[i + 1])
          } else {
            File(args[i + 1])
          },
        )
        i += 2
      }
      "--stdin" => {
        if source is Some(_) {
          return Err(
            usage_error("choose exactly one of --json, --file, or --stdin"),
          )
        }
        source = Some(Stdin)
        i += 1
      }
      "--pretty" => {
        if pretty {
          return Err(usage_error("--pretty may be supplied only once"))
        }
        pretty = true
        i += 1
      }
      "--help" | "-h" =>
        return Err(usage_error("--help must be used by itself"))
      _ => return Err(usage_error("unknown argument; see --help"))
    }
  }
  guard query is Some(query) else {
    return Err(usage_error("--query is required"))
  }
  let mode = mode.unwrap_or(Mode::Nodes)
  if mode is Mode::Check {
    if source is Some(_) {
      return Err(usage_error("check mode does not accept JSON input"))
    }
    return Ok(Run({ query, mode, source: NoInput, pretty, }))
  }
  guard source is Some(source) else {
    return Err(usage_error("choose exactly one of --json, --file, or --stdin"))
  }
  Ok(Run({ query, mode, source, pretty, }))
}

///|
fn inline_data(raw : String) -> Result[String, CliError] {
  // An argv string is already in host Unicode. Count the resulting UTF-8
  // bytes against the same policy used by the native/linear-Wasm readers.
  if raw.length() > MAX_INPUT_BYTES ||
    @utf8.encode(raw).length() > MAX_INPUT_BYTES {
    Err(limit_error())
  } else {
    Ok(raw)
  }
}

///|
fn json_data_error(e : @json.ParseError) -> CliError {
  // The SDK currently deprecates matching ParseError constructors outside
  // its package. The public ToJson representation conveys location and
  // category. Retain only known position fields, never raw document keys,
  // characters, or number text; unknown SDK representations get a generic
  // diagnostic instead of a runtime failure.
  let (tag, position) = match @json.to_json(e) {
    Json::Array([Json::String(tag), Json::Object(pos), ..]) => (tag, Some(pos))
    Json::String(tag) => (tag, None)
    _ => ("", None)
  }
  let message = match tag {
    "InvalidChar" => "invalid JSON character"
    "InvalidEof" => "unexpected end of JSON input"
    "InvalidNumber" => "invalid JSON number"
    "InvalidIdentEscape" => "invalid JSON identifier or string escape"
    "DuplicateKey" => "duplicate JSON object member"
    "DepthLimitExceeded" => "JSON nesting limit exceeded"
    _ => "invalid JSON input"
  }
  let fields : Map[String, Json] = Map([])
  if position is Some(pos) {
    if pos.get("line") is Some(Json::Number(line, ..)) {
      fields["line"] = Json::number(line)
    }
    if pos.get("column") is Some(Json::Number(column, ..)) {
      fields["column"] = Json::number(column)
    }
  }
  make_error(4, "invalid_json", message, fields~)
}

///|
fn query_error(e : @jp.JsonPathError) -> CliError {
  let (kind, position, message) = match e {
    @jp.JsonPathError::LexError(pos, msg) => ("query_lex", pos, msg)
    @jp.JsonPathError::ParseError(pos, msg) => ("query_parse", pos, msg)
    @jp.JsonPathError::TypeError(pos, msg) => ("query_type", pos, msg)
    @jp.JsonPathError::UnknownFunction(pos, name) =>
      ("unknown_function", pos, "unknown function '\{name}'")
  }
  make_error(5, kind, message, fields={
    "position": Json::number(position.to_double()),
  })
}

///|
fn check_query(query : String) -> Result[Json, CliError] {
  try {
    ignore(@jp.parse(query))
    Ok(Json::object({ "valid": Json::boolean(true) }))
  } catch {
    e => Err(query_error(e))
  }
}

///|
fn query_document(opts : Options, raw : String) -> Result[Json, CliError] {
  // A single input BOM is accepted, regardless of whether the input came
  // from an argv string or a strict UTF-8 byte stream.
  let source = raw.strip_prefix("\uFEFF").unwrap_or(raw[:])
  let doc = @json.parse(
    source,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    e => return Err(json_data_error(e))
  }
  try {
    let result = match opts.mode {
      Nodes =>
        Json::array(
          @jp.query(opts.query, doc).map(fn(node) {
            Json::object({
              "path": Json::string(node.path.to_string()),
              "value": node.value,
            })
          }),
        )
      Paths =>
        Json::array(
          @jp.query_paths(opts.query, doc).map(fn(path) { Json::string(path) }),
        )
      Values => Json::array(@jp.query_values(opts.query, doc))
      First =>
        match @jp.query_first(opts.query, doc) {
          Some(value) =>
            Json::object({ "found": Json::boolean(true), "value": value })
          None => Json::object({ "found": Json::boolean(false) })
        }
      Exists => Json::boolean(@jp.exists(opts.query, doc))
      Check => abort("internal error: check is handled without a document")
    }
    Ok(result)
  } catch {
    e => Err(query_error(e))
  }
}

///|
fn render_error(error : CliError) -> Unit {
  // The SDK explicitly places eprintln on stdout on Wasm-GC. The
  // nonzero exit status and structured error envelope still distinguish it.
  eprintln(error.payload.stringify())
  @env.exit(error.code)
}

///|
fn render_result(result : Result[Json, CliError], pretty : Bool) -> Unit {
  match result {
    Ok(value) =>
      println(
        if pretty {
          value.stringify(indent=2)
        } else {
          value.stringify()
        },
      )
    Err(error) => render_error(error)
  }
}

///|
#cfg(target="js")
fn runtime_args() -> ArrayView[String] {
  match @env.args() {
    [_, _, .. rest] => rest
    _ => []
  }
}

///|
#cfg(not(target="js"))
fn runtime_args() -> ArrayView[String] {
  match @env.args() {
    [_, .. rest] => rest
    _ => []
  }
}
