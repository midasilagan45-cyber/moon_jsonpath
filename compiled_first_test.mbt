///|
test "compiled first and exists retain ordinary results across independent documents" {
  let registry = @jsonpath.FuncRegistry::default()
  for query in ["$", "$.a", "$..v", "$[*][0,0]", "$[?search(@.log,'error')].v"] {
    let compiled = @jsonpath.parse(query, registry~)
    for
      raw in [
        "null", "{}", "{\"a\":null}", "[{\"log\":\"error disk\",\"v\":7},{\"log\":\"ok\",\"v\":2}]",
        "{\"tree\":[{\"v\":1},{\"v\":2}]}", "[[],[1,2]]",
      ] {
      let doc = @json.parse(raw)
      let expected = compiled.eval_values(doc, registry~).get(0)
      assert_eq(compiled.eval_first(doc, registry~), expected)
      assert_eq(compiled.eval_exists(doc, registry~), expected is Some(_))
      assert_eq(@jsonpath.query_first(query, doc, registry~), expected)
      assert_eq(@jsonpath.exists(query, doc, registry~), expected is Some(_))
    }
  }
}
