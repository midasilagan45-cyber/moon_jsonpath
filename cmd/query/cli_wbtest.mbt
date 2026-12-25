///|
fn test_options(args : Array[String]) -> Options {
  match parse_cli(args[:]) {
    Ok(Run(opts)) => opts
    _ => abort("expected parsed query command")
  }
}

///|
fn test_json_result(opts : Options, doc : String) -> Json {
  match query_document(opts, doc) {
    Ok(value) => value
    Err(_) => abort("expected successful query")
  }
}

///|
fn test_cli_error(
  result : Result[Command, CliError],
  expected_code : Int32,
) -> Unit raise {
  guard result is Err(error) else { fail("expected command-line error") }
  assert_eq(error.code, expected_code)
}

///|
test "command defaults preserve literal argv text and mode" {
  let opts = test_options(["--query", "$", "--json", "-12.5", "--pretty"])
  assert_eq(opts.query, "$")
  assert_true(opts.mode is Mode::Nodes)
  assert_true(opts.source is Inline("-12.5"))
  assert_true(opts.pretty)
  let literal_flag = test_options(["--query", "--help", "--json", "[]"])
  assert_eq(literal_flag.query, "--help")
}

///|
test "check mode is parse-only, cannot take input" {
  let opts = test_options(["--query", "$.a", "--mode", "check"])
  assert_true(opts.mode is Mode::Check)
  assert_true(opts.source is NoInput)
  guard check_query(opts.query) is Ok(result) else { fail("check failed") }
  assert_eq(result, @json.parse("{\"valid\":true}"))
  test_cli_error(parse_cli(["--query", "$", "--mode", "check", "--stdin"]), 2)
}

///|
test "invalid option combinations are rejected before I/O" {
  for
    args in [
      [],
      ["--query"],
      ["--query", "$", "--json"],
      ["--query", "$"],
      ["--query", "$", "--mode", "bogus", "--json", "null"],
      ["--query", "$", "--query", "$", "--json", "null"],
      ["--query", "$", "--json", "null", "--stdin"],
      ["--query", "$", "--file", "a", "--file", "b"],
      ["--query", "$", "--json", "null", "--pretty", "--pretty"],
      ["--query", "$", "--json", "null", "--mode", "first", "--mode", "nodes"],
    ] {
    test_cli_error(parse_cli(args[:]), 2)
  }
  assert_true(parse_cli(["--help"]) is Ok(Help))
}

///|
test "nodes and normalized paths preserve duplicates and Unicode" {
  let query = "$['a\\'b'][0,0,-1]"
  let raw = "{\"a'b\":[\"😀\",null]}"
  let nodes = test_options(["--query", query, "--json", raw])
  let values = test_options([
    "--query", query, "--json", raw, "--mode", "values",
  ])
  let paths = test_options(["--query", query, "--json", raw, "--mode", "paths"])
  assert_eq(
    test_json_result(values, raw),
    @json.parse("[\"😀\",\"😀\",null]"),
  )
  assert_eq(
    test_json_result(paths, raw),
    @json.parse("[\"$['a\\\\'b'][0]\",\"$['a\\\\'b'][0]\",\"$['a\\\\'b'][1]\"]"),
  )
  assert_eq(
    test_json_result(nodes, raw),
    @json.parse(
      "[{\"path\":\"$['a\\\\'b'][0]\",\"value\":\"😀\"},{\"path\":\"$['a\\\\'b'][0]\",\"value\":\"😀\"},{\"path\":\"$['a\\\\'b'][1]\",\"value\":null}]",
    ),
  )
}

///|
test "first and exists distinguish present null and missing" {
  let first = test_options([
    "--query", "$.x", "--json", "null", "--mode", "first",
  ])
  let exists = test_options([
    "--query", "$.x", "--json", "null", "--mode", "exists",
  ])
  assert_eq(
    test_json_result(first, "{\"x\":null}"),
    @json.parse("{\"found\":true,\"value\":null}"),
  )
  assert_eq(test_json_result(first, "{}"), @json.parse("{\"found\":false}"))
  assert_eq(test_json_result(exists, "{\"x\":null}"), Json::boolean(true))
  assert_eq(test_json_result(exists, "{}"), Json::boolean(false))
}

///|
test "document diagnostics redact duplicate keys and retain SDK coordinates" {
  let opts = test_options(["--query", "$", "--json", "null"])
  guard query_document(opts, "{\"secret-marker\":1,\"secret-marker\":2}")
    is Err(e) else {
    fail("duplicate key accepted")
  }
  assert_eq(e.code, 4)
  assert_true(!e.payload.stringify().contains("secret-marker"))
  guard query_document(opts, "[\n\"😀\"😀]") is Err(e) else {
    fail("invalid JSON accepted")
  }
  assert_eq(
    e.payload,
    @json.parse(
      "{\"error\":{\"kind\":\"invalid_json\",\"message\":\"invalid JSON character\",\"exit_code\":4,\"line\":2,\"column\":4}}",
    ),
  )
}

///|
test "query diagnostics use scalar position and typed category" {
  guard check_query("$['😀']#") is Err(e) else {
    fail("invalid query accepted")
  }
  assert_eq(e.code, 5)
  assert_eq(
    e.payload,
    @json.parse(
      "{\"error\":{\"kind\":\"query_lex\",\"message\":\"unexpected character '#'\" ,\"exit_code\":5,\"position\":6}}",
    ),
  )
  guard check_query("$[?nosuch(@)]") is Err(e) else {
    fail("unknown function accepted")
  }
  assert_eq(
    e.payload,
    @json.parse(
      "{\"error\":{\"kind\":\"unknown_function\",\"message\":\"unknown function 'nosuch'\",\"exit_code\":5,\"position\":3}}",
    ),
  )
}

///|
test "valid JSON number representations remain JSON and one BOM is accepted" {
  let opts = test_options([
    "--query", "$[*]", "--json", "null", "--mode", "values",
  ])
  let literal = "[1.00e+0,-0,9007199254740993,1e400]"
  assert_eq(test_json_result(opts, literal).stringify(), literal)
  assert_eq(test_json_result(opts, "\uFEFF[1]").stringify(), "[1]")
  assert_true(query_document(opts, "\uFEFF\uFEFF[1]") is Err(_))
}
