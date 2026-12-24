///|
fn wrapped_logical(
  depth : Int32,
  left : String,
  expression : String,
  right : String,
) -> String {
  let b = StringBuilder()
  for _ in 0..<depth {
    b.write_string(left)
  }
  b.write_string(expression)
  for _ in 0..<depth {
    b.write_string(right)
  }
  b.to_string()
}

///|
test "4000 pure logical groups retain existence of null and false" {
  let input = @json.parse("[{\"flag\":null},{\"flag\":false},{}]")
  let query = "$[?" + wrapped_logical(4000, "(", "@.flag", ")") + "]"
  assert_eq(@jsonpath.query_paths(query, input), ["$[0]", "$[1]"])
}

///|
test "4000 and 4001 valid grouped negations distinguish existence and Nothing" {
  let input = @json.parse("[{\"flag\":null},{\"flag\":false},{}]")
  let even = "$[?" + wrapped_logical(4000, "!(", "@.flag", ")") + "]"
  let odd = "$[?" + wrapped_logical(4001, "!(", "@.flag", ")") + "]"
  assert_eq(@jsonpath.query_paths(even, input), ["$[0]", "$[1]"])
  assert_eq(@jsonpath.query_paths(odd, input), ["$[2]"])
}

///|
test "4000 actually nested conjunctions and disjunctions preserve boolean results" {
  let input = @json.parse(
    "[{\"a\":1,\"b\":null},{\"a\":true},{\"b\":false},{}]",
  )
  let all = "$[?" + wrapped_logical(4000, "(", "@.a", " && @.b)") + "]"
  let any = "$[?" + wrapped_logical(4000, "(", "@.a", " || @.b)") + "]"
  assert_eq(@jsonpath.query_paths(all, input), ["$[0]"])
  assert_eq(@jsonpath.query_paths(any, input), ["$[0]", "$[1]", "$[2]"])
}

///|
test "8000 flat disjunction and conjunction terms keep their original precedence" {
  let input = @json.parse(
    "[{\"a\":1,\"b\":null},{\"a\":true},{\"b\":false},{}]",
  )
  let all = StringBuilder()
  let any = StringBuilder()
  all.write_string("$[?@.a")
  any.write_string("$[?@.a")
  for _ in 0..<8000 {
    all.write_string(" && @.b")
    any.write_string(" || @.missing")
  }
  all.write_string("]")
  any.write_string(" || @.b && @.missing]")
  assert_eq(@jsonpath.query_paths(all.to_string(), input), ["$[0]"])
  assert_eq(@jsonpath.query_paths(any.to_string(), input), ["$[0]", "$[1]"])
}

///|
test "deep groups within LogicalType function argument and ordered short-circuit" {
  let invoked : Array[String] = []
  let registry = @jsonpath.FuncRegistry::default()
  registry.register(
    "mark",
    [@jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jsonpath.FuncValue::Value(Some(Json::String(s))) => {
          invoked.push(s)
          @jsonpath.FuncValue::Logical(s == "yes")
        }
        _ => @jsonpath.FuncValue::Logical(false)
      }
    },
  )
  registry.register(
    "identity",
    [@jsonpath.FuncType::LogicalType],
    @jsonpath.FuncType::LogicalType,
    fn(args) { args[0] },
  )
  let input = Json::array([Json::null()])
  let term = "(mark('yes') || mark('skip')) && !(mark('no') && mark('skip2'))"
  let query = "$[?identity(" + wrapped_logical(4000, "!(", term, ")") + ")]"
  assert_eq(@jsonpath.query_paths(query, input, registry~), ["$[0]"])
  assert_eq(invoked, ["yes", "no"])
}

///|
fn error_for_filter(query : String) -> @jsonpath.JsonPathError? {
  try {
    ignore(@jsonpath.parse(query))
    None
  } catch {
    e => Some(e)
  }
}

///|
test "deep invalid logical groups keep scalar diagnostics and static typing" {
  let depth = 4000
  let unbalanced = "$[?" + wrapped_logical(depth, "(", "@.🙂", ")")
  let missing_close = unbalanced[:unbalanced.length() - 1].to_owned() + "]"
  assert_eq(
    error_for_filter(missing_close),
    Some(@jsonpath.JsonPathError::ParseError(2 * depth + 5, "expected ')'")),
  )
  let badtype = "$[?@ || " + wrapped_logical(depth, "(", "length(@)", ")") + "]"
  assert_eq(
    error_for_filter(badtype),
    Some(
      @jsonpath.JsonPathError::TypeError(
        depth + 8,
        "function 'length' returns ValueType and cannot be used directly as a test expression",
      ),
    ),
  )
  assert_eq(
    error_for_filter("$[?!!@.a]"),
    Some(
      @jsonpath.JsonPathError::ParseError(
        4, "expected filter query or function call after '!'",
      ),
    ),
  )
}

///|
test "valid nested filter paths keep @ scope and $ root reference" {
  let mut good = Json::object({ "score": Json::number(3) })
  let mut bad = Json::object({ "score": Json::number(9) })
  let depth = 48
  for _ in 0..<depth {
    good = Json::array([good])
    bad = Json::array([bad])
  }
  let input = Json::object({
    "limit": Json::number(7),
    "items": Json::array([good, bad]),
  })
  let query = "$.items[?" +
    wrapped_logical(depth, "@[?", "@.score < $.limit", "]") +
    "]"
  assert_eq(@jsonpath.query_paths(query, input), ["$['items'][0]"])
}
