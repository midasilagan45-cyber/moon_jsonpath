///|
test "deep concrete path and public path segments remain exact" {
  let path = StringBuilder()
  let normal = StringBuilder()
  let mut doc = Json::null()
  path.write_char('$')
  normal.write_char('$')
  for _ in 0..<4000 {
    doc = Json::array([doc])
    path.write_string("[-1]")
    normal.write_string("[0]")
  }
  let nodes = @jsonpath.query(path.to_string(), doc)
  assert_eq(nodes.length(), 1)
  assert_eq(nodes[0].value, Json::null())
  assert_eq(nodes[0].path.segments.length(), 4000)
  for step in nodes[0].path.segments {
    assert_eq(step, @jsonpath.PathSegment::Index(0))
  }
  assert_eq(nodes[0].path.to_string(), normal.to_string())
}

///|
test "deep wildcard stages restore exact prefix after failed branch" {
  let depth = 1500
  let mut dead = Json::object({ "wrong": Json::number(0) })
  let mut good = Json::object({ "wanted": Json::number(7) })
  let path = StringBuilder()
  let normal = StringBuilder()
  path.write_string("$[*]")
  normal.write_string("$[1]")
  for _ in 0..<depth {
    dead = Json::array([dead])
    good = Json::array([good])
    path.write_string("[*]")
    normal.write_string("[0]")
  }
  path.write_string(".wanted")
  normal.write_string("['wanted']")
  assert_eq(
    @jsonpath.query_paths(path.to_string(), Json::array([dead, good])),
    [normal.to_string()],
  )
}

///|
test "descendant stage after selected ancestor and resumed descendants" {
  let doc = @json.parse(
    "{\"branch\":[{\"hit\":1,\"deep\":{\"hit\":2}},{\"hit\":null}],\"other\":{\"branch\":[{\"hit\":3}]}}",
  )
  let q = "$..['branch','branch'][::-1]..['hit','hit']"
  let expected = [
    "$['branch'][1]['hit']", "$['branch'][1]['hit']", "$['branch'][0]['hit']", "$['branch'][0]['hit']",
    "$['branch'][0]['deep']['hit']", "$['branch'][0]['deep']['hit']", "$['branch'][1]['hit']",
    "$['branch'][1]['hit']", "$['branch'][0]['hit']", "$['branch'][0]['hit']", "$['branch'][0]['deep']['hit']",
    "$['branch'][0]['deep']['hit']", "$['other']['branch'][0]['hit']", "$['other']['branch'][0]['hit']",
    "$['other']['branch'][0]['hit']", "$['other']['branch'][0]['hit']",
  ]
  assert_eq(@jsonpath.query_paths(q, doc), expected)
}

///|
test "result paths are independent mutable arrays even for duplicate matches" {
  let doc = @json.parse("{\"x\":[{\"y\":1},{\"y\":2}]}")
  let q = @jsonpath.parse("$['x','x'][*].y")
  let nodes = q.eval(doc)
  nodes[0].path.segments[0] = @jsonpath.PathSegment::Name("changed")
  nodes[0].path.segments.push(@jsonpath.PathSegment::Index(99))
  assert_eq(nodes[0].path.to_string(), "$['changed'][0]['y'][99]")
  assert_eq(nodes[1].path.to_string(), "$['x'][1]['y']")
  assert_eq(nodes[2].path.to_string(), "$['x'][0]['y']")
  assert_eq(nodes[3].path.to_string(), "$['x'][1]['y']")
  let other = q.eval(doc)
  assert_eq(other[0].path.to_string(), "$['x'][0]['y']")
}

///|
test "root empty selections and canonical escaped names with reverse slices" {
  assert_eq(@jsonpath.query_paths("$", Json::null()), ["$"])
  let doc = @json.parse("{\"a'b\":[{\"🙂\":1},{\"🙂\":2}],\"x\":[]}")
  assert_eq(@jsonpath.query_paths("$['x','a\\'b'][::-1].🙂", doc), [
    "$['a\\'b'][1]['🙂']", "$['a\\'b'][0]['🙂']",
  ])
  assert_eq(@jsonpath.query_paths("$['x','a\\'b'][::0].🙂", doc), [])
  assert_eq(
    @jsonpath.query_paths("$['x','a\\'b'][-9007199254740991].🙂", doc),
    [],
  )
  assert_eq(
    @jsonpath.query_paths("$['x','a\\'b'][::-9007199254740991].🙂", doc),
    ["$['a\\'b'][1]['🙂']"],
  )
}

///|
test "custom callbacks see full independent exact path arrays and stage order" {
  let registry = @jsonpath.FuncRegistry::default()
  let traces : Array[String] = []
  let saved : Array[@jsonpath.Node] = []
  registry.register(
    "paths",
    [@jsonpath.FuncType::NodesType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      if args[0] is @jsonpath.FuncValue::Nodes(nodes) {
        for node in nodes {
          traces.push(node.path.to_string())
          saved.push(node)
        }
        if nodes.length() > 0 {
          nodes[0].path.segments.push(@jsonpath.PathSegment::Name("changed"))
        }
      }
      @jsonpath.FuncValue::Logical(true)
    },
  )
  let doc = @json.parse("[[{\"x\":1},{\"x\":2}],[{\"x\":3}]]")
  let q = "$[?paths(@[*].x)][?paths(@['x','x'])].x"
  assert_eq(@jsonpath.query_paths(q, doc, registry~), [
    "$[0][0]['x']", "$[0][1]['x']", "$[1][0]['x']",
  ])
  assert_eq(traces, [
    "$[0]['x']", "$[1]['x']", "$[0]['x']", "$['x']", "$['x']", "$['x']", "$['x']",
    "$['x']", "$['x']",
  ])
  assert_eq(saved[3].path.to_string(), "$['x']['changed']")
  assert_eq(saved[4].path.to_string(), "$['x']")
}
