///|
test "nested direct function AST evaluator independent of parser" {
  let registry = FuncRegistry::default()
  registry.register(
    "identity_value",
    [FuncType::ValueType],
    FuncType::ValueType,
    fn(args) { args[0] },
  )
  let mut arg = FunctionArg::Literal(Json::number(42))
  for _ in 0..<4000 {
    arg = FunctionArg::FunctionCall("identity_value", [arg])
  }
  let root = Json::null()
  assert_eq(
    eval_function_call("identity_value", [arg], root, root, registry),
    FuncValue::Value(Some(Json::number(42))),
  )
}
