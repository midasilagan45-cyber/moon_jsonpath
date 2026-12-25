///|
test "RFC 9535 dynamic class complement, Unicode scalar matching, invalid values and nullable search" {
  let doc = @json.parse(
    "[{\"s\":\"🙂𝟎\",\"p\":\"\\\\p{Nd}\"},{\"s\":\"𐐀\",\"p\":\"\\\\p{Lu}\"},{\"s\":\"é\",\"p\":\"e\\\\p{M}\"},{\"s\":\"abc\",\"p\":\"[^\\\\p{L}]?\"},{\"s\":null,\"p\":\"\"},{\"s\":\"a\",\"p\":\"\\\\s\"},{\"s\":\"a\"}]",
  )
  let registry = @jsonpath.FuncRegistry::default()
  assert_eq(@jsonpath.query_paths("$[?match(@.s,@.p)]", doc, registry~), [
    "$[1]", "$[2]",
  ])
  assert_eq(@jsonpath.query_paths("$[?search(@.s,@.p)]", doc, registry~), [
    "$[0]", "$[1]", "$[2]", "$[3]",
  ])
  assert_eq(
    @jsonpath.query_paths(
      "$[?search(@.s,@.p)&&!match(@.s,@.p)]",
      doc,
      registry~,
    ),
    ["$[0]", "$[3]"],
  )
  assert_eq(@jsonpath.query_paths("$[?!match(@.s,@.p)]", doc, registry~), [
    "$[0]", "$[3]", "$[4]", "$[5]", "$[6]",
  ])
}
