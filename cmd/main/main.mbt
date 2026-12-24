///|
fn run_demo_query(
  label : String,
  path : String,
  doc : Json,
  registry~ : @jp.FuncRegistry = @jp.FuncRegistry::default(),
) -> Unit {
  println("▶ \{label}")
  println("  Query : \{path}")
  let result = Ok(@jp.query(path, doc, registry~)) catch { e => Err(e) }
  match result {
    Ok(nodes) => {
      println("  Matches (\{nodes.length()}):")
      for node in nodes {
        println("    \{node.path} => \{node.value.stringify()}")
      }
    }
    Err(err) => println("  Error : \{err}")
  }
  println("")
}

///|
fn main {
  let raw =
    #|{
    #|  "catalog": "MoonBit Hackathon 2026 Bookstore",
    #|  "budget": 15.0,
    #|  "store": {
    #|    "book": [
    #|      { "category": "reference", "author": "Nigel Rees", "title": "Sayings of the Century", "price": 8.95, "tags": ["classic", "quotes"], "published": "1998-05-12" },
    #|      { "category": "fiction", "author": "Evelyn Waugh", "title": "Sword of Honour", "price": 12.99, "tags": ["war", "classic"], "published": "1952-09-01" },
    #|      { "category": "fiction", "author": "Herman Melville", "title": "Moby Dick", "isbn": "0-553-21311-3", "price": 8.99, "tags": ["sea", "adventure", "classic"], "published": "1851-10-18" },
    #|      { "category": "tech", "author": "IDEA Lab", "title": "MoonBit 语言实战", "isbn": "978-7-111-2026", "price": 14.5, "tags": ["moonbit", "wasm", "compiler"], "published": "2026-12-01" }
    #|    ],
    #|    "bicycle": { "color": "red", "price": 399 }
    #|  }
    #|}
  let doc = @json.parse(raw) catch { _ => Json::null() }
  println("=== moon_jsonpath (RFC 9535 + RFC 9485) Interactive Demo ===")
  println("")

  run_demo_query("1. Wildcard & child selection", "$.store.book[*].title", doc)
  run_demo_query(
    "2. Array slicing (reverse last 2)", "$.store.book[-1:-3:-1].title", doc,
  )
  run_demo_query("3. Recursive descent", "$..price", doc)
  run_demo_query(
    "4. Filter with root reference & logical &&", "$.store.book[?@.price <= $.budget && @.isbn].title",
    doc,
  )
  run_demo_query(
    "5. RFC 9535 count() & length() functions", "$.store.book[?count(@.tags[*]) >= 3 && length(@.title) >= 8].title",
    doc,
  )
  run_demo_query(
    "6. RFC 9535 match() & search() with I-Regexp", "$.store.book[?match(@.published, '2026-[0-9]{2}-[0-9]{2}') || search(@.title, 'Dick')].title",
    doc,
  )

  // Register a custom function extension: contains_cjk(ValueType) -> LogicalType
  let reg = @jp.FuncRegistry::default()
  reg.register(
    "is_cjk_title",
    [@jp.FuncType::ValueType],
    @jp.FuncType::LogicalType,
    fn(args) {
      match args[0] {
        @jp.FuncValue::Value(Some(Json::String(s))) => {
          let mut has_cjk = false
          for c in s {
            let cp = c.to_int()
            if cp >= 0x4E00 && cp <= 0x9FFF {
              has_cjk = true
              break
            }
          }
          @jp.FuncValue::Logical(has_cjk)
        }
        _ => @jp.FuncValue::Logical(false)
      }
    },
  )
  run_demo_query(
    "7. Custom extension function: is_cjk_title()",
    "$.store.book[?is_cjk_title(@.title)].title",
    doc,
    registry=reg,
  )
}
