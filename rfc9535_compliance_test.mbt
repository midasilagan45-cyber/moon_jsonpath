///|
fn parse_doc(s : String) -> Json {
  @json.parse(s) catch {
    _ => Json::null()
  }
}

///|
test "RFC 9535 §2.3.4: array slice semantics (positive, negative, zero step)" {
  let arr = parse_doc("[\"a\",\"b\",\"c\",\"d\",\"e\",\"f\",\"g\"]")
  inspect(
    Json::array(@jsonpath.query_values("$[1:3]", arr)).stringify(),
    content="[\"b\",\"c\"]",
  )
  inspect(
    Json::array(@jsonpath.query_values("$[5:]", arr)).stringify(),
    content="[\"f\",\"g\"]",
  )
  inspect(
    Json::array(@jsonpath.query_values("$[1:5:2]", arr)).stringify(),
    content="[\"b\",\"d\"]",
  )
  inspect(
    Json::array(@jsonpath.query_values("$[5:1:-2]", arr)).stringify(),
    content="[\"f\",\"d\"]",
  )
  inspect(
    Json::array(@jsonpath.query_values("$[::-1]", arr)).stringify(),
    content="[\"g\",\"f\",\"e\",\"d\",\"c\",\"b\",\"a\"]",
  )
  // Step == 0 must return empty nodelist per RFC 9535 §2.3.4.2.2
  inspect(
    Json::array(@jsonpath.query_values("$[0:5:0]", arr)).stringify(),
    content="[]",
  )
}

///|
test "RFC 9535 §2.3.5.2.2: Nothing and deep structural comparison semantics" {
  let doc = parse_doc(
    "[{\"a\":1,\"b\":[1,2]},{\"a\":null,\"b\":[1,2]},{\"b\":[2,1]},{\"x\":true}]",
  )
  // Absent member equals absent member (Nothing == Nothing is true!)
  let both_absent = @jsonpath.query_paths("$[?@.missing1 == @.missing2]", doc)
  inspect(both_absent.length(), content="4")
  // Absent member != null (Nothing != null!)
  let is_null = @jsonpath.query_paths("$[?@.a == null]", doc)
  inspect(is_null.join(", "), content="$[1]")
  // Nothing <= Nothing is true, but Nothing < Nothing is false
  inspect(
    @jsonpath.query_paths("$[?@.missing1 <= @.missing2]", doc).length(),
    content="4",
  )
  inspect(
    @jsonpath.query_paths("$[?@.missing1 < @.missing2]", doc).length(),
    content="0",
  )
  // Deep array equality
  let same_b = @jsonpath.query_paths("$[?@.b == $[0].b]", doc)
  inspect(same_b.join(", "), content="$[0], $[1]")
}

///|
test "RFC 9535 §2.3.5: logical operator precedence and negation" {
  let doc = parse_doc(
    "[{\"a\":1,\"b\":2},{\"a\":1,\"b\":3},{\"a\":2,\"b\":2},{\"a\":2,\"b\":3}]",
  )
  // && binds tighter than ||
  let res1 = @jsonpath.query_paths("$[?@.a == 1 || @.a == 2 && @.b == 3]", doc)
  inspect(res1.join(", "), content="$[0], $[1], $[3]")
  // Parentheses override precedence
  let res2 = @jsonpath.query_paths(
    "$[?(@.a == 1 || @.a == 2) && @.b == 3]", doc,
  )
  inspect(res2.join(", "), content="$[1], $[3]")
  // Negation of parenthesized expression
  let res3 = @jsonpath.query_paths("$[?!(@.a == 1)]", doc)
  inspect(res3.join(", "), content="$[2], $[3]")
}

///|
test "RFC 9535 §2.4.4–2.4.8: all 5 built-in function extensions" {
  let raw =
    #|{
    #|  "items": [
    #|    {"name": "alpha", "tags": ["a", "b"], "code": "2026-12-24", "meta": {"k": 1}},
    #|    {"name": "黑客松", "tags": ["x", "y", "z"], "code": "hello-2026", "meta": {"k": 1, "m": 2}},
    #|    {"name": "beta😀", "tags": [], "code": "invalid", "meta": {}}
    #|  ]
    #|}
  let doc = parse_doc(raw)
  // length() counts Unicode scalar values for strings, elements for arrays, members for objects
  let len3_name = @jsonpath.query_values(
    "$.items[?length(@.name) == 3].name", doc,
  )
  inspect(Json::array(len3_name).stringify(), content="[\"黑客松\"]")
  let len5_emoji = @jsonpath.query_values(
    "$.items[?length(@.name) == 5].name", doc,
  )
  inspect(
    Json::array(len5_emoji).stringify(),
    content="[\"alpha\",\"beta😀\"]",
  )
  let len2_meta = @jsonpath.query_values(
    "$.items[?length(@.meta) == 2].name", doc,
  )
  inspect(Json::array(len2_meta).stringify(), content="[\"黑客松\"]")
  // count() counts nodelist cardinality
  let many_tags = @jsonpath.query_values(
    "$.items[?count(@.tags[*]) >= 2].name", doc,
  )
  inspect(
    Json::array(many_tags).stringify(),
    content="[\"alpha\",\"黑客松\"]",
  )
  // match() full I-Regexp match
  let iso_dates = @jsonpath.query_values(
    "$.items[?match(@.code, '[0-9]{4}-[0-9]{2}-[0-9]{2}')].name", doc,
  )
  inspect(Json::array(iso_dates).stringify(), content="[\"alpha\"]")
  // search() substring I-Regexp match
  let has_2026 = @jsonpath.query_values(
    "$.items[?search(@.code, '2026')].name", doc,
  )
  inspect(
    Json::array(has_2026).stringify(),
    content="[\"alpha\",\"黑客松\"]",
  )
  // value() extracts single-node nodelist
  let first_tag_a = @jsonpath.query_values(
    "$.items[?value(@.tags[0]) == 'a'].name", doc,
  )
  inspect(Json::array(first_tag_a).stringify(), content="[\"alpha\"]")
}

///|
test "RFC 9535 Unicode member names and bracket escapes" {
  let doc = parse_doc(
    "{\"用户\":{\"姓名\":\"Midas\",\"a'b\":42,\"line\\nbreak\":true}}",
  )
  inspect(
    @jsonpath.query_first("$.用户.姓名", doc).unwrap().stringify(),
    content="\"Midas\"",
  )
  inspect(
    @jsonpath.query_first("$['用户']['a\\'b']", doc).unwrap().stringify(),
    content="42",
  )
  inspect(
    @jsonpath.query_paths("$['用户']['line\\nbreak']", doc).join(", "),
    content="$['用户']['line\\nbreak']",
  )
}

///|
test "RFC 9535 static type errors and syntax errors are rejected at parse time" {
  // Missing leading $
  inspect(
    (Ok(@jsonpath.parse("store.book")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  // Non-singular query in comparison
  inspect(
    (Ok(@jsonpath.parse("$[?@.* == 1]")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  // ValueType function used directly as test expression
  inspect(
    (Ok(@jsonpath.parse("$[?length(@.a)]")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  // LogicalType function used in comparison
  inspect(
    (Ok(@jsonpath.parse("$[?match(@.a, 'x') == true]")) catch { e => Err(e) })
    is Err(_),
    content="true",
  )
  // Unknown function
  inspect(
    (Ok(@jsonpath.parse("$[?unknown_fn(@.a)]")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  // Wrong arity
  inspect(
    (Ok(@jsonpath.parse("$[?length(@.a, @.b) == 1]")) catch { e => Err(e) })
    is Err(_),
    content="true",
  )
  // Non-singular query passed directly to ValueType parameter
  inspect(
    (Ok(@jsonpath.parse("$[?length(@.*) == 1]")) catch { e => Err(e) })
    is Err(_),
    content="true",
  )
  // Leading zero in index
  inspect(
    (Ok(@jsonpath.parse("$[01]")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
  // -0 as array index
  inspect(
    (Ok(@jsonpath.parse("$[-0]")) catch { e => Err(e) }) is Err(_),
    content="true",
  )
}
