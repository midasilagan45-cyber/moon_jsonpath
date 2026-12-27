///|
fn parser_lazy_result(
  text : String,
  registry? : @jsonpath.FuncRegistry,
) -> (@jsonpath.Query?, @jsonpath.JsonPathError?) {
  try {
    let q = match registry {
      Some(r) => @jsonpath.parse(text, registry=r)
      None => @jsonpath.parse(text)
    }
    (Some(q), None)
  } catch {
    e => (None, Some(e))
  }
}

///|
test "default and explicit standard signatures agree for valid and invalid paths" {
  let standard = @jsonpath.FuncRegistry::default()
  for
    text in [
      "$", "$.events[4,0,4,-1].id", "$.events[*].id", "$[?@.level=='ERROR']", "$[?length(@.name)==3]",
      "$[?count(@.items[*])==2]", "$[?match(@.name,'a.*')]", "$[?search(@.name,'x')]",
      "$[?length(value(@.name))==3]", "$[?no_such()]", "$[?length()]", "$[?match(@.name)]",
      "$[?length(@.names[*])==2]", "$[?match(@ [ 'name' ],'a')]", "$[?Foo()]", "$['bad",
    ] {
    assert_eq(
      parser_lazy_result(text),
      parser_lazy_result(text, registry=standard),
      msg=text,
    )
  }
  assert_eq(
    parser_lazy_result("$[?no_such()]"),
    (None, Some(@jsonpath.JsonPathError::UnknownFunction(3, "no_such"))),
  )
}

///|
test "a custom signature remains local to its parse and explicit overrides prevail" {
  let custom = @jsonpath.FuncRegistry::default()
  custom.register("private_probe", [], @jsonpath.FuncType::LogicalType, fn(_) {
    @jsonpath.FuncValue::Logical(true)
  })
  custom.register("length", [], @jsonpath.FuncType::LogicalType, fn(_) {
    @jsonpath.FuncValue::Logical(true)
  })
  let doc = @json.parse("[{\"name\":\"abc\"},{\"name\":\"x\"}]")
  let p = @jsonpath.parse("$[?private_probe()]", registry=custom)
  assert_eq(p.eval_values(doc, registry=custom).length(), 2)
  assert_eq(
    parser_lazy_result("$[?private_probe()]"),
    (None, Some(@jsonpath.JsonPathError::UnknownFunction(3, "private_probe"))),
  )
  assert_eq(
    @jsonpath.parse("$[?length()]", registry=custom)
    .eval_values(doc, registry=custom)
    .length(),
    2,
  )
  let (_, bad) = parser_lazy_result("$[?length()]")
  assert_true(bad is Some(_))
  assert_eq(
    @jsonpath.parse("$[?length(@.name)==3]").eval_values(doc).length(),
    1,
  )
}
