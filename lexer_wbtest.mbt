///|
test "tokenize basic path and filter" {
  let toks = tokenize(
    "$.store.book[?@.price < 10.5 && @.category == 'fiction'].title",
  )
  inspect(toks.length(), content="22")
  inspect(toks[0].kind == TokenKind::Dollar, content="true")
  inspect(toks[1].kind == TokenKind::Dot, content="true")
  inspect(toks[2].kind == TokenKind::Ident("store"), content="true")
}

///|
test "tokenize string escapes and surrogate pairs" {
  let toks = tokenize("$['hello\\n\\'world\\uD83D\\uDE00']")
  inspect(
    toks[2].kind == TokenKind::StringLit("hello\n'world😀"),
    content="true",
  )
}

///|
test "normalized path RFC 9535 §2.7 escaping" {
  let p = NormalizedPath::root()
    .push_name("store")
    .push_name("a'b\\c\nd")
    .push_index(0)
  inspect(p.to_string(), content="$['store']['a\\'b\\\\c\\nd'][0]")
}
