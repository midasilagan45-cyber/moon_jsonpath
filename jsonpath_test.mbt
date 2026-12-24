///|
fn bookstore_json() -> Json {
  let raw =
    #|{
    #|  "store": {
    #|    "book": [
    #|      { "category": "reference", "author": "Nigel Rees", "title": "Sayings of the Century", "price": 8.95 },
    #|      { "category": "fiction", "author": "Evelyn Waugh", "title": "Sword of Honour", "price": 12.99 },
    #|      { "category": "fiction", "author": "Herman Melville", "title": "Moby Dick", "isbn": "0-553-21311-3", "price": 8.99 },
    #|      { "category": "fiction", "author": "J. R. R. Tolkien", "title": "The Lord of the Rings", "isbn": "0-395-19395-8", "price": 22.99 }
    #|    ],
    #|    "bicycle": { "color": "red", "price": 399 }
    #|  },
    #|  "max_price": 10
    #|}
  @json.parse(raw) catch {
    _ => Json::null()
  }
}

///|
test "bookstore: all authors of all books" {
  let doc = bookstore_json()
  let vals = @jsonpath.query_values("$.store.book[*].author", doc)
  inspect(
    Json::array(vals).stringify(),
    content="[\"Nigel Rees\",\"Evelyn Waugh\",\"Herman Melville\",\"J. R. R. Tolkien\"]",
  )
}

///|
test "bookstore: descendant authors and prices" {
  let doc = bookstore_json()
  let authors = @jsonpath.query_values("$..author", doc)
  inspect(authors.length(), content="4")
  let prices = @jsonpath.query_values("$.store..price", doc)
  inspect(prices.length(), content="5")
}

///|
test "bookstore: index, negative index, and union selectors" {
  let doc = bookstore_json()
  let third = @jsonpath.query_first("$..book[2].title", doc)
  inspect(third.unwrap().stringify(), content="\"Moby Dick\"")
  let last = @jsonpath.query_first("$..book[-1].title", doc)
  inspect(last.unwrap().stringify(), content="\"The Lord of the Rings\"")
  let pair = @jsonpath.query_values("$..book[0, 1].title", doc)
  inspect(
    Json::array(pair).stringify(),
    content="[\"Sayings of the Century\",\"Sword of Honour\"]",
  )
}

///|
test "bookstore: filters with existence, comparison, and root reference" {
  let doc = bookstore_json()
  let with_isbn = @jsonpath.query_values("$..book[?@.isbn].title", doc)
  inspect(
    Json::array(with_isbn).stringify(),
    content="[\"Moby Dick\",\"The Lord of the Rings\"]",
  )
  let cheap = @jsonpath.query_values(
    "$..book[?@.price < $.max_price].title", doc,
  )
  inspect(
    Json::array(cheap).stringify(),
    content="[\"Sayings of the Century\",\"Moby Dick\"]",
  )
  let cheap_fiction = @jsonpath.query_values(
    "$.store.book[?@.category == 'fiction' && @.price < 15].title", doc,
  )
  inspect(
    Json::array(cheap_fiction).stringify(),
    content="[\"Sword of Honour\",\"Moby Dick\"]",
  )
}

///|
test "normalized paths output" {
  let doc = bookstore_json()
  let paths = @jsonpath.query_paths("$.store.book[?@.isbn].title", doc)
  inspect(
    paths.join(", "),
    content="$['store']['book'][2]['title'], $['store']['book'][3]['title']",
  )
}

///|
test "convenience APIs: exists, query_first, compiled Query reuse" {
  let doc = bookstore_json()
  inspect(@jsonpath.exists("$.store.bicycle.color", doc), content="true")
  inspect(@jsonpath.exists("$.store.car", doc), content="false")
  inspect(@jsonpath.query_first("$.store.car", doc) is None, content="true")
  let compiled = @jsonpath.parse("$.store.bicycle.color")
  inspect(compiled.eval_values(doc)[0].stringify(), content="\"red\"")
  inspect(
    compiled.eval_paths(doc).join(", "),
    content="$['store']['bicycle']['color']",
  )
}

///|
test "custom function extension registration" {
  let reg = @jsonpath.FuncRegistry::default()
  reg.register(
    "has_prefix",
    [@jsonpath.FuncType::ValueType, @jsonpath.FuncType::ValueType],
    @jsonpath.FuncType::LogicalType,
    fn(args) {
      match (args[0], args[1]) {
        (
          @jsonpath.FuncValue::Value(Some(Json::String(s))),
          @jsonpath.FuncValue::Value(Some(Json::String(prefix))),
        ) => @jsonpath.FuncValue::Logical(s.has_prefix(prefix))
        _ => @jsonpath.FuncValue::Logical(false)
      }
    },
  )
  let doc = bookstore_json()
  let matches = @jsonpath.query_values(
    "$.store.book[?has_prefix(@.title, 'The ')].title",
    doc,
    registry=reg,
  )
  inspect(
    Json::array(matches).stringify(),
    content="[\"The Lord of the Rings\"]",
  )
}
