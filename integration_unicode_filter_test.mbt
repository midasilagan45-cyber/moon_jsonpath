///|
test "Unicode member lexing and callback-free first/exists agree across spellings" {
  let document = @json.parse(
    "{\"组\":[{\"😀\":\"好\"},{\"😀\":\"否\",\"out\":9},{\"😀\":\"好\",\"out\":null},{\"😀\":\"好\",\"out\":2}]}",
  )
  for
    path in [
      "$.组[?@.😀=='好'].out", "$['组'][?@['\\uD83D\\uDE00']=='好'].out",
    ] {
    let compiled = @jsonpath.parse(path)
    assert_eq(compiled.eval_first(document), Some(Json::null()))
    assert_true(compiled.eval_exists(document))
    assert_eq(compiled.eval_values(document), [Json::null(), Json::number(2)])
    assert_eq(compiled.eval_paths(document), [
      "$['组'][2]['out']", "$['组'][3]['out']",
    ])
  }
}
