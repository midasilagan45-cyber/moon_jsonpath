///|
test "retained registry mutations remain visible to prepared filter" {
  let registry = FuncRegistry::default()
  let params : Array[FuncType] = [ValueType]
  let mut calls = 0
  registry.register("gate", params, LogicalType, fn(_) {
    calls += 1
    Logical(true)
  })
  let p = prepare_values("$[?gate(@)]", registry~)
  let doc = @json.parse("[1,2]")
  assert_eq(p.eval_values(doc), [Json::number(1), Json::number(2)])
  assert_eq(calls, 2)
  params.truncate(0)
  assert_eq(p.eval_values(doc), [])
  assert_eq(calls, 2)
  registry.funcs.remove("gate")
  assert_eq(p.eval_values(doc), [])
  assert_eq(calls, 2)
}

///|
test "prepared fallback instances own independent default registries" {
  let a = prepare_values("$[?match(@,'a.*')]")
  let b = prepare_values("$[?match(@,'a.*')]")
  guard a.plan is Fallback(_, first) else { abort("fixture") }
  guard b.plan is Fallback(_, second) else { abort("fixture") }
  assert_false(physical_equal(first.funcs, second.funcs))
  first.funcs.clear()
  let doc = @json.parse("[\"abc\",\"x\"]")
  assert_eq(a.eval_values(doc), [])
  assert_eq(b.eval_values(doc), [Json::string("abc")])
}
