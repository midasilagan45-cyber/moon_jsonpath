///|
test "planning only recognizes exactly one child member/literal comparison" {
  let doc = @json.parse("[{\"x\":1},{\"x\":2}]")
  let registry = FuncRegistry::default()
  for
    pair in [
      ("$[?@.x==1]", true),
      ("$[?1==@.x]", true),
      ("$[?@.x==1].x", true),
      ("$[?@.x==1]['x','x']", false),
      ("$[?@.x==1 && !(@.x==3)]", false),
      ("$[?@.x]", false),
      ("$[?match(@.x,'1')]", false),
      ("$[?@.y[?@]]", false),
      ("$[0,?@.x]", false),
      ("$..[?@.x]", false),
      ("$[?@.x][?@]", false),
    ] {
    let (path, allowed) = pair
    let q = parse(path, registry~)
    let mut end = q.segments.length()
    while end > 0 && !segment_has_filter(q.segments[end - 1]) {
      end -= 1
    }
    assert_eq(
      first_single_callback_free_filter(q.segments, end - 1, doc) is Some(_),
      allowed,
      msg=path,
    )
  }
}

///|
test "unsupported large predicates retain full evaluation without rejection" {
  let src = "$[?@" + "&&@".repeat(120) + "]"
  let registry = FuncRegistry::default()
  let q = parse(src, registry~)
  let root = @json.parse("[null,false,0]")
  assert_true(first_single_callback_free_filter(q.segments, 0, root) is None)
  assert_eq(q.eval_first(root, registry~), Some(Json::null()))
  assert_true(q.eval_exists(root, registry~))
}

///|
test "compound, branching and existence-test expressions retain full evaluation" {
  let values = Array::makei(20, fn(i) {
    Json::object({
      "id": Json::number(i.to_double()),
      "active": Json::boolean(i == 17),
    })
  })
  let doc = Json::array(values)
  let registry = FuncRegistry::default()
  for
    path in [
      "$[?@.active==true && @.id>=0].id", "$[?@.active==true]['missing','id']", "$[?@.missing]",
    ] {
    let q = parse(path, registry~)
    assert_true(first_single_callback_free_filter(q.segments, 0, doc) is None)
    assert_eq(
      q.eval_first(doc, registry~),
      q.eval_values(doc, registry~).get(0),
    )
    assert_eq(
      q.eval_exists(doc, registry~),
      !q.eval_values(doc, registry~).is_empty(),
    )
  }
}
