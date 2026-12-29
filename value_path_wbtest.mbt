///|
// Cross-check direct calls and reusable programs against the public general
// parser, including the full error (kind, scalar offset and detail).
test "single member paths handle escapes, aliases, whitespace and null" {
  let raw =
    #|{"仓":[{"a.b":"甲","🙂":null},{"a.b":false,"🙂":""}],"":{"1":0},"true":true}
  let root = @json.parse(raw)
  let other = @json.parse("{\"仓\":[{\"a.b\":1}]}")
  let doc = @json.parse("[null,0,{},[],false]")
  for
    path in [
      "$", "$.仓", "$ .仓 [ 0 ] [ 'a.b' ]", "$.仓[-1]['🙂']", "$['\\u4ed3'][0][\"\\uD83D\\uDE42\"]",
      "$['']['1']", "$.true", "$[\n\"仓\"\t] [ -2 ]['a.b']", "$[0]", "$[-1]", "$[-5]",
      "$[2147483646]", "$[-2147483647]", "$[2147483647]", "$[-2147483648]", "$[9007199254740991]",
      "$[-9007199254740991]",
    ] {
    let q = parse(path)
    let prepared = prepare_values(path)
    let registry = FuncRegistry::default()
    for value in [root, other, doc, Json::null(), root] {
      let want = q.eval_values(value)
      assert_eq(query_values(path, value), want, msg=path)
      assert_eq(prepared.eval_values(value), want, msg=path)
      assert_eq(prepared.eval_values(value, registry~), want, msg=path)
      assert_eq(query_values(path, value, registry~), want, msg=path)
    }
  }
  assert_eq(query_values("$.仓[0]['🙂']", root), [Json::null()])
  assert_eq(query_values("$.仓[-1]['a.b']", root), [Json::boolean(false)])
  assert_eq(query_values("$.仓[0]['missing']", root), [])
}

///|
test "late rejection never accepts a partial name, index or filter path" {
  let doc = @json.parse("{\"x\":[{\"v\":\"a\"},{\"v\":\"b\"}]}")
  for
    path in [
      "", " $", "$ ", "$. x", "$.x[0] ", "$.x[0].", "$.x[0]$", "$.x[0]..", "$.x[0]. v",
      "$.x[0,]", "$.x[0 1]", "$.x[0", "$.x[0.0]", "$.x[1e0]", "$.x[01]", "$.x[-0]",
      "$.x[+0]", "$.x[9007199254740992]", "$.x[-9007199254740992]", "$.x['bad\\q']",
      "$.x[0,1].v", "$.x[1,0,0].v", "$.x[::-1].v", "$.x[0:].v", "$..x[-1].v", "$.x[*].v",
      "$.x[?@.v == 'a'].v", "$.x[?@.v]$", "$.x[?@.v].v $[0]", "$.x[?@.v && $.x[0].v].v",
      "$.x[?$.x[-1]]", "$.x[?length(@.v) == 1].v", "$.x[?bogus(@)]", "$.🙂. x#",
    ] {
    compare_field_query(path, doc)
  }
}

///|
test "single member token mutations preserve diagnostics and selection" {
  let doc = @json.parse("{\"a\":[{\"b.c\":[42]}]}")
  for src in ["$.a[0]['b.c'][-1]", "$ [ 'a' ] [ -1 ]", "$.a[?@.x].v"] {
    for i in 0..<src.length() {
      let left = src[:i].to_owned()
      let right = src[i + 1:].to_owned()
      for
        change in [
          "", " ", "\t", "!", "@", "$", "[", "]", "'", "\"", ")", ",", ":", ".",
          "#", "0", "1", "-", "x", "🙂",
        ] {
        compare_field_query(left + change + right, doc)
      }
    }
  }
}

///|
test "short single path requires a full stream from root through EOF" {
  let limit = "$[0]" + ".a".repeat(29)
  let too_long = "$" + ".a".repeat(31)
  assert_eq(tokenize(limit).length(), 63)
  assert_eq(tokenize(too_long).length(), 64)
  for path in ["$", "$.仓[ -1 ]['名']", "$ [ 'a' ] .x", "$[0]", limit] {
    let p = Parser::new(tokenize(path), None)
    assert_true(p.short_value_path() is Some(_), msg=path)
  }
  for
    path in [
      " $", "$ ", "$.a[0] ", "$. x", "$.*", "$..a", "$[0,1,]", "$[-0]", "$[1.0]",
      "$[1e0]", "$[0:1]", "$[?@.x]", "$[?@]$", too_long,
    ] {
    let p = Parser::new(tokenize(path), None)
    assert_true(p.short_value_path() is None, msg=path)
    compare_field_query(path, Json::null())
  }
  let suffix = Parser::new(tokenize("$.x$[0]"), None)
  suffix.pos = 3
  assert_true(suffix.short_value_path() is None)
  let long = "$" + ".a".repeat(4096)
  compare_field_query(long, Json::null())
}

///|
test "short name and index choices keep every occurrence with its original order" {
  let root = @json.parse("{\"x\":[{\"v\":\"A\",\"w\":1},{\"v\":null,\"w\":2}]}")
  let rows = @json.parse("[[0,1],[2,3]]")
  let select = "$.x[1,0,-1,0]['w','v','w']"
  let expected = @json.parse("[2,null,2,1,\"A\",1,2,null,2,1,\"A\",1]")
  assert_eq(Json::array(query_values(select, root)), expected)
  let registry = FuncRegistry::default()
  for
    path in [
      select, "$['x','x'][0,-1].v", "$['x',0,'x'][0,'0',-2,9007199254740991].w",
      "$.[0,1]", "$['x','x'][1,0,1]['v']", "$[1,0][1,0,0]", "$['\\u0078', 'x' ][ -1,0 ]['v', 'w']",
      "$[0,1,]", "$['x',]", "$[1,,2]", "$[,0]", "$[0,1] ", "$[0,'x',*]", "$[0,1:3]",
      "$[0,?@.w]", "$['x',?@.v].w", "$[0,1]. v", "$[1,'a'] $[0]",
    ] {
    for doc in [root, rows, Json::null()] {
      compare_field_query(path, doc)
    }
  }
  for
    path in [
      select,
      "$['x',0,'x'][0,0,1].v",
      "$[1,0,1][0,-1]",
      "$[0,1]" + ".v".repeat(15),
    ] {
    let parser = Parser::new(tokenize(path), None)
    assert_true(parser.short_value_path() is Some(ShallowChild(_)), msg=path)
    let plan = prepare_values(path)
    for doc in [rows, root, rows] {
      let want = parse(path).eval_values(doc)
      assert_eq(plan.eval_values(doc, registry~), want, msg=path)
      assert_eq(query_values(path, doc, registry~), want, msg=path)
    }
  }
  let long = "$[0,1]" + ".v".repeat(16)
  assert_true(Parser::new(tokenize(long), None).short_value_path() is None)
  compare_field_query(long, rows)
}

///|
test "repeated array aliases remain live in direct and reusable results" {
  let rows : Array[Json] = [Json::number(1)]
  let doc = Json::object({ "items": Json::array(rows) })
  let key = "$['items','items']"
  let program = prepare_values(key)
  let last = prepare_values("$.items[-1]")
  let direct = query_values(key, doc)
  let reused = program.eval_values(doc)
  guard direct is [Json::Array(a), Json::Array(b)] else {
    abort("direct array aliases")
  }
  guard reused is [Json::Array(c), Json::Array(d)] else {
    abort("prepared array aliases")
  }
  for shared in [a, b, c, d] {
    assert_true(physical_equal(shared, rows))
  }
  a.push(Json::number(2))
  assert_eq(d.length(), 2)
  assert_eq(last.eval_values(doc), [Json::number(2)])
  c.push(Json::null())
  assert_eq(b.length(), 3)
  assert_eq(query_values("$.items[-1]", doc), [Json::null()])
  assert_eq(last.eval_values(doc), [Json::null()])
  direct.truncate(0)
  reused.truncate(0)
  assert_eq(query_values(key, doc).length(), 2)
  assert_eq(program.eval_values(doc).length(), 2)
  assert_eq(rows.length(), 3)
}

///|
test "child selector pairs agree with general parsing across mixed containers" {
  let object = @json.parse("{\"x\":[1,null],\"y\":{\"x\":false},\"0\":[]}")
  let array = Json::array([
    object,
    Json::array([Json::string(""), Json::null()]),
  ])
  let segments = [
    ".x", " .y", "['x']", "[ 'x', 'y', 'x' ]", "[\"0\"]", "[-1]", "[0]", "[0,0,1,-2]",
    "['0',0,-1,'x']", "[-2147483648,2147483647]", "[*]", "[:: -1]", "[-1:]", ".*",
    "..x", "[?@.x]", "[0,]", "[1.5]", ". x",
  ]
  for a in segments {
    for b in segments {
      let path = "$" + a + b
      compare_field_query(path, object)
      compare_field_query(path, array)
    }
  }
}
